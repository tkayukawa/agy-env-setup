output "readonly_role_arn" {
  value = aws_iam_role.agent_readonly.arn
}

output "deployer_role_arn" {
  value = aws_iam_role.agent_deployer.arn
}

output "permission_boundary_arn" {
  value = aws_iam_policy.agent_boundary.arn
}
