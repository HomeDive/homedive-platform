#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILES=(-f "$ROOT_DIR/docker-compose.yml")

printf "Running containerised tests...\n"
printf "[frontend-unit] Running unit tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps frontend sh -c "npm run test:unit"
printf "[frontend-integration] Running integration tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps frontend sh -c "npm run test:integration"
printf "[frontend-e2e] Running e2e tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps frontend sh -c \
  "npm run test:e2e"
printf "[frontend-coverage] Running coverage\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps frontend sh -c "npm run test:coverage"

printf "[backend-unit] Running unit tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps backend sh -c "/app/.venv/bin/pytest tests/unit"
printf "[backend-integration] Running integration tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps backend sh -c "/app/.venv/bin/pytest tests/integration"
printf "[backend-e2e] Running e2e tests\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps backend sh -c "/app/.venv/bin/pytest tests/e2e"
printf "[backend-coverage] Running coverage\n"
docker compose "${COMPOSE_FILES[@]}" run --rm --no-deps backend sh -c \
  "/app/.venv/bin/pytest \
    --cov=app.http_server \
    --cov=app.data_store \
    --cov=app.modules_chain \
    --cov=app.db_interface \
    --cov-report=term-missing"
printf "All enabled test suites completed.\n"
