#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

if ! command -v git >/dev/null 2>&1; then
  echo "git is required but was not found."
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "docker is required but was not found."
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "Docker is not running. Please start Docker first."
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "docker compose not found. Please install Docker Compose v2."
  exit 1
fi

ensure_submodule_registered() {
  local path="$1"
  local url="$2"

  if git ls-files --stage -- "$path" | awk '{print $1}' | grep -q '^160000$'; then
    return 0
  fi

  echo "Registering missing submodule gitlink: $path"
  mkdir -p "$(dirname "$path")"
  git submodule add --force "$url" "$path"
}

if [[ ! -f .gitmodules ]]; then
  echo "Missing .gitmodules file."
  exit 1
fi

echo "Ensuring submodules from .gitmodules are registered..."
while IFS=$'\n' read -r line; do
  key="$(echo "$line" | awk '{print $1}')"
  path="$(echo "$line" | cut -d' ' -f2-)"
  name="${key#submodule.}"
  name="${name%.path}"
  url="$(git config -f .gitmodules --get "submodule.${name}.url")"

  if [[ -z "$path" || -z "$url" ]]; then
    echo "Invalid submodule entry in .gitmodules for $name"
    exit 1
  fi

  ensure_submodule_registered "$path" "$url"
done < <(git config -f .gitmodules --get-regexp '^submodule\..*\.path$')

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --recursive

echo "Checking submodule status..."
git submodule status

echo "Building Docker images..."
docker compose build

echo "Setup complete."
