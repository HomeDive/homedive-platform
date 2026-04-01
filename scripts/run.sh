#!/bin/bash
set -euo pipefail

ALL_SERVICES=("backend" "frontend" "tileserver" "ollama")
DISABLED_SERVICES=()

usage() {
  cat <<EOF
Usage: ./scripts/run.sh [--disable SERVICE[,SERVICE...]]...

Runs HomeDive in containerized dev mode:
- backend hot reload in container
- frontend hot reload in container
- tileserver and ollama in containers

Disable one or more services with:
  --disable ollama
  --disable tileserver,ollama

All services:
  backend
  frontend
  tileserver
  ollama
EOF
}

contains_service() {
  local target="$1"
  shift
  for item in "$@"; do
    if [[ "$item" == "$target" ]]; then
      return 0
    fi
  done
  return 1
}

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  echo "$value"
}

read_env_file_value() {
  local file_path="$1"
  local key="$2"
  local line=""

  [[ -f "$file_path" ]] || return 1

  while IFS= read -r raw_line; do
    line="$(trim "$raw_line")"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if [[ "$line" == "$key="* ]]; then
      line="${line#*=}"
      line="$(trim "$line")"
      if [[ "$line" == \"*\" && "$line" == *\" ]]; then
        line="${line#\"}"
        line="${line%\"}"
      elif [[ "$line" == \'*\' && "$line" == *\' ]]; then
        line="${line#\'}"
        line="${line%\'}"
      fi
      [[ -n "$line" ]] || return 1
      echo "$line"
      return 0
    fi
  done <"$file_path"

  return 1
}

normalise_host_backend_url() {
  local value="$1"
  case "$value" in
    http://localhost:*)
      echo "http://host.docker.internal:${value##http://localhost:}"
      ;;
    https://localhost:*)
      echo "https://host.docker.internal:${value##https://localhost:}"
      ;;
    http://127.0.0.1:*)
      echo "http://host.docker.internal:${value##http://127.0.0.1:}"
      ;;
    https://127.0.0.1:*)
      echo "https://host.docker.internal:${value##https://127.0.0.1:}"
      ;;
    *)
      echo "$value"
      ;;
  esac
}

is_host_backend_url() {
  local value="$1"
  case "$value" in
    http://localhost:*|https://localhost:*|http://127.0.0.1:*|https://127.0.0.1:*|http://host.docker.internal:*|https://host.docker.internal:*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

map_service_name() {
  local value="$1"
  case "$value" in
    backend|homedive-backend) echo "backend" ;;
    frontend|homedive-frontend) echo "frontend" ;;
    tileserver) echo "tileserver" ;;
    ollama) echo "ollama" ;;
    *) echo "" ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --disable)
      shift
      if [[ $# -eq 0 ]]; then
        echo "Missing service list after --disable"
        usage
        exit 1
      fi
      IFS=',' read -r -a items <<<"$1"
      for raw_service in "${items[@]}"; do
        service="$(trim "$raw_service")"
        [[ -z "$service" ]] && continue
        mapped="$(map_service_name "$service")"
        if [[ -z "$mapped" ]]; then
          echo "Unknown service: $service"
          usage
          exit 1
        fi
        if [[ ${#DISABLED_SERVICES[@]} -eq 0 ]] || ! contains_service "$mapped" "${DISABLED_SERVICES[@]}"; then
          DISABLED_SERVICES+=("$mapped")
        fi
      done
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1"
      usage
      exit 1
      ;;
  esac
  shift
done

DOCKER_SERVICES=()
for service in "${ALL_SERVICES[@]}"; do
  if [[ ${#DISABLED_SERVICES[@]} -eq 0 ]] || ! contains_service "$service" "${DISABLED_SERVICES[@]}"; then
    DOCKER_SERVICES+=("$service")
  fi
done

RUNTIME_SERVICES=("${DOCKER_SERVICES[@]}")

if [[ ${#DOCKER_SERVICES[@]} -eq 0 ]]; then
  echo "No services selected to run."
  exit 1
fi

if contains_service "tileserver" "${DOCKER_SERVICES[@]}"; then
  if [[ ! -f services/data/build/constituencies.mbtiles ]]; then
    echo "Missing tiles data file: services/data/build/constituencies.mbtiles"
    echo "Run ./scripts/build_data.sh first."
    exit 1
  fi
fi

cleanup() {
  echo
  echo "Stopping dev containers..."
  docker compose -f docker-compose.yml -f docker-compose.dev.yml down --remove-orphans >/dev/null 2>&1 || true
}

trap cleanup SIGINT SIGTERM EXIT

echo "Running HomeDive containerized dev stack..."
echo "Enabled services: ${DOCKER_SERVICES[*]}"

if contains_service "frontend" "${DOCKER_SERVICES[@]}"; then
  if ! contains_service "backend" "${DOCKER_SERVICES[@]}"; then
    if [[ -n "${FRONTEND_API_BASE_URL:-}" ]]; then
      FRONTEND_API_BASE_URL_VALUE="$(normalise_host_backend_url "${FRONTEND_API_BASE_URL}")"
      echo "Backend is disabled; frontend API_BASE_URL will use ${FRONTEND_API_BASE_URL_VALUE}"
    else
      FRONTEND_API_BASE_URL_VALUE="$(
        read_env_file_value "services/frontend/.env.local" "API_BASE_URL" \
          || {
            echo "FRONTEND_API_BASE_URL must be set or services/frontend/.env.local must define API_BASE_URL when backend is disabled" >&2
            exit 1
          }
      )"
      FRONTEND_API_BASE_URL_VALUE="$(normalise_host_backend_url "${FRONTEND_API_BASE_URL_VALUE}")"
      echo "Backend is disabled; frontend API_BASE_URL will use services/frontend/.env.local value ${FRONTEND_API_BASE_URL_VALUE}"
    fi
  elif [[ -n "${FRONTEND_API_BASE_URL:-}" ]]; then
    FRONTEND_API_BASE_URL_VALUE="${FRONTEND_API_BASE_URL}"
    echo "Frontend API_BASE_URL will use ${FRONTEND_API_BASE_URL_VALUE}"
  else
    FRONTEND_API_BASE_URL_VALUE="http://backend:8000"
    echo "Frontend API_BASE_URL will use internal backend URL ${FRONTEND_API_BASE_URL_VALUE}"
  fi
fi

NEEDS_REDIS=false
if contains_service "backend" "${DOCKER_SERVICES[@]}"; then
  NEEDS_REDIS=true
elif contains_service "frontend" "${DOCKER_SERVICES[@]}" && is_host_backend_url "${FRONTEND_API_BASE_URL_VALUE:-}"; then
  NEEDS_REDIS=true
fi

if [[ "$NEEDS_REDIS" == true ]]; then
  RUNTIME_SERVICES+=("redis")
  echo "Supporting services: redis"
fi

echo "Press Ctrl+C to stop."

FRONTEND_API_BASE_URL="$FRONTEND_API_BASE_URL_VALUE" \
  docker compose -f docker-compose.yml -f docker-compose.dev.yml up --no-deps "${RUNTIME_SERVICES[@]}"
