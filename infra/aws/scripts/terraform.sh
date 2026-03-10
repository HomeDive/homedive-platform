#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/terraform.sh <init|validate|plan|apply> [terraform args...]

Environment overrides for plan/apply:
  FRONTEND_IMAGE
  BACKEND_IMAGE
  TILESERVER_IMAGE
  FRONTEND_DOMAIN
  DATA_VERSION
  AWS_REGION
  AWS_PROFILE (defaults to homedive)
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 1
fi

command="$1"
shift

require_aws_cli_auth

cd "$TERRAFORM_DIR"

case "$command" in
  init)
    exec terraform init "$@"
    ;;
  validate)
    exec terraform validate "$@"
    ;;
  plan|apply)
    mapfile -t tf_vars < <(terraform_var_args)
    exec terraform "$command" "${tf_vars[@]}" "$@"
    ;;
  *)
    usage
    exit 1
    ;;
esac
