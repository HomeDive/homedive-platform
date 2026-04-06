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
repo_url="$(ecr_repo_url "$service")"
image_uri="${repo_url}:${tag}"
context_dir="$(service_dir "$service")"

ensure_ecr_repo "$service"

echo "Publishing ${service} image to ${image_uri}" >&2
docker_login_ecr >&2

docker build --platform linux/amd64 -t "${service}:${tag}" "$context_dir" >&2
docker tag "${service}:${tag}" "$image_uri" >&2
docker push "$image_uri" >&2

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

printf '%s\n' "$image_uri"
