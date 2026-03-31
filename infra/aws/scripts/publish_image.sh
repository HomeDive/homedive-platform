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
  IMAGE_TAG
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

tag="${IMAGE_TAG:?IMAGE_TAG must be set}"
repo_url="$(ecr_repo_url "$service")"
image_uri="${repo_url}:${tag}"
context_dir="$(service_dir "$service")"

ensure_ecr_repo "$service"

echo "Publishing ${service} image to ${image_uri}" >&2
docker_login_ecr >&2

docker build --platform linux/amd64 -t "${service}:${tag}" "$context_dir" >&2
docker tag "${service}:${tag}" "$image_uri" >&2
docker push "$image_uri" >&2

printf '%s\n' "$image_uri"
