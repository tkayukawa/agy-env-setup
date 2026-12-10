#!/usr/bin/env bash
# Scaffolds an isolated per-GCP-project Terraform directory calling infra/terraform/gcp.
# Creates service accounts named:
#   - agent-<operator-name>-reader (roles/reader)
#   - agent-<operator-name>-writer (roles/writer)
#   - agent-<operator-name>-admin  (roles/admin)
# Defaults to local/gcp/<project-id>-<operator-name>/ (gitignored in agy-env-setup).
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

usage() {
  cat >&2 <<'EOF'
Usage:
  ./scripts/new-gcp-project-tf.sh [--update] <gcp-project-id> <operator-name> <operator-email> [output-dir]

Examples:
  # 1) Local gitignored workspace inside agy-env-setup:
  ./scripts/new-gcp-project-tf.sh my-dev-project-123 tkayukawa taro@example.com

  # 2) Update main.tf/tfvars in-place while keeping existing terraform.tfstate:
  ./scripts/new-gcp-project-tf.sh --update my-dev-project-123 tkayukawa taro@example.com

  # 3) Inside a customer's private repository (uses remote GitHub module URL):
  ./scripts/new-gcp-project-tf.sh client-a-dev tkayukawa taro@example.com ~/clients/client-a/infra/agent-iam/dev-tkayukawa
EOF
  exit 2
}

UPDATE_MODE=0
if [ "${1:-}" = "--update" ]; then
  UPDATE_MODE=1
  shift
fi

[ $# -ge 3 ] || usage
PROJECT_ID="$1"
OPERATOR_NAME="$2"
OPERATOR_EMAIL="$3"
OUT_DIR="${4:-$KIT_ROOT/local/gcp/${PROJECT_ID}-${OPERATOR_NAME}}"

if ! [[ "$OPERATOR_NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || [ "${#OPERATOR_NAME}" -gt 17 ]; then
  echo "Error: <operator-name> ('$OPERATOR_NAME') must be lowercase alphanumeric/hyphen and <= 17 chars (so agent-<name>-reader <= 30 chars)." >&2
  exit 1
fi

if [[ "$OUT_DIR" == "$KIT_ROOT"* ]]; then
  MODULE_SOURCE="$KIT_ROOT/infra/terraform/gcp"
else
  MODULE_SOURCE="git::https://github.com/tkayukawa/agy-env-setup.git//infra/terraform/gcp?ref=main"
fi

mkdir -p "$OUT_DIR"

if [ -f "$OUT_DIR/main.tf" ] && [ "$UPDATE_MODE" -eq 0 ]; then
  echo "Error: $OUT_DIR/main.tf already exists. Pass --update to overwrite main.tf/tfvars while keeping terraform.tfstate." >&2
  exit 1
fi

cat > "$OUT_DIR/main.tf" <<EOF
terraform {
  required_version = ">= 1.5.0"

  # Optional: uncomment to store state in GCS instead of local terraform.tfstate
  # backend "gcs" {
  #   bucket = "${PROJECT_ID}-tfstate"
  #   prefix = "agy-agent-iam/${OPERATOR_NAME}"
  # }

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
}

variable "project_id" {
  type = string
}

variable "operator_name" {
  type = string
}

variable "operator_members" {
  type = list(string)
}

variable "reader_roles" {
  type    = list(string)
  default = ["roles/reader"]
}

variable "writer_roles" {
  type    = list(string)
  default = ["roles/writer"]
}

variable "admin_roles" {
  type    = list(string)
  default = ["roles/admin"]
}

variable "enable_admin_sa" {
  type    = bool
  default = true
}

module "agent_iam" {
  source = "${MODULE_SOURCE}"

  project_id       = var.project_id
  operator_name    = var.operator_name
  operator_members = var.operator_members
  reader_roles     = var.reader_roles
  writer_roles     = var.writer_roles
  admin_roles      = var.admin_roles
  enable_admin_sa  = var.enable_admin_sa
}

output "reader_service_account_email" {
  value = module.agent_iam.reader_service_account_email
}

output "writer_service_account_email" {
  value = module.agent_iam.writer_service_account_email
}

output "admin_service_account_email" {
  value = module.agent_iam.admin_service_account_email
}
EOF

cat > "$OUT_DIR/terraform.tfvars" <<EOF
project_id    = "${PROJECT_ID}"
operator_name = "${OPERATOR_NAME}"

operator_members = [
  "user:${OPERATOR_EMAIL}"
]

reader_roles    = ["roles/reader"]
writer_roles    = ["roles/writer"]
admin_roles     = ["roles/admin"]
enable_admin_sa = true
EOF

echo "[OK] Created per-project/operator Terraform config in: $OUT_DIR"
echo "     Reader SA : agent-${OPERATOR_NAME}-reader@${PROJECT_ID}.iam.gserviceaccount.com"
echo "     Writer SA : agent-${OPERATOR_NAME}-writer@${PROJECT_ID}.iam.gserviceaccount.com"
echo "     Admin  SA : agent-${OPERATOR_NAME}-admin@${PROJECT_ID}.iam.gserviceaccount.com"
echo "Next steps:"
echo "  cd $OUT_DIR"
echo "  terraform init && terraform plan && terraform apply"
