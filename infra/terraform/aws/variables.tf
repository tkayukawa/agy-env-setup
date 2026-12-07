variable "name_prefix" {
  type        = string
  description = "Prefix for IAM role/policy names (e.g., client-dev)."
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
  description = "Allowed AWS regions enforced by the permission boundary."
}

variable "readonly_policy_arns" {
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
  description = "IAM policies attached to the readonly AI agent role."
}

variable "deployer_policy_arns" {
  type        = list(string)
  default     = []
  description = "Least-privilege IAM policies attached to the dev deployer AI agent role."
}
