#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

latest_image_tag() {
  local service="$1"
  local tag

  tag="$(
    aws_cli ecr describe-images \
    --repository-name "$(ecr_repo_name "$service")" \
    --region "$(aws_region)" \
    --filter tagStatus=TAGGED \
    --query 'sort_by(imageDetails, &imagePushedAt)[-1].imageTags[0]' \
    --output text
  )"

  if [[ -z "$tag" || "$tag" == "None" ]]; then
    echo "No tagged image found in ECR repo $(ecr_repo_name "$service")" >&2
    exit 1
  fi

  printf '%s\n' "$tag"
}

latest_image_digest() {
  local service="$1"
  local digest

  digest="$(
    aws_cli ecr describe-images \
    --repository-name "$(ecr_repo_name "$service")" \
    --region "$(aws_region)" \
    --filter tagStatus=TAGGED \
    --query 'sort_by(imageDetails, &imagePushedAt)[-1].imageDigest' \
    --output text
  )"

  if [[ -z "$digest" || "$digest" == "None" ]]; then
    echo "No tagged image digest found in ECR repo $(ecr_repo_name "$service")" >&2
    exit 1
  fi

  printf '%s\n' "$digest"
}

latest_data_version() {
  local latest_key

  latest_key="$(
    aws_cli s3api list-objects-v2 \
      --bucket "$(data_artifacts_bucket_name)" \
      --prefix releases/ \
      --query 'reverse(sort_by(Contents, &LastModified))[0].Key' \
      --output text
  )"

  printf '%s\n' "$latest_key" | cut -d/ -f2
}

require_aws_cli_auth

frontend_tag="$(latest_image_tag frontend)"
backend_digest="$(latest_image_digest backend)"
data_version="$(latest_data_version)"
frontend_host="$(frontend_domain_host)"
frontend_acm_certificate_arn=""

if [[ -n "$frontend_host" ]]; then
  frontend_acm_certificate_arn="$(find_acm_certificate_arn "$frontend_host" || true)"
fi

if [[ -z "$frontend_acm_certificate_arn" ]]; then
  echo "No issued ACM certificate found for ${frontend_host:-the configured frontend domain} in $(aws_region)." >&2
fi

cat <<EOF
frontend_acm_certificate_arn = "${frontend_acm_certificate_arn}"
frontend_image = "$(ecr_repo_url frontend):${frontend_tag}"
backend_image = "$(ecr_repo_url backend)@${backend_digest}"
data_version = "${data_version}"
EOF
