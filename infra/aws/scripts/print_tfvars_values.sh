#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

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

backend_digest="$(latest_image_digest backend)"
data_version="$(latest_data_version)"

cat <<EOF
backend_image = "$(terraform_output backend_ecr_repo_url)@${backend_digest}"
data_version = "${data_version}"
EOF
