#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AWS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$AWS_DIR/../.." && pwd)"
TERRAFORM_DIR="$AWS_DIR/terraform"

tfvars_file() {
  if [[ -f "$TERRAFORM_DIR/terraform.tfvars" ]]; then
    printf '%s\n' "$TERRAFORM_DIR/terraform.tfvars"
    return
  fi

  printf '%s\n' "$TERRAFORM_DIR/terraform.tfvars.example"
}

tfvar_string() {
  local key="$1"
  local file
  file="$(tfvars_file)"

  awk -F'=' -v key="$key" '
    $1 ~ "^[[:space:]]*" key "[[:space:]]*$" {
      value = $2
      sub(/^[[:space:]]*/, "", value)
      sub(/[[:space:]]*$/, "", value)
      gsub(/^"/, "", value)
      gsub(/"$/, "", value)
      print value
      exit
    }
  ' "$file"
}

aws_region() {
  printf '%s\n' "${AWS_REGION:?AWS_REGION must be set}"
}

aws_profile() {
  printf '%s\n' "${AWS_PROFILE:?AWS_PROFILE must be set}"
}

project_name() {
  printf '%s\n' "$(tfvar_string project_name)"
}

frontend_domain() {
  printf '%s\n' "$(tfvar_string frontend_domain)"
}

frontend_domain_host() {
  local domain
  domain="$(frontend_domain)"
  domain="${domain#https://}"
  domain="${domain#http://}"
  domain="${domain%/}"
  printf '%s\n' "$domain"
}

data_artifacts_bucket_name() {
  terraform_output data_artifacts_bucket
}

aws_cli() {
  aws --profile "$(aws_profile)" "$@"
}

aws_profile_hint() {
  printf '%s\n' "--profile $(aws_profile)"
}

require_aws_cli_auth() {
  if aws_cli sts get-caller-identity --query Account --output text >/dev/null 2>&1; then
    return
  fi

  local profile_hint
  profile_hint="$(aws_profile_hint)"

  echo "AWS CLI is not configured or the current credentials are invalid." >&2
  if [[ -n "$profile_hint" ]]; then
    echo "Run \`aws configure ${profile_hint}\` first, then retry." >&2
  else
    echo "Run \`aws configure\` first, then retry." >&2
  fi
  exit 1
}

aws_account_id() {
  aws_cli sts get-caller-identity --query Account --output text
}

ecr_repo_name() {
  local service="$1"
  printf '%s-%s\n' "$(project_name)" "$service"
}

require_ecr_repo() {
  local service="$1"

  if aws_cli ecr describe-repositories \
    --region "$(aws_region)" \
    --repository-names "$(ecr_repo_name "$service")" >/dev/null 2>&1; then
    return
  fi

  echo "ECR repository $(ecr_repo_name "$service") is missing in $(aws_region); run Terraform apply before publishing." >&2
  exit 1
}

require_data_artifacts_bucket() {
  local bucket_name
  bucket_name="$(data_artifacts_bucket_name)"

  if aws_cli s3api head-bucket --bucket "$bucket_name" >/dev/null 2>&1; then
    return
  fi

  echo "Data artefacts bucket ${bucket_name} is missing; run Terraform apply before publishing data." >&2
  exit 1
}

docker_login_ecr() {
  aws_cli ecr get-login-password --region "$(aws_region)" \
    | docker login --username AWS --password-stdin \
      "$(aws_account_id).dkr.ecr.$(aws_region).amazonaws.com"
}

service_dir() {
  local service="$1"
  printf '%s/services/%s\n' "$REPO_ROOT" "$service"
}

service_git_sha() {
  local service="$1"
  git -C "$(service_dir "$service")" rev-parse --short HEAD
}

require_file() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "Missing required file: $path" >&2
    exit 1
  fi
}

require_directory() {
  local path="$1"
  if [[ ! -d "$path" ]]; then
    echo "Missing required directory: $path" >&2
    exit 1
  fi
}

terraform_var_args() {
  local args=()

  [[ -n "${BACKEND_IMAGE:-}" ]] && args+=("-var=backend_image=${BACKEND_IMAGE}")
  [[ -n "${FRONTEND_DOMAIN:-}" ]] && args+=("-var=frontend_domain=${FRONTEND_DOMAIN}")
  [[ -n "${DATA_VERSION:-}" ]] && args+=("-var=data_version=${DATA_VERSION}")

  if [[ ${#args[@]} -gt 0 ]]; then
    printf '%s\n' "${args[@]}"
  fi
}

terraform_output() {
  local name="$1"
  terraform -chdir="$TERRAFORM_DIR" output -raw "$name"
}
