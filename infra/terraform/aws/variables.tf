variable "operator_name" {
  type        = string
  description = "Human operator identifier used in IAM role names: agent-<operator_name>-reader|writer|admin."
}

variable "trusted_principal_arns" {
  type        = list(string)
  description = "IAM user/SSO role ARNs allowed to assume the AI agent roles."
}

variable "max_session_duration" {
  type        = number
  default     = 3600
  description = "Maximum STS session duration in seconds (900-3600 recommended)."
}

variable "require_mfa" {
  type        = bool
  default     = false
  description = "Set true when assuming from IAM users with MFA; false when assuming from SSO/Identity Center."
}

variable "allowed_regions" {
  type        = list(string)
  default     = ["ap-northeast-1"]
  description = "Allowed AWS regions enforced by the non-admin permission boundary."
}

variable "reader_policy_arns" {
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
  description = "IAM policies attached to agent-<operator_name>-reader."
}

variable "writer_policy_arns" {
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/PowerUserAccess"]
  description = "IAM policies attached to agent-<operator_name>-writer (bounded by non-admin boundary blocking iam:*)."
}

variable "admin_policy_arns" {
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/AdministratorAccess"]
  description = "IAM policies attached to agent-<operator_name>-admin (bounded by admin boundary blocking org/CloudTrail tampering)."
}

variable "enable_admin_role" {
  type        = bool
  default     = true
  description = "Whether to provision agent-<operator_name>-admin."
}
