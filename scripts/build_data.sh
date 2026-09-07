#!/bin/bash
set -euo pipefail

echo "Building HomeDive data..."
docker compose run --build --rm data

echo "Data build complete"
if [[ ! -d services/data/build/tiles ]]; then
  echo "Missing vector tiles directory: services/data/build/tiles" >&2
  exit 1
fi
