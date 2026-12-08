variable "project_id" {
  description = "GCP Project ID (e.g., gcp-finance-dw-prod)"
  type        = string
}

variable "region" {
  description = "GCP region. Must be us-central1, us-east1, or us-west1 for GCS Always Free eligibility."
  type        = string
  default     = "us-central1"

  validation {
    condition     = contains(["us-central1", "us-east1", "us-west1"], var.region)
    error_message = "Region must be us-central1, us-east1, or us-west1 to stay within GCS Always Free tier."
  }
}

variable "environment" {
  description = "Environment label for resource governance"
  type        = string
  default     = "prod"
}

variable "gcs_bucket_name" {
  description = "Optional custom GCS bucket name. Defaults to <project_id>-raw-lake."
  type        = string
  default     = ""
}

variable "github_repository" {
  description = "GitHub repository in 'owner/repo' format for keyless Workload Identity Federation"
  type        = string
}

variable "normal_user_email" {
  description = "Day-to-day Normal Non-Admin human user Google email (Option 1: 2-email separation). Leave empty if using Option 2 single-email impersonation."
  type        = string
  default     = ""
}

variable "allow_normal_user_dev_impersonation" {
  description = "Allow normal_user_email to short-lived impersonate sa-dbt-dev (sandboxed ONLY to dev_dbt dataset)"
  type        = bool
  default     = true
}

variable "terraform_impersonate_sa" {
  description = "Optional Service Account email for Terraform to impersonate (e.g., sa-terraform-infra@<project>.iam.gserviceaccount.com) so humans never run Terraform as Owner."
  type        = string
  default     = ""
}
