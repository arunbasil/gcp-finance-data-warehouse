# =============================================================================
# Enterprise Separation of Duties: 5 Dedicated Production Service Accounts
# + 1 Sandboxed Dev Service Account (Zero Static JSON Keys!)
# =============================================================================

locals {
  service_accounts = {
    terraform_infra = {
      account_id   = "sa-terraform-infra"
      display_name = "Terraform Infrastructure Provisioner"
      description  = "Manages GCP warehouse infrastructure via Terraform CI/CD (no billing or project-delete rights)."
    }
    data_ingestion = {
      account_id   = "sa-data-ingestion"
      display_name = "Data Lake & Raw Ingestion Runner"
      description  = "Writes source files to GCS raw bucket and loads BigQuery raw dataset ONLY."
    }
    dbt_transformer = {
      account_id   = "sa-dbt-transformer"
      display_name = "dbt Core Production Transformer"
      description  = "Reads BigQuery raw (read-only) and builds staging, snapshots, and conformed datasets."
    }
    bi_publisher = {
      account_id   = "sa-bi-publisher"
      display_name = "BI Marts Publisher (Google Sheets / Tableau)"
      description  = "Reads ONLY BigQuery conformed dataset to sync BI serving marts to Google Sheets."
    }
    bi_reader = {
      account_id   = "sa-bi-reader"
      display_name = "BI Read-Only Consumer (Looker Studio / External BI)"
      description  = "Strict read-only consumer on BigQuery conformed dataset ONLY."
    }
    dbt_dev = {
      account_id   = "sa-dbt-dev"
      display_name = "dbt Developer Sandbox Runner"
      description  = "Reads prod datasets and writes ONLY to auto-expiring dev_dbt sandbox (used by PR CI & local dev)."
    }
  }
}

resource "google_service_account" "sa" {
  for_each     = local.service_accounts
  project      = var.project_id
  account_id   = each.value.account_id
  display_name = each.value.display_name
  description  = each.value.description

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# 1. sa-terraform-infra (Scoped Infra Admin — NO Billing, NO Project Owner)
# -----------------------------------------------------------------------------
locals {
  terraform_infra_roles = toset([
    "roles/bigquery.admin",
    "roles/storage.admin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.workloadIdentityPoolAdmin",
    "roles/resourcemanager.projectIamAdmin",
    "roles/serviceusage.serviceUsageAdmin",
  ])
}

resource "google_project_iam_member" "terraform_infra_roles" {
  for_each = local.terraform_infra_roles
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.sa["terraform_infra"].email}"
}

# -----------------------------------------------------------------------------
# 2. sa-data-ingestion (GCS raw bucket + BigQuery raw dataset ONLY)
# -----------------------------------------------------------------------------
resource "google_storage_bucket_iam_member" "ingestion_gcs_object_admin" {
  bucket = google_storage_bucket.raw_lake.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.sa["data_ingestion"].email}"
}

resource "google_bigquery_dataset_iam_member" "ingestion_bq_raw_editor" {
  dataset_id = google_bigquery_dataset.raw.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.sa["data_ingestion"].email}"
}

resource "google_project_iam_member" "ingestion_bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.sa["data_ingestion"].email}"
}

# -----------------------------------------------------------------------------
# 3. sa-dbt-transformer (raw READ-ONLY -> staging, snapshots, conformed WRITE)
# -----------------------------------------------------------------------------
resource "google_bigquery_dataset_iam_member" "dbt_raw_viewer" {
  dataset_id = google_bigquery_dataset.raw.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["dbt_transformer"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_staging_editor" {
  dataset_id = google_bigquery_dataset.staging.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.sa["dbt_transformer"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_snapshots_editor" {
  dataset_id = google_bigquery_dataset.snapshots.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.sa["dbt_transformer"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_conformed_editor" {
  dataset_id = google_bigquery_dataset.conformed.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.sa["dbt_transformer"].email}"
}

resource "google_project_iam_member" "dbt_bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.sa["dbt_transformer"].email}"
}

# -----------------------------------------------------------------------------
# 4. sa-bi-publisher (conformed READ-ONLY -> exports marts to Google Sheets)
# -----------------------------------------------------------------------------
resource "google_bigquery_dataset_iam_member" "bi_publisher_conformed_viewer" {
  dataset_id = google_bigquery_dataset.conformed.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["bi_publisher"].email}"
}

resource "google_project_iam_member" "bi_publisher_bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.sa["bi_publisher"].email}"
}

# -----------------------------------------------------------------------------
# 5. sa-bi-reader (conformed READ-ONLY for Looker Studio / external BI)
# -----------------------------------------------------------------------------
resource "google_bigquery_dataset_iam_member" "bi_reader_conformed_viewer" {
  dataset_id = google_bigquery_dataset.conformed.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["bi_reader"].email}"
}

resource "google_project_iam_member" "bi_reader_bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.sa["bi_reader"].email}"
}

# -----------------------------------------------------------------------------
# 6. sa-dbt-dev (Sandboxed Dev & PR CI: Read raw/staging/conformed, Write dev_dbt ONLY)
# -----------------------------------------------------------------------------
resource "google_bigquery_dataset_iam_member" "dbt_dev_raw_viewer" {
  dataset_id = google_bigquery_dataset.raw.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["dbt_dev"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_dev_staging_viewer" {
  dataset_id = google_bigquery_dataset.staging.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["dbt_dev"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_dev_conformed_viewer" {
  dataset_id = google_bigquery_dataset.conformed.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.sa["dbt_dev"].email}"
}

resource "google_bigquery_dataset_iam_member" "dbt_dev_sandbox_editor" {
  dataset_id = google_bigquery_dataset.dev_dbt.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.sa["dbt_dev"].email}"
}

resource "google_project_iam_member" "dbt_dev_bq_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.sa["dbt_dev"].email}"
}
