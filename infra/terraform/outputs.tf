output "project_id" {
  description = "GCP Project ID"
  value       = var.project_id
}

output "region" {
  description = "GCP Region (Always Free eligible)"
  value       = var.region
}

output "gcs_raw_bucket_name" {
  description = "GCS Raw Data Lake bucket name"
  value       = google_storage_bucket.raw_lake.name
}

output "bigquery_datasets" {
  description = "Created BigQuery datasets"
  value = {
    raw       = google_bigquery_dataset.raw.dataset_id
    staging   = google_bigquery_dataset.staging.dataset_id
    snapshots = google_bigquery_dataset.snapshots.dataset_id
    conformed = google_bigquery_dataset.conformed.dataset_id
    dev_dbt   = google_bigquery_dataset.dev_dbt.dataset_id
  }
}

output "service_accounts" {
  description = "Dedicated least-privilege Service Account emails"
  value       = { for k, sa in google_service_account.sa : k => sa.email }
}

output "wif_provider_name" {
  description = "Full Workload Identity Provider resource name for GitHub Actions secrets/vars"
  value       = google_iam_workload_identity_pool_provider.github_provider.name
}
