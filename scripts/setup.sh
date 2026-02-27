#!/bin/bash
set -euo pipefail

echo "Setting up HomeDive Platform..."

if ! command -v npm >/dev/null 2>&1; then
  echo "npm is required but was not found."
  exit 1
fi

if ! command -v poetry >/dev/null 2>&1; then
  echo "poetry is required but was not found."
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

echo "Initializing Git submodules..."
git submodule sync --recursive
git submodule update --init --recursive

echo "Checking submodule status..."
git submodule status

echo "Ensuring service env files exist..."
if [[ ! -f services/backend/.env ]]; then
  cp services/backend/.env.example services/backend/.env
  echo "Created services/backend/.env from .env.example"
fi
if [[ ! -f services/frontend/.env.local ]]; then
  cp services/frontend/.env.example services/frontend/.env.local
  echo "Created services/frontend/.env.local from .env.example"
fi
if [[ ! -f services/data/.env ]]; then
  cp services/data/.env.example services/data/.env
  echo "Created services/data/.env from .env.example"
fi

echo "Installing frontend dependencies..."
(
  cd services/frontend
  npm install
)

echo "Installing backend dependencies..."
(
  cd services/backend
  poetry install --no-root
)

echo "Installing data dependencies..."
(
  cd services/data
  poetry install --no-root
)

echo "Building all services..."
docker compose build

echo "Setup complete."
