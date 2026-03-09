#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --remote --recursive

echo "Aligning submodule origins and main branches..."
git submodule foreach --recursive '
url=$(git config -f "$toplevel/.gitmodules" --get "submodule.$name.url")
git remote set-url origin "$url"
git checkout main
git branch --set-upstream-to=origin/main main || true
'

echo "Checking submodule status..."
git submodule status

echo "Creating env files from examples..."
[[ -f services/backend/.env ]] || cp services/backend/.env.example services/backend/.env
[[ -f services/frontend/.env.local ]] || cp services/frontend/.env.example services/frontend/.env.local
[[ -f services/data/.env ]] || cp services/data/.env.example services/data/.env

echo "Building Docker images..."
docker compose build

echo "Setup complete"
