variable "project_id" {
  type        = string
  description = "Target non-prod GCP project ID."
}

variable "operator_name" {
  type        = string
  description = "Human operator identifier used in SA IDs: agent-<operator_name>-reader|writer|admin (lowercase alphanumeric/hyphen, max 17 chars so full account_id <= 30 chars)."
  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.operator_name)) && length(var.operator_name) <= 17
    error_message = "operator_name must contain only lowercase letters, digits, or hyphens, and be at most 17 characters (GCP SA account_id limit is 30 chars)."
  }
}

variable "operator_members" {
  type        = list(string)
  description = "Operator principals allowed to impersonate AI agent SAs (e.g., user:ops@example.com)."
}

variable "reader_roles" {
  type        = list(string)
  default     = ["roles/reader"]
  description = "IAM roles granted to agent-<operator_name>-reader (modern basic role roles/reader by default)."
}

variable "writer_roles" {
  type        = list(string)
  default     = ["roles/writer"]
  description = "IAM roles granted to agent-<operator_name>-writer (modern basic role roles/writer by default)."
}

variable "admin_roles" {
  type        = list(string)
  default     = ["roles/admin"]
  description = "IAM roles granted to agent-<operator_name>-admin (modern basic role roles/admin by default)."
}

variable "enable_admin_sa" {
  type        = bool
  default     = true
  description = "Whether to provision the agent-<operator_name>-admin service account."
}

variable "enable_required_apis" {
  type        = bool
  default     = true
  description = "Enable iam.googleapis.com and iamcredentials.googleapis.com required for SA impersonation."
}
