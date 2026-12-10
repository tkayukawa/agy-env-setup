output "reader_service_account_email" {
  value = google_service_account.agent_reader.email
}

output "writer_service_account_email" {
  value = google_service_account.agent_writer.email
}

output "admin_service_account_email" {
  value = var.enable_admin_sa ? google_service_account.agent_admin[0].email : null
}
