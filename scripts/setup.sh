#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --recursive

echo "Checking submodule status..."
git submodule status

echo "Building Docker images..."
docker compose build

echo "Setup complete."
