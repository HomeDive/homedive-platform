#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

echo "Installing Git hooks..."
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit
chmod +x .githooks/pre-push

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --remote --recursive

echo "Installing pre-commit and pre-push hooks into submodule local hooks..."
git submodule foreach --recursive '
git config --unset core.hooksPath || true
hooks_dir="$(git rev-parse --git-dir)/hooks"
mkdir -p "$hooks_dir"
cp "$toplevel/.githooks/pre-commit" "$hooks_dir/pre-commit"
chmod +x "$hooks_dir/pre-commit"
cp "$toplevel/.githooks/pre-push" "$hooks_dir/pre-push"
chmod +x "$hooks_dir/pre-push"
'

echo "Aligning submodule origins and main branches..."
git submodule foreach --recursive '
url=$(git config -f "$toplevel/.gitmodules" --get "submodule.$name.url")
git remote set-url origin "$url"
git fetch origin
git checkout main
git branch --set-upstream-to=origin/main main || true
git pull --ff-only origin main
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
