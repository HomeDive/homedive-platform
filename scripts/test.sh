#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILES=(-f "$ROOT_DIR/docker-compose.yml")
MODE="changed"
CHANGED_SCOPE=""

global_full_suite=0
frontend_full_suite=0
backend_full_suite=0
data_full_suite=0
data_changes_detected=0
frontend_needs_build=0
backend_needs_build=0
data_needs_build=0
frontend_needs_search_flow_e2e=0
frontend_lint_targets=()
frontend_format_targets=()
frontend_related_targets=()
frontend_playwright_targets=()
backend_lint_targets=()
backend_format_targets=()
backend_test_targets=()
data_lint_targets=()
data_format_targets=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all)
      MODE="full"
      ;;
    --changed)
      MODE="changed"
      ;;
    *)
      printf "Unknown argument: %s\n" "$1" >&2
      exit 1
      ;;
  esac
  shift
done

append_unique() {
  local array_name="$1"
  local value="$2"
  local item
  eval "local existing=(\"\${${array_name}[@]-}\")"
  for item in "${existing[@]}"; do
    if [[ "$item" == "$value" ]]; then
      return
    fi
  done
  eval "${array_name}+=(\"\$value\")"
}

quote_args() {
  local quoted=()
  local arg
  for arg in "$@"; do
    quoted+=("$(printf '%q' "$arg")")
  done
  printf '%s' "${quoted[*]}"
}

emit_changed_files_for_repo() {
  local repo_root="$1"
  local repo_prefix="$2"
  local raw_path=""
  local scoped_path=""

  while IFS= read -r raw_path; do
    if [[ -z "$raw_path" ]]; then
      continue
    fi

    scoped_path="$raw_path"
    if [[ -n "$repo_prefix" ]]; then
      scoped_path="${repo_prefix}/${raw_path}"
    fi

    printf '%s\n' "$scoped_path"
  done < <(git -C "$repo_root" diff --cached --name-only --diff-filter=ACMR)

  if [[ "$CHANGED_SCOPE" == "staged" ]]; then
    return
  fi

  while IFS= read -r raw_path; do
    if [[ -z "$raw_path" ]]; then
      continue
    fi

    scoped_path="$raw_path"
    if [[ -n "$repo_prefix" ]]; then
      scoped_path="${repo_prefix}/${raw_path}"
    fi

    printf '%s\n' "$scoped_path"
  done < <(git -C "$repo_root" diff --name-only --diff-filter=ACMR)

  while IFS= read -r raw_path; do
    if [[ -z "$raw_path" ]]; then
      continue
    fi

    scoped_path="$raw_path"
    if [[ -n "$repo_prefix" ]]; then
      scoped_path="${repo_prefix}/${raw_path}"
    fi

    printf '%s\n' "$scoped_path"
  done < <(git -C "$repo_root" ls-files --others --exclude-standard)
}

resolve_changed_scope() {
  if [[ -n "${HOOK_REPO_ROOT-}" ]]; then
    printf 'staged\n'
    return
  fi

  printf 'working-tree\n'
}

run_service_command() {
  local service="$1"
  local label="$2"
  local description="$3"
  local command="$4"

  printf "[%s] %s\n" "$label" "$description"
  docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps -T "$service" sh -c "$command"
}

build_services() {
  if [[ $# -eq 0 ]]; then
    return
  fi

  printf "[test-build] Rebuilding %s image(s)\n" "$*"
  docker compose "${COMPOSE_FILES[@]}" build "$@"
}

run_full_frontend_checks() {
  run_service_command frontend frontend-lint "Running lint checks" "npm run lint"
  run_service_command frontend frontend-format "Running formatting checks" "npm run format:check"
  run_service_command frontend frontend-unit "Running unit tests" "npm run test:unit"
  run_service_command frontend frontend-integration "Running integration tests" "npm run test:integration"
  run_service_command frontend frontend-e2e "Running e2e tests" "npm run test:e2e"
  run_service_command frontend frontend-coverage "Running coverage" "npm run test:coverage"
}

run_full_backend_checks() {
  run_service_command backend backend-lint "Running lint checks" "/app/.venv/bin/ruff check app tests"
  run_service_command backend backend-format "Running formatting checks" "/app/.venv/bin/ruff format --check app tests"
  run_service_command backend backend-unit "Running unit tests" "/app/.venv/bin/pytest tests/unit"
  run_service_command backend backend-integration "Running integration tests" "/app/.venv/bin/pytest tests/integration"
  run_service_command backend backend-e2e "Running e2e tests" "/app/.venv/bin/pytest tests/e2e"
  run_service_command backend backend-coverage "Running coverage" "/app/.venv/bin/pytest --cov=app.http_server --cov=app.data_store --cov=app.modules_chain --cov=app.db_interface --cov-report=term-missing"
}

run_full_data_checks() {
  run_service_command data data-lint "Running lint checks" "/app/.venv/bin/ruff check ."
  run_service_command data data-format "Running formatting checks" "/app/.venv/bin/ruff format --check ."
}

run_full_suite() {
  build_services frontend backend data
  run_full_frontend_checks
  run_full_backend_checks
  run_full_data_checks
}

run_shared_infrastructure_suite() {
  local build_targets=(frontend backend)

  if [[ "$data_needs_build" -eq 1 ]]; then
    append_unique build_targets data
  fi

  build_services "${build_targets[@]}"
  run_full_frontend_checks
  run_full_backend_checks

  if [[ "$data_full_suite" -eq 1 ]]; then
    run_full_data_checks
  else
    run_targeted_data_checks
  fi
}

reset_changed_state() {
  global_full_suite=0
  frontend_full_suite=0
  backend_full_suite=0
  data_full_suite=0
  data_changes_detected=0
  frontend_needs_build=0
  backend_needs_build=0
  data_needs_build=0
  frontend_needs_search_flow_e2e=0
  frontend_lint_targets=()
  frontend_format_targets=()
  frontend_related_targets=()
  frontend_playwright_targets=()
  backend_lint_targets=()
  backend_format_targets=()
  backend_test_targets=()
  data_lint_targets=()
  data_format_targets=()
}

is_frontend_lint_target() {
  case "$1" in
    *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_frontend_format_target() {
  case "$1" in
    *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.css|*.json|*.md|*.yml|*.yaml)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_backend_python_target() {
  case "$1" in
    *.py)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

classify_frontend_change() {
  local path="$1"

  if is_frontend_lint_target "$path"; then
    append_unique frontend_lint_targets "$path"
  fi
  if is_frontend_format_target "$path"; then
    append_unique frontend_format_targets "$path"
  fi

  case "$path" in
    package.json|package-lock.json|pnpm-lock.yaml|yarn.lock|tsconfig*.json|eslint.config.*|.eslintrc|.eslintrc.*|prettier.config.*|.prettierrc|.prettierrc.*|next.config.*|vitest.config.ts|vitest.setup.ts|playwright.config.ts|Dockerfile)
      frontend_needs_build=1
      frontend_full_suite=1
      return
      ;;
    tests/e2e/*)
      frontend_needs_build=1
      append_unique frontend_playwright_targets "$path"
      return
      ;;
    tests/unit/*|tests/integration/*|src/*)
      frontend_needs_build=1
      append_unique frontend_related_targets "$path"
      ;;
  esac

  case "$path" in
    src/app/page.tsx|src/app/search/*|src/app/api/search/*|src/app/api/extract-features/*|src/lib/cache.ts|src/lib/searchFlow.ts|src/lib/searchLoading.ts|src/hooks/useExtractFeatures.ts|src/components/ui/SearchLoadingOverlay.tsx)
      frontend_needs_search_flow_e2e=1
      ;;
  esac
}

classify_backend_change() {
  local path="$1"

  if is_backend_python_target "$path"; then
    append_unique backend_lint_targets "$path"
    append_unique backend_format_targets "$path"
  fi

  case "$path" in
    pyproject.toml|poetry.lock|pytest.ini|Dockerfile|tests/conftest.py)
      backend_needs_build=1
      backend_full_suite=1
      return
      ;;
    tests/*)
      backend_needs_build=1
      append_unique backend_test_targets "$path"
      return
      ;;
    app/data_store.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_data_store.py"
      return
      ;;
    app/db_interface.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_db_interface.py"
      return
      ;;
    app/http_server_utils.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_http_server_utils.py"
      append_unique backend_test_targets "tests/integration/test_http_server.py"
      return
      ;;
    app/modules_chain.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_modules_chain.py"
      return
      ;;
    app/modules/vector_db.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_vector_db.py"
      return
      ;;
    app/agents/summarise_results_agent.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/unit/test_summarise_results_agent.py"
      return
      ;;
    app/http_server.py|app/http_endpoints/*|app/http_endpoint_context.py|app/http_guards.py|app/http_models.py|app/main.py|app/search_limits.py|app/stripe_billing.py|app/tier_a_searches_cache.py)
      backend_needs_build=1
      append_unique backend_test_targets "tests/integration/test_http_server.py"
      append_unique backend_test_targets "tests/e2e/test_api_journey.py"
      return
      ;;
    app/*.py|app/agents/*|app/modules/*)
      backend_needs_build=1
      backend_full_suite=1
      return
      ;;
  esac
}

classify_data_change() {
  local path="$1"

  data_changes_detected=1

  if is_backend_python_target "$path"; then
    append_unique data_lint_targets "$path"
    append_unique data_format_targets "$path"
  fi

  case "$path" in
    pyproject.toml|poetry.lock|Dockerfile)
      data_needs_build=1
      data_full_suite=1
      return
      ;;
    *.py)
      data_needs_build=1
      return
      ;;
  esac
}

run_targeted_frontend_checks() {
  local quoted_targets=""

  if [[ ${#frontend_lint_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${frontend_lint_targets[@]}")"
    run_service_command frontend frontend-lint "Running targeted lint checks" "npx eslint ${quoted_targets}"
  fi

  if [[ ${#frontend_format_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${frontend_format_targets[@]}")"
    run_service_command frontend frontend-format "Running targeted formatting checks" "npx prettier --check ${quoted_targets}"
  fi

  if [[ ${#frontend_related_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${frontend_related_targets[@]}")"
    run_service_command frontend frontend-related "Running related unit and integration tests" "npx vitest related --run --passWithNoTests ${quoted_targets}"
  fi

  if [[ ${#frontend_playwright_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${frontend_playwright_targets[@]}")"
    run_service_command frontend frontend-e2e "Running targeted e2e tests" "npx playwright test --pass-with-no-tests ${quoted_targets}"
  fi
}

run_targeted_backend_checks() {
  local quoted_targets=""

  if [[ ${#backend_lint_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${backend_lint_targets[@]}")"
    run_service_command backend backend-lint "Running targeted lint checks" "/app/.venv/bin/ruff check ${quoted_targets}"
  fi

  if [[ ${#backend_format_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${backend_format_targets[@]}")"
    run_service_command backend backend-format "Running targeted formatting checks" "/app/.venv/bin/ruff format --check ${quoted_targets}"
  fi

  if [[ ${#backend_test_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${backend_test_targets[@]}")"
    run_service_command backend backend-tests "Running targeted tests" "/app/.venv/bin/pytest ${quoted_targets}"
  fi
}

run_targeted_data_checks() {
  local quoted_targets=""

  if [[ ${#data_lint_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${data_lint_targets[@]}")"
    run_service_command data data-lint "Running targeted lint checks" "/app/.venv/bin/ruff check ${quoted_targets}"
  fi

  if [[ ${#data_format_targets[@]} -gt 0 ]]; then
    quoted_targets="$(quote_args "${data_format_targets[@]}")"
    run_service_command data data-format "Running targeted formatting checks" "/app/.venv/bin/ruff format --check ${quoted_targets}"
  fi
}

run_changed_suite() {
  local commit_repo_root=""
  local repo_changed_files=()
  local repo_root=""
  local repo_prefix=""
  local repo_roots=()
  local platform_path=""
  local raw_path=""
  local build_targets=()

  CHANGED_SCOPE="$(resolve_changed_scope)"

  if [[ "$CHANGED_SCOPE" != "working-tree" && "$CHANGED_SCOPE" != "staged" ]]; then
    printf "Unknown changed-file scope: %s\n" "$CHANGED_SCOPE" >&2
    exit 1
  fi

  reset_changed_state

  if [[ "$CHANGED_SCOPE" == "staged" ]]; then
    commit_repo_root="${HOOK_REPO_ROOT:?HOOK_REPO_ROOT must be set for staged changed-only checks}"
    repo_roots=("$commit_repo_root")
  else
    repo_roots=("$ROOT_DIR")

    for repo_root in "$ROOT_DIR/services/backend" "$ROOT_DIR/services/frontend" "$ROOT_DIR/services/data"; do
      if git -C "$repo_root" rev-parse --show-toplevel >/dev/null 2>&1; then
        append_unique repo_roots "$repo_root"
      fi
    done
  fi

  for repo_root in "${repo_roots[@]}"; do
    if [[ "$repo_root" != "$ROOT_DIR" && "$repo_root" != "$ROOT_DIR/"* ]]; then
      printf "The repo root %s is outside the platform root %s\n" "$repo_root" "$ROOT_DIR" >&2
      exit 1
    fi

    repo_prefix=""
    if [[ "$repo_root" != "$ROOT_DIR" ]]; then
      repo_prefix="${repo_root#$ROOT_DIR/}"
    fi

    while IFS= read -r raw_path; do
      if [[ -n "$raw_path" ]]; then
        append_unique repo_changed_files "$raw_path"
      fi
    done < <(emit_changed_files_for_repo "$repo_root" "$repo_prefix")
  done

  if [[ ${#repo_changed_files[@]} -eq 0 ]]; then
    if [[ "$CHANGED_SCOPE" == "staged" ]]; then
      printf "No staged changes detected; skipping changed-only checks.\n"
    else
      printf "No working-tree changes detected; skipping changed-only checks.\n"
    fi
    return
  fi

  for raw_path in "${repo_changed_files[@]}"; do
    platform_path="$raw_path"

    case "$platform_path" in
      README.md|AGENTS.md|.gitmodules|infra/*|scripts/pull.sh|services/frontend|services/backend|services/data)
        ;;
      .githooks/pre-commit|docker-compose.yml|docker-compose.dev.yml|scripts/test.sh|scripts/setup.sh|scripts/run.sh|scripts/build_data.sh)
        global_full_suite=1
        ;;
      services/frontend/*)
        classify_frontend_change "${platform_path#services/frontend/}"
        ;;
      services/backend/*)
        classify_backend_change "${platform_path#services/backend/}"
        ;;
      services/data/*)
        classify_data_change "${platform_path#services/data/}"
        ;;
      *)
        global_full_suite=1
        ;;
    esac
  done

  if [[ "$frontend_needs_search_flow_e2e" -eq 1 ]]; then
    append_unique frontend_playwright_targets "tests/e2e/search-flow.spec.ts"
  fi

  if [[ "$global_full_suite" -eq 1 ]]; then
    printf "Changed files touch shared test infrastructure, so the full frontend/backend suites will run.\n"
    run_shared_infrastructure_suite
    return
  fi

  if [[ "$frontend_needs_build" -eq 1 ]]; then
    append_unique build_targets frontend
  fi
  if [[ "$backend_needs_build" -eq 1 ]]; then
    append_unique build_targets backend
  fi
  if [[ "$data_needs_build" -eq 1 ]]; then
    append_unique build_targets data
  fi

  if [[ ${#build_targets[@]} -gt 0 ]]; then
    build_services "${build_targets[@]}"
  fi

  if [[ "$frontend_full_suite" -eq 1 ]]; then
    run_full_frontend_checks
  else
    run_targeted_frontend_checks
  fi

  if [[ "$backend_full_suite" -eq 1 ]]; then
    run_full_backend_checks
  else
    run_targeted_backend_checks
  fi

  if [[ "$data_full_suite" -eq 1 ]]; then
    run_full_data_checks
  else
    run_targeted_data_checks
  fi

  if [[ "$data_changes_detected" -eq 1 && "$data_needs_build" -eq 0 ]]; then
    printf "No data lint or format checks were required for the detected data changes.\n"
  fi

  if [[ "$frontend_needs_build" -eq 0 && "$backend_needs_build" -eq 0 && "$data_needs_build" -eq 0 && "$data_changes_detected" -eq 0 ]]; then
    printf "No targeted frontend, backend, or data checks were required for the detected changes.\n"
  fi
}

if [[ "$MODE" == "changed" ]]; then
  printf "Running changed-only containerised checks...\n"
  run_changed_suite
else
  printf "Running full containerised test suite...\n"
  run_full_suite
fi

printf "All enabled test suites completed.\n"
