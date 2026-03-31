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
if contains_service "backend" "${DOCKER_SERVICES[@]}"; then
  RUNTIME_SERVICES+=("redis")
fi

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
if contains_service "backend" "${DOCKER_SERVICES[@]}"; then
  echo "Supporting services: redis"
fi

FRONTEND_API_BASE_URL_VALUE="${FRONTEND_API_BASE_URL:-http://backend:8000}"
if contains_service "frontend" "${DOCKER_SERVICES[@]}"; then
  if ! contains_service "backend" "${DOCKER_SERVICES[@]}"; then
    FRONTEND_API_BASE_URL_VALUE="${FRONTEND_API_BASE_URL:?FRONTEND_API_BASE_URL must be set when backend is disabled}"
    echo "Backend is disabled; frontend API_BASE_URL will use ${FRONTEND_API_BASE_URL_VALUE}"
  elif [[ -n "${FRONTEND_API_BASE_URL:-}" ]]; then
    echo "Frontend API_BASE_URL will use ${FRONTEND_API_BASE_URL_VALUE}"
  else
    echo "Frontend API_BASE_URL will use internal backend URL ${FRONTEND_API_BASE_URL_VALUE}"
  fi
fi

echo "Press Ctrl+C to stop."

FRONTEND_API_BASE_URL="$FRONTEND_API_BASE_URL_VALUE" \
  docker compose -f docker-compose.yml -f docker-compose.dev.yml up --no-deps "${RUNTIME_SERVICES[@]}"
