#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/publish_image.sh <frontend|backend>

Environment:
  AWS_REGION
  AWS_PROFILE
  IMAGE_TAG   (optional — defaults to short git SHA)
EOF
}

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

service="$1"
if [[ "$service" != "frontend" && "$service" != "backend" ]]; then
  echo "Unsupported service: $service" >&2
  usage
  exit 1
fi

require_aws_cli_auth

tag="${IMAGE_TAG:-$(git -C "$(service_dir "$service")" rev-parse --short HEAD)}"
context_dir="$(service_dir "$service")"
tmp_context_dir=""

cleanup() {
  if [[ -n "$tmp_context_dir" ]]; then
    rm -rf "$tmp_context_dir"
  fi
}
trap cleanup EXIT

publish_frontend_static() {
  local frontend_dir
  local output_dir
  local bucket_name
  local distribution_id

  frontend_dir="$(service_dir frontend)"
  output_dir="$frontend_dir/out"
  bucket_name="$(terraform_output frontend_static_bucket)"
  distribution_id="$(terraform_output cloudfront_distribution_id)"

  echo "Building frontend static export" >&2
  (
    cd "$frontend_dir"
    NEXT_PUBLIC_API_BASE_URL="" npm run build
  ) >&2

  require_file "$output_dir/index.html"

  echo "Syncing frontend static assets to s3://${bucket_name}" >&2
  aws_cli s3 sync "$output_dir/" "s3://${bucket_name}/" \
    --delete \
    --exclude "_next/static/*" \
    --cache-control "public, max-age=0, must-revalidate" >&2

  if [[ -d "$output_dir/_next/static" ]]; then
    aws_cli s3 sync "$output_dir/_next/static/" "s3://${bucket_name}/_next/static/" \
      --delete \
      --cache-control "public, max-age=31536000, immutable" >&2
  fi

  echo "Invalidating CloudFront distribution ${distribution_id}" >&2
  aws_cli cloudfront create-invalidation \
    --distribution-id "$distribution_id" \
    --paths "/*" >&2

  printf '%s\n' "s3://${bucket_name}"
}

prepare_backend_context() {
  local source_dir
  local data_dir

  source_dir="$(service_dir backend)"
  data_dir="$REPO_ROOT/services/data/build"
  tmp_context_dir="$(mktemp -d)"

  require_file "$data_dir/manifest.json"
  require_file "$data_dir/feature_meta.json"
  require_file "$data_dir/features_data.parquet"

  rsync -a \
    --exclude '.venv' \
    --exclude '__pycache__' \
    --exclude '.pytest_cache' \
    --exclude '.ruff_cache' \
    "$source_dir/" "$tmp_context_dir/"

  mkdir -p "$tmp_context_dir/data/current"
  cp "$data_dir/manifest.json" "$tmp_context_dir/data/current/manifest.json"
  cp "$data_dir/feature_meta.json" "$tmp_context_dir/data/current/feature_meta.json"
  cp "$data_dir/features_data.parquet" "$tmp_context_dir/data/current/features_data.parquet"

  printf '%s\n' "$tmp_context_dir"
}

if [[ "$service" == "frontend" ]]; then
  publish_frontend_static
  exit 0
fi

require_ecr_repo "$service"

repo_url="$(terraform_output backend_ecr_repo_url)"
image_uri="${repo_url}:${tag}"

echo "Publishing ${service} image to ${image_uri}" >&2
docker_login_ecr >&2

if [[ "$service" == "backend" ]]; then
  context_dir="$(prepare_backend_context)"
  docker buildx build \
    --platform linux/amd64 \
    --provenance=false \
    --sbom=false \
    -t "$image_uri" \
    --push \
    "$context_dir" >&2
else
  docker build --platform linux/amd64 -t "${service}:${tag}" "$context_dir" >&2
  docker tag "${service}:${tag}" "$image_uri" >&2
  docker push "$image_uri" >&2
fi

# Remove all old images (tagged and untagged), keeping only the one just pushed
repo_name="$(ecr_repo_name "$service")"
new_digest="$(
  aws_cli ecr describe-images \
    --repository-name "$repo_name" \
    --region "$(aws_region)" \
    --image-ids "imageTag=${tag}" \
    --query 'imageDetails[0].imageDigest' \
    --output text
)"

old_digests="$(
  aws_cli ecr describe-images \
    --repository-name "$repo_name" \
    --region "$(aws_region)" \
    --query "imageDetails[?imageDigest!='${new_digest}'].imageDigest" \
    --output text
)"

if [[ -n "$old_digests" && "$old_digests" != "None" ]]; then
  image_ids=()
  for digest in $old_digests; do
    image_ids+=("imageDigest=$digest")
  done
  aws_cli ecr batch-delete-image \
    --repository-name "$repo_name" \
    --region "$(aws_region)" \
    --image-ids "${image_ids[@]}" >&2
  echo "Removed ${#image_ids[@]} old image(s) from ${repo_name}" >&2
fi

if [[ "$service" == "backend" ]]; then
  printf '%s@%s\n' "$repo_url" "$new_digest"
else
  printf '%s\n' "$image_uri"
fi
