#!/bin/bash
set -euo pipefail

echo "Building HomeDive data..."
docker compose run --build --rm data

echo "Data build complete"
if [[ ! -f services/data/build/constituencies.pmtiles ]]; then
  echo "Missing PMTiles data file: services/data/build/constituencies.pmtiles" >&2
  exit 1
fi
