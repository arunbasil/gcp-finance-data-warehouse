# =============================================================================
# Day-to-Day Normal Non-Admin Human User (Zero Standing Admin Rights!)
# Granted ONLY when var.normal_user_email is provided (Option 1: 2-Email Separation).
# Zero Owner, zero Editor, zero IAM Admin, zero Billing Admin, zero Prod Write!
# =============================================================================

locals {
  has_normal_user = var.normal_user_email != ""
  normal_member   = local.has_normal_user ? "user:${var.normal_user_email}" : ""
}

# Minimal Console navigation & read-only observability
resource "google_project_iam_member" "normal_user_browser" {
  count   = local.has_normal_user ? 1 : 0
  project = var.project_id
  role    = "roles/browser"
  member  = local.normal_member
}

resource "google_project_iam_member" "normal_user_bq_job_user" {
  count   = local.has_normal_user ? 1 : 0
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = local.normal_member
}

resource "google_project_iam_member" "normal_user_logging_viewer" {
  count   = local.has_normal_user ? 1 : 0
  project = var.project_id
  role    = "roles/logging.viewer"
  member  = local.normal_member
}

# Read-only inspection of GCS raw lake (cannot upload, overwrite, or delete files)
resource "google_storage_bucket_iam_member" "normal_user_gcs_viewer" {
  count  = local.has_normal_user ? 1 : 0
  bucket = google_storage_bucket.raw_lake.name
  role   = "roles/storage.objectViewer"
  member = local.normal_member
}

# Read-only access to staging & conformed datasets ONLY
# Intentionally EXCLUDED from `raw` dataset (raw source PII isolation!)
resource "google_bigquery_dataset_iam_member" "normal_user_staging_viewer" {
  count      = local.has_normal_user ? 1 : 0
  dataset_id = google_bigquery_dataset.staging.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = local.normal_member
}

resource "google_bigquery_dataset_iam_member" "normal_user_conformed_viewer" {
  count      = local.has_normal_user ? 1 : 0
  dataset_id = google_bigquery_dataset.conformed.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = local.normal_member
}

# Sandbox write access ONLY to auto-expiring dev_dbt dataset for local testing
resource "google_bigquery_dataset_iam_member" "normal_user_dev_sandbox_editor" {
  count      = local.has_normal_user ? 1 : 0
  dataset_id = google_bigquery_dataset.dev_dbt.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = local.normal_member
}

# Optional: Allow Normal User to impersonate ONLY the sandboxed sa-dbt-dev SA
# (Never allowed to impersonate production SAs like sa-data-ingestion or sa-dbt-transformer)
resource "google_service_account_iam_member" "normal_user_impersonate_dbt_dev" {
  count              = (local.has_normal_user && var.allow_normal_user_dev_impersonation) ? 1 : 0
  service_account_id = google_service_account.sa["dbt_dev"].name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = local.normal_member
}
