#!/bin/bash
set -euo pipefail

ALL_SERVICES=("backend" "frontend" "tileserver" "ollama")
LOCAL_CAPABLE_SERVICES=("backend" "frontend")
DISABLED_SERVICES=()
LOCAL_SERVICES=()
LOCAL_PIDS=()
LOCAL_STARTED=()
HAS_DOCKER_SERVICES=0
CLEANED_UP=0

usage() {
  cat <<EOF
Usage: ./scripts/run.sh [--disable SERVICE[,SERVICE...]]... [--local SERVICE[,SERVICE...]]...

Runs HomeDive services in Docker by default.
You can disable selected Docker services and run supported services locally.

Rules:
- A service passed to --local must also be passed to --disable.
- Only backend and frontend can run locally.

Examples:
  ./scripts/run.sh
  ./scripts/run.sh --disable frontend
  ./scripts/run.sh --disable backend --local backend
  ./scripts/run.sh --disable backend,frontend --local backend,frontend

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
    backend|homedive-backend)
      echo "backend"
      ;;
    frontend|homedive-frontend)
      echo "frontend"
      ;;
    tileserver)
      echo "tileserver"
      ;;
    ollama)
      echo "ollama"
      ;;
    *)
      echo ""
      ;;
  esac
}

display_service_name() {
  echo "$1"
}

add_unique_service() {
  local service="$1"
  local array_name="$2"

  if [[ "$array_name" == "DISABLED_SERVICES" ]]; then
    if [[ ${#DISABLED_SERVICES[@]} -eq 0 ]] || ! contains_service "$service" "${DISABLED_SERVICES[@]}"; then
      DISABLED_SERVICES+=("$service")
    fi
  elif [[ "$array_name" == "LOCAL_SERVICES" ]]; then
    if [[ ${#LOCAL_SERVICES[@]} -eq 0 ]] || ! contains_service "$service" "${LOCAL_SERVICES[@]}"; then
      LOCAL_SERVICES+=("$service")
    fi
  fi
}

parse_service_list() {
  local raw_list="$1"
  local mode="$2"
  local service=""
  local mapped_service=""
  IFS=',' read -r -a items <<<"$raw_list"
  for raw_service in "${items[@]}"; do
    service="$(trim "$raw_service")"
    if [[ -z "$service" ]]; then
      continue
    fi

    mapped_service="$(map_service_name "$service")"
    if [[ -z "$mapped_service" ]]; then
      echo "Unknown service: $service"
      usage
      exit 1
    fi

    if [[ "$mode" == "local" ]] && ! contains_service "$mapped_service" "${LOCAL_CAPABLE_SERVICES[@]}"; then
      echo "Service cannot run locally: $service"
      usage
      exit 1
    fi

    if [[ "$mode" == "disable" ]]; then
      add_unique_service "$mapped_service" "DISABLED_SERVICES"
    else
      add_unique_service "$mapped_service" "LOCAL_SERVICES"
    fi
  done
}

cleanup() {
  if [[ "$CLEANED_UP" -eq 1 ]]; then
    return 0
  fi
  CLEANED_UP=1

  echo
  echo "Stopping local services..."
  for pid in "${LOCAL_PIDS[@]:-}"; do
    if kill -0 "$pid" >/dev/null 2>&1; then
      kill "$pid" >/dev/null 2>&1 || true
    fi
  done

  if [[ "$HAS_DOCKER_SERVICES" -eq 1 ]]; then
    echo "Stopping Docker services..."
    docker compose down --remove-orphans >/dev/null 2>&1 || true
  fi
}

load_env_file() {
  local env_path="$1"
  if [[ -f "$env_path" ]]; then
    set -a
    # shellcheck source=/dev/null
    . "$env_path"
    set +a
  fi
}

ensure_tiles_data_exists() {
  local mbtiles_path="services/data/build/constituencies.mbtiles"
  if [[ ! -f "$mbtiles_path" ]]; then
    echo "Missing tiles data file: $mbtiles_path"
    echo "Run ./scripts/build_data.sh first."
    exit 1
  fi
}

start_local_service() {
  local service="$1"
  case "$service" in
    frontend)
      (
        cd services/frontend
        load_env_file .env.local
        npm run dev
      ) &
      ;;
    backend)
      (
        cd services/backend
        load_env_file .env
        export DATA_DIRECTORY="$(cd ../data/build && pwd)"
        export OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://localhost:11434}"
        poetry run uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
      ) &
      ;;
    *)
      echo "Unsupported local service: $service"
      exit 1
      ;;
  esac

  local pid=$!
  LOCAL_PIDS+=("$pid")
  LOCAL_STARTED+=("$service")
  echo "Started local $service (pid: $pid)"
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
      parse_service_list "$1" "disable"
      ;;
    --local)
      shift
      if [[ $# -eq 0 ]]; then
        echo "Missing service list after --local"
        usage
        exit 1
      fi
      parse_service_list "$1" "local"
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

for ((i=0; i<${#LOCAL_SERVICES[@]}; i++)); do
  service="${LOCAL_SERVICES[$i]}"
  if [[ ${#DISABLED_SERVICES[@]} -eq 0 ]] || ! contains_service "$service" "${DISABLED_SERVICES[@]}"; then
    display_name="$(display_service_name "$service")"
    echo "Invalid configuration: $display_name is set to run locally but is not disabled from Docker."
    echo "Add: --disable $display_name"
    exit 1
  fi
done

DOCKER_SERVICES=()
for service in "${ALL_SERVICES[@]}"; do
  if [[ ${#DISABLED_SERVICES[@]} -eq 0 ]] || ! contains_service "$service" "${DISABLED_SERVICES[@]}"; then
    DOCKER_SERVICES+=("$service")
  fi
done

if contains_service "tileserver" "${DOCKER_SERVICES[@]}"; then
  ensure_tiles_data_exists
fi

if [[ ${#DOCKER_SERVICES[@]} -eq 0 && ${#LOCAL_SERVICES[@]} -eq 0 ]]; then
  echo "No services selected to run."
  exit 1
fi

trap cleanup SIGINT SIGTERM EXIT

echo "Running HomeDive stack..."
echo "Docker services: ${DOCKER_SERVICES[*]:-none}"
echo "Local services: ${LOCAL_SERVICES[*]:-none}"
echo "Press Ctrl+C to stop all services."

for ((i=0; i<${#LOCAL_SERVICES[@]}; i++)); do
  start_local_service "${LOCAL_SERVICES[$i]}"
done

if [[ ${#DOCKER_SERVICES[@]} -gt 0 ]]; then
  HAS_DOCKER_SERVICES=1
  docker compose up --build "${DOCKER_SERVICES[@]}"
else
  while true; do
    for i in "${!LOCAL_PIDS[@]}"; do
      pid="${LOCAL_PIDS[$i]}"
      service="${LOCAL_STARTED[$i]}"
      if ! kill -0 "$pid" >/dev/null 2>&1; then
        echo "Local service exited: $service (pid: $pid)."
        exit 1
      fi
    done
    sleep 1
  done
fi
