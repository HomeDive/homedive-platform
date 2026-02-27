#!/bin/bash
set -euo pipefail

echo "Building HomeDive data..."
docker compose run --build --rm homedive-data
echo "Data build complete."
