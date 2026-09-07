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
require_directory "$build_dir/tiles"

tiles_dir="$build_dir/tiles"
s3_prefix="s3://${bucket_name}/releases/${data_version}/"
tiles_uri="s3://${bucket_name}/tiles/"

echo "Uploading data release to ${s3_prefix}" >&2
aws_cli s3 sync "$build_dir/" "$s3_prefix" \
  --delete \
  --exclude "constituencies.mbtiles" \
  --exclude "tiles/*" >&2

# Vector tiles are stored gzipped so CloudFront serves them pre-compressed
# rather than compressing every tile on the fly.
staged_tiles_dir="$(mktemp -d)"
trap 'rm -rf "$staged_tiles_dir"' EXIT

while IFS= read -r -d '' tile_path; do
  relative_path="${tile_path#"$tiles_dir/"}"
  mkdir -p "$staged_tiles_dir/$(dirname "$relative_path")"
  gzip -9 -c "$tile_path" > "$staged_tiles_dir/$relative_path"
done < <(find "$tiles_dir" -type f -name '*.pbf' -print0)

echo "Uploading vector tiles to ${tiles_uri}" >&2
aws_cli s3 sync "$staged_tiles_dir/" "$tiles_uri" \
  --delete \
  --content-type "application/x-protobuf" \
  --content-encoding "gzip" \
  --cache-control "public, max-age=2592000" >&2

if distribution_id="$(terraform_output cloudfront_distribution_id 2>/dev/null)" && [[ -n "$distribution_id" ]]; then
  echo "Invalidating CloudFront tiles path on ${distribution_id}" >&2
  aws_cli cloudfront create-invalidation \
    --distribution-id "$distribution_id" \
    --paths "/tiles/*" >&2
fi

printf '%s\n' "$data_version"
