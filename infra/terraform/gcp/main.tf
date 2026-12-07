terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0"
    }
  }
}

# Keyless Service Accounts (never create google_service_account_key)
resource "google_service_account" "agent_readonly" {
  project      = var.project_id
  account_id   = "${var.name_prefix}-agent-ro"
  display_name = "AI Agent ReadOnly (JIT Impersonation)"
  description  = "Short-lived impersonation SA for log inspection and terraform plan."
}

resource "google_service_account" "agent_deployer" {
  project      = var.project_id
  account_id   = "${var.name_prefix}-agent-dep"
  display_name = "AI Agent Dev Deployer (JIT Impersonation)"
  description  = "Short-lived impersonation SA for scoped non-prod deployment and terraform apply."
}

resource "google_project_iam_member" "readonly_roles" {
  for_each = toset(var.readonly_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.agent_readonly.email}"
}

resource "google_project_iam_member" "deployer_roles" {
  for_each = toset(var.deployer_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.agent_deployer.email}"
}

# Grant Service Account Token Creator to human operators for JIT impersonation.
# For stricter governance, prefer Google Cloud PAM (Privileged Access Manager)
# to grant roles/iam.serviceAccountTokenCreator only on approved JIT requests.
resource "google_service_account_iam_member" "readonly_impersonators" {
  for_each           = toset(var.operator_members)
  service_account_id = google_service_account.agent_readonly.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}

resource "google_service_account_iam_member" "deployer_impersonators" {
  for_each           = toset(var.operator_members)
  service_account_id = google_service_account.agent_deployer.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}
