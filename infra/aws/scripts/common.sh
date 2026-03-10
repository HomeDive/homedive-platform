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
  printf '%s\n' "${AWS_REGION:-$(tfvar_string aws_region)}"
}

project_name() {
  printf '%s\n' "$(tfvar_string project_name)"
}

environment_name() {
  printf '%s\n' "$(tfvar_string environment)"
}

aws_cli() {
  if [[ -n "${AWS_PROFILE:-}" ]]; then
    aws --profile "$AWS_PROFILE" "$@"
  else
    aws "$@"
  fi
}

aws_account_id() {
  aws_cli sts get-caller-identity --query Account --output text
}

ecr_repo_name() {
  local service="$1"
  printf '%s-%s-%s\n' "$(project_name)" "$(environment_name)" "$service"
}

ecr_repo_url() {
  local service="$1"
  printf '%s.dkr.ecr.%s.amazonaws.com/%s\n' \
    "$(aws_account_id)" \
    "$(aws_region)" \
    "$(ecr_repo_name "$service")"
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

terraform_var_args() {
  local args=()

  [[ -n "${FRONTEND_IMAGE:-}" ]] && args+=("-var=frontend_image=${FRONTEND_IMAGE}")
  [[ -n "${BACKEND_IMAGE:-}" ]] && args+=("-var=backend_image=${BACKEND_IMAGE}")
  [[ -n "${TILESERVER_IMAGE:-}" ]] && args+=("-var=tileserver_image=${TILESERVER_IMAGE}")
  [[ -n "${FRONTEND_DOMAIN:-}" ]] && args+=("-var=frontend_domain=${FRONTEND_DOMAIN}")
  [[ -n "${DATA_VERSION:-}" ]] && args+=("-var=data_version=${DATA_VERSION}")

  printf '%s\n' "${args[@]}"
}
