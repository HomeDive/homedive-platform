#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/publish_image.sh <frontend|backend> [tag]

Defaults:
  tag = short git SHA of the target service repo HEAD

Environment:
  AWS_REGION
  AWS_PROFILE (defaults to homedive)
  IMAGE_TAG
EOF
}

if [[ $# -lt 1 || $# -gt 2 ]]; then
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

tag="${IMAGE_TAG:-${2:-$(service_git_sha "$service")}}"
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
