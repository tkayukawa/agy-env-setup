variable "project_id" {
  type        = string
  description = "Target non-prod GCP project ID."
}

variable "name_prefix" {
  type        = string
  default     = "agy"
  description = "Short prefix for service account IDs (max ~15 chars)."
}

variable "operator_members" {
  type        = list(string)
  description = "Operator principals allowed to impersonate AI agent SAs (e.g., user:ops@example.com or group:dev@example.com)."
}

variable "readonly_roles" {
  type        = list(string)
  default     = ["roles/viewer", "roles/logging.viewer"]
  description = "Least-privilege IAM roles granted to the readonly AI agent SA."
}

variable "deployer_roles" {
  type        = list(string)
  default     = []
  description = "Least-privilege IAM roles granted to the dev deployer AI agent SA (avoid roles/owner or roles/editor)."
}
