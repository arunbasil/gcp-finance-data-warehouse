locals {
  bucket_name = var.gcs_bucket_name != "" ? var.gcs_bucket_name : "${var.project_id}-raw-lake"

  common_labels = {
    environment = var.environment
    managed_by  = "terraform"
    project     = "gcp-finance-dw"
  }

  required_apis = toset([
    "bigquery.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "sheets.googleapis.com",
    "drive.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "serviceusage.googleapis.com",
  ])
}

# 1. Enable Required GCP APIs
resource "google_project_service" "apis" {
  for_each           = local.required_apis
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# 2. Google Cloud Storage (GCS) Raw Data Lake Bucket (S3 Equivalent)
#    Placed in us-central1 Standard storage to stay 100% in Always Free (5 GB).
resource "google_storage_bucket" "raw_lake" {
  name                        = local.bucket_name
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  labels                      = local.common_labels

  versioning {
    enabled = true
  }

  # Keep storage well inside the 5 GB Always Free limit
  lifecycle_rule {
    condition {
      age            = 7
      matches_prefix = ["tmp/"]
    }
    action {
      type = "Delete"
    }
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 3
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.apis]
}

# 3. BigQuery Datasets (Snowflake Schema Equivalent) — All in same region (us-central1)
#    Same region guarantees free GCS -> BigQuery batch loads & zero egress.
resource "google_bigquery_dataset" "raw" {
  dataset_id    = "raw"
  friendly_name = "Raw Layer (Bronze)"
  description   = "Untouched source tables loaded from GCS raw data lake (contains source PII; restricted access)."
  location      = var.region
  labels        = merge(local.common_labels, { layer = "bronze" })

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_dataset" "staging" {
  dataset_id    = "staging"
  friendly_name = "Staging Layer (Silver)"
  description   = "Cleaned, standardized, typed, and deduplicated dbt staging views/models."
  location      = var.region
  labels        = merge(local.common_labels, { layer = "silver" })

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_dataset" "snapshots" {
  dataset_id    = "snapshots"
  friendly_name = "SCD Type 2 Snapshots"
  description   = "Historical Slowly Changing Dimension (SCD Type 2) snapshots managed by dbt."
  location      = var.region
  labels        = merge(local.common_labels, { layer = "snapshots" })

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_dataset" "conformed" {
  dataset_id    = "conformed"
  friendly_name = "Conformed Layer (Gold - Star Schema)"
  description   = "Enterprise Kimball Star Schema (Dimensions, Incremental Facts, Finance P&L & BI Serving Marts). PII-safe."
  location      = var.region
  labels        = merge(local.common_labels, { layer = "gold" })

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_dataset" "dev_dbt" {
  dataset_id                  = "dev_dbt"
  friendly_name               = "Developer Sandbox (Auto-Expiring)"
  description                 = "Isolated dbt development sandbox for normal users and PR CI runs. Tables auto-expire after 7 days."
  location                    = var.region
  default_table_expiration_ms = 604800000 # 7 days
  labels                      = merge(local.common_labels, { layer = "sandbox" })

  depends_on = [google_project_service.apis]
}
