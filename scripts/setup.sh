#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --recursive

echo "Checking submodule status..."
git submodule status

echo "Creating env files from examples..."
cp -n services/backend/.env.example services/backend/.env
cp -n services/frontend/.env.example services/frontend/.env.local
cp -n services/data/.env.example services/data/.env

echo "Building Docker images..."
docker compose build

echo "Setup complete"
