output "reader_role_arn" {
  value = aws_iam_role.agent_reader.arn
}

output "writer_role_arn" {
  value = aws_iam_role.agent_writer.arn
}

output "admin_role_arn" {
  value = var.enable_admin_role ? aws_iam_role.agent_admin[0].arn : null
}
