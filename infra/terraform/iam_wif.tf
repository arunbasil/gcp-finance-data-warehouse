# =============================================================================
# Keyless GitHub Actions Authentication via Workload Identity Federation (WIF)
# Eliminates static JSON Service Account keys completely!
# =============================================================================

resource "google_iam_workload_identity_pool" "github_pool" {
  project                   = var.project_id
  workload_identity_pool_id = "github-actions-pool"
  display_name              = "GitHub Actions OIDC Pool"
  description               = "Keyless OIDC identity pool for GitHub Actions CI/CD pipelines."

  depends_on = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github_provider" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github_pool.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc-provider"
  display_name                       = "GitHub Actions OIDC Provider"
  description                        = "Accepts short-lived OIDC tokens strictly from the authorized GitHub repository."

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.actor"      = "assertion.actor"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }

  # Security Guardrail: Reject tokens from any other GitHub repo!
  attribute_condition = "assertion.repository == '${var.github_repository}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

locals {
  wif_repo_member = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github_pool.name}/attribute.repository/${var.github_repository}"

  # Production Service Accounts allowed to be assumed by GitHub Actions workflows
  wif_prod_sas = toset([
    "terraform_infra",
    "data_ingestion",
    "dbt_transformer",
    "bi_publisher",
    "dbt_dev",
  ])
}

resource "google_service_account_iam_member" "github_wif_bindings" {
  for_each           = local.wif_prod_sas
  service_account_id = google_service_account.sa[each.value].name
  role               = "roles/iam.workloadIdentityUser"
  member             = local.wif_repo_member
}
