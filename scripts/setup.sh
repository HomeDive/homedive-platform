#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

echo "Installing Git hooks..."
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --recursive

echo "Installing pre-commit hooks into submodule local hooks..."
git submodule foreach --recursive '
git config --unset core.hooksPath || true
hooks_dir="$(git rev-parse --git-dir)/hooks"
mkdir -p "$hooks_dir"
cp "$toplevel/.githooks/pre-commit" "$hooks_dir/pre-commit"
chmod +x "$hooks_dir/pre-commit"
'

echo "Aligning submodule origins and main branches..."
git submodule foreach --recursive '
url=$(git config -f "$toplevel/.gitmodules" --get "submodule.$name.url")
git remote set-url origin "$url"
git fetch origin

# Never touch submodules that have local edits or untracked files.
if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
  echo "⚠️  Skipping $name (local changes or untracked files detected)"
  exit 0
fi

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
