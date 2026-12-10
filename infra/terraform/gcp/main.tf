terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0"
    }
  }
}

locals {
  required_apis = var.enable_required_apis ? toset([
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ]) : toset([])
}

resource "google_project_service" "required" {
  for_each           = local.required_apis
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Keyless Service Accounts (never create google_service_account_key)
resource "google_service_account" "agent_reader" {
  project      = var.project_id
  account_id   = "agent-${var.operator_name}-reader"
  display_name = "AI Agent Reader (${var.operator_name})"
  description  = "Short-lived JIT impersonation SA (${var.operator_name}) with roles/reader for inspection and terraform plan."
  depends_on   = [google_project_service.required]
}

resource "google_service_account" "agent_writer" {
  project      = var.project_id
  account_id   = "agent-${var.operator_name}-writer"
  display_name = "AI Agent Writer (${var.operator_name})"
  description  = "Short-lived JIT impersonation SA (${var.operator_name}) with roles/writer for non-IAM resource deployment and terraform apply."
  depends_on   = [google_project_service.required]
}

resource "google_service_account" "agent_admin" {
  count        = var.enable_admin_sa ? 1 : 0
  project      = var.project_id
  account_id   = "agent-${var.operator_name}-admin"
  display_name = "AI Agent Admin (${var.operator_name})"
  description  = "Short-lived JIT impersonation SA (${var.operator_name}) with roles/admin when IAM/project-level changes are required."
  depends_on   = [google_project_service.required]
}

resource "google_project_iam_member" "reader_roles" {
  for_each = toset(var.reader_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.agent_reader.email}"
}

resource "google_project_iam_member" "writer_roles" {
  for_each = toset(var.writer_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.agent_writer.email}"
}

resource "google_project_iam_member" "admin_roles" {
  for_each = var.enable_admin_sa ? toset(var.admin_roles) : toset([])
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.agent_admin[0].email}"
}

# Grant Service Account Token Creator to the human operator for JIT impersonation.
# For stricter governance, Google Cloud PAM can grant roles/iam.serviceAccountTokenCreator on-demand.
resource "google_service_account_iam_member" "reader_impersonators" {
  for_each           = toset(var.operator_members)
  service_account_id = google_service_account.agent_reader.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}

resource "google_service_account_iam_member" "writer_impersonators" {
  for_each           = toset(var.operator_members)
  service_account_id = google_service_account.agent_writer.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}

resource "google_service_account_iam_member" "admin_impersonators" {
  for_each           = var.enable_admin_sa ? toset(var.operator_members) : toset([])
  service_account_id = google_service_account.agent_admin[0].name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}
