output "readonly_service_account_email" {
  value = google_service_account.agent_readonly.email
}

output "deployer_service_account_email" {
  value = google_service_account.agent_deployer.email
}
