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
  AWS_PROFILE (defaults to homedive)
  DATA_VERSION
EOF
}

if [[ $# -gt 1 ]]; then
  usage
  exit 1
fi

require_aws_cli_auth

data_version="${DATA_VERSION:-${1:-$(service_git_sha data)}}"
build_dir="$(service_dir data)/build"
bucket_name="$(data_artifacts_bucket_name)"

ensure_data_artifacts_bucket

echo "Building data release ${data_version}" >&2
DATA_VERSION="$data_version" "$REPO_ROOT/scripts/build_data.sh" >&2

require_file "$build_dir/manifest.json"
require_file "$build_dir/feature_meta.json"
require_file "$build_dir/features_raw_data.parquet"
require_file "$build_dir/features_bucketed_data.parquet"
require_file "$build_dir/features_rankings_data.parquet"
require_file "$build_dir/features_normalised_centred_data.parquet"
require_file "$build_dir/constituencies.mbtiles"

s3_prefix="s3://${bucket_name}/releases/${data_version}/"

echo "Uploading data release to ${s3_prefix}" >&2
aws_cli s3 sync "$build_dir/" "$s3_prefix" --delete >&2

printf '%s\n' "$data_version"
