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
  printf '%s\n' "homedive-data-artefacts"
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

ecr_repo_url() {
  local service="$1"
  printf '%s.dkr.ecr.%s.amazonaws.com/%s\n' \
    "$(aws_account_id)" \
    "$(aws_region)" \
    "$(ecr_repo_name "$service")"
}

find_acm_certificate_arn() {
  local domain="$1"
  local arn
  local candidate_arns

  if [[ -z "$domain" ]]; then
    return 1
  fi

  arn="$(
    aws_cli acm list-certificates \
      --region "$(aws_region)" \
      --certificate-statuses ISSUED \
      --query "CertificateSummaryList[?DomainName=='${domain}'] | [0].CertificateArn" \
      --output text
  )"

  if [[ -n "$arn" && "$arn" != "None" ]]; then
    printf '%s\n' "$arn"
    return 0
  fi

  candidate_arns="$(
    aws_cli acm list-certificates \
      --region "$(aws_region)" \
      --certificate-statuses ISSUED \
      --query 'CertificateSummaryList[].CertificateArn' \
      --output text
  )"

  if [[ -z "$candidate_arns" || "$candidate_arns" == "None" ]]; then
    return 1
  fi

  for arn in $candidate_arns; do
    if [[ "$(
      aws_cli acm describe-certificate \
        --region "$(aws_region)" \
        --certificate-arn "$arn" \
        --query "contains(Certificate.SubjectAlternativeNames, '${domain}')" \
        --output text
    )" == "True" ]]; then
      printf '%s\n' "$arn"
      return 0
    fi
  done

  return 1
}

ensure_ecr_repo() {
  local service="$1"

  if aws_cli ecr describe-repositories \
    --region "$(aws_region)" \
    --repository-names "$(ecr_repo_name "$service")" >/dev/null 2>&1; then
    return
  fi

  aws_cli ecr create-repository \
    --region "$(aws_region)" \
    --repository-name "$(ecr_repo_name "$service")" >/dev/null
}

ensure_data_artifacts_bucket() {
  local bucket_name
  bucket_name="$(data_artifacts_bucket_name)"

  if aws_cli s3api head-bucket --bucket "$bucket_name" >/dev/null 2>&1; then
    return
  fi

  if [[ "$(aws_region)" == "us-east-1" ]]; then
    aws_cli s3api create-bucket --bucket "$bucket_name" >/dev/null
    return
  fi

  aws_cli s3api create-bucket \
    --bucket "$bucket_name" \
    --create-bucket-configuration "LocationConstraint=$(aws_region)" >/dev/null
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

  if [[ ${#args[@]} -gt 0 ]]; then
    printf '%s\n' "${args[@]}"
  fi
}
