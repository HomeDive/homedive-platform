#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/publish_data.sh

Environment:
  AWS_REGION
  AWS_PROFILE
  DATA_VERSION   (optional — defaults to short git SHA)
EOF
}

if [[ $# -ne 0 ]]; then
  usage
  exit 1
fi

require_aws_cli_auth

data_version="${DATA_VERSION:-$(git -C "$(service_dir data)" rev-parse --short HEAD)}"
build_dir="$(service_dir data)/build"
bucket_name="$(data_artifacts_bucket_name)"

require_data_artifacts_bucket

echo "Building data release ${data_version}" >&2
DATA_VERSION="$data_version" "$REPO_ROOT/scripts/build_data.sh" >&2

require_file "$build_dir/manifest.json"
require_file "$build_dir/feature_meta.json"
require_file "$build_dir/features_data.parquet"
require_file "$build_dir/constituencies.pmtiles"

s3_prefix="s3://${bucket_name}/releases/${data_version}/"
pmtiles_uri="s3://${bucket_name}/tiles/constituencies.pmtiles"

echo "Uploading data release to ${s3_prefix}" >&2
aws_cli s3 sync "$build_dir/" "$s3_prefix" \
  --delete \
  --exclude "constituencies.mbtiles" \
  --exclude "constituencies.pmtiles" >&2

echo "Uploading PMTiles to ${pmtiles_uri}" >&2
aws_cli s3 cp "$build_dir/constituencies.pmtiles" "$pmtiles_uri" \
  --content-type "application/vnd.pmtiles" \
  --cache-control "public, max-age=3600" >&2

if distribution_id="$(terraform_output cloudfront_distribution_id 2>/dev/null)" && [[ -n "$distribution_id" ]]; then
  echo "Invalidating CloudFront tiles path on ${distribution_id}" >&2
  aws_cli cloudfront create-invalidation \
    --distribution-id "$distribution_id" \
    --paths "/tiles/*" >&2
fi

printf '%s\n' "$data_version"
