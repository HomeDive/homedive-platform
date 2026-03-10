#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/publish_data.sh [data_version]

Defaults:
  data_version = short git SHA of services/data HEAD

Environment:
  AWS_REGION
  AWS_PROFILE
  DATA_VERSION
EOF
}

if [[ $# -gt 1 ]]; then
  usage
  exit 1
fi

data_version="${DATA_VERSION:-${1:-$(service_git_sha data)}}"
build_dir="$(service_dir data)/build"
bucket_name="${DATA_ARTIFACTS_BUCKET:-$(printf '%s-%s-data-%s\n' "$(project_name)" "$(environment_name)" "$(aws_account_id)")}"

echo "Building data release ${data_version}" >&2
DATA_VERSION="$data_version" "$REPO_ROOT/scripts/build_data.sh" >&2

require_file "$build_dir/manifest.json"
require_file "$build_dir/feature_meta.json"
require_file "$build_dir/features_raw_data.parquet"
require_file "$build_dir/features_bucketed_data.parquet"
require_file "$build_dir/features_rankings_data.parquet"
require_file "$build_dir/features_normalised_centred_data.parquet"
require_file "$build_dir/constituencies.mbtiles"

manifest_data_version="$(
  python3 - <<'PY' "$build_dir/manifest.json"
import json
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    manifest = json.load(fh)

print(manifest["release_version"])
PY
)"

if [[ "$manifest_data_version" != "$data_version" ]]; then
  echo "Manifest release_version mismatch: expected ${data_version}, got ${manifest_data_version}" >&2
  exit 1
fi

s3_prefix="s3://${bucket_name}/releases/${manifest_data_version}/"

echo "Uploading data release to ${s3_prefix}" >&2
aws_cli s3 sync "$build_dir/" "$s3_prefix" --delete >&2

printf '%s\n' "$manifest_data_version"
