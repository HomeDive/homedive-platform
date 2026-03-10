#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common.sh"

usage() {
  cat <<'EOF'
Usage: infra/aws/scripts/terraform.sh <init|validate|plan|apply|destroy> [terraform args...]

Environment overrides for plan/apply/destroy:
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

export AWS_PROFILE="${AWS_PROFILE:-$(aws_profile)}"

cd "$TERRAFORM_DIR"

case "$command" in
  init)
    exec terraform init "$@"
    ;;
  validate)
    exec terraform validate "$@"
    ;;
  plan|apply|destroy)
    tf_vars=()
    while IFS= read -r tf_var; do
      tf_vars+=("$tf_var")
    done < <(terraform_var_args)
    if [[ ${#tf_vars[@]} -gt 0 ]]; then
      exec terraform "$command" "${tf_vars[@]}" "$@"
    fi
    exec terraform "$command" "$@"
    ;;
  *)
    usage
    exit 1
    ;;
esac
