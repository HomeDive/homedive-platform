#!/bin/bash
set -euo pipefail

echo "Pulling HomeDive submodules..."

git submodule sync --recursive

git submodule foreach --recursive '
url=$(git config -f "$toplevel/.gitmodules" --get "submodule.$name.url")
git remote set-url origin "$url"

if [[ -n "$(git status --porcelain --untracked-files=all)" ]]; then
  echo "Skipping $name (local changes or untracked files detected)"
  exit 0
fi

git fetch origin
git checkout main
git branch --set-upstream-to=origin/main main >/dev/null 2>&1 || true
git pull --ff-only origin main
'

echo "Checking submodule status..."
git submodule status
