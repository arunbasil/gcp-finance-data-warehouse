# GCP Console Walkthrough & Resource Mapping Guide

Every resource in this directory is provisioned automatically by **Terraform**, so you get reproducible enterprise Infrastructure as Code (IaC). Use this guide to inspect everything visually inside the **Google Cloud Console** (`console.cloud.google.com`).

---

## Step 1: One-Time Break-Glass GCP Account & Project Setup (5 Minutes)

Do this **once** using your **Break-Glass Admin Gmail** (the account that owns the \$300 Free Trial):

1. **Activate GCP Free Trial:**
   - Go to [console.cloud.google.com](https://console.cloud.google.com) → sign in with your Break-Glass Gmail → click **Start Free** (\$300 credits / 90 days + Always Free tier; no auto-charge when trial ends).
2. **Create a New Project:**
   - Top-left project dropdown → **New Project** → Name: `gcp-finance-dw-prod` (note the globally unique **Project ID** GCP assigns you — e.g., `gcp-finance-dw-prod-123456`).
3. **Set Up Cost Safety Billing Alerts (CRITICAL!):**
   - Left menu (`☰`) → **Billing** → **Budgets & alerts** → **Create Budget**.
   - Name: `gcp-dw-zero-cost-guardrail` → Budget amount: **\$10 USD**.
   - Threshold rules: **10% (\$1)**, **50% (\$5)**, **100% (\$10)** → email alerts to your Gmail.

---

## Step 2: Where to See Every Terraform Resource in GCP Console

Once `terraform apply` finishes, switch to your **Normal Non-Admin User Gmail** in the GCP Console (`console.cloud.google.com`) and verify each piece:

| Terraform File | Resource Created | Where to Click in GCP Console | What You Should See |
| :--- | :--- | :--- | :--- |
| `main.tf` | `google_storage_bucket.raw_lake` | **Cloud Storage** → **Buckets** | `<project-id>-raw-lake` in **`us-central1`**, Standard class, Public access: *Not public*, Uniform access enabled. |
| `main.tf` | `google_bigquery_dataset.*` | **BigQuery** → **Studio** → Explorer panel | 5 datasets in **`us-central1`**: `raw`, `staging`, `snapshots`, `conformed`, `dev_dbt` (as Normal User, you'll see `staging`, `conformed`, `dev_dbt` — `raw` is intentionally hidden!). |
| `iam_service_accounts.tf` | 6 Dedicated Service Accounts | **IAM & Admin** → **Service Accounts** | `sa-terraform-infra`, `sa-data-ingestion`, `sa-dbt-transformer`, `sa-bi-publisher`, `sa-bi-reader`, `sa-dbt-dev` — all with **0 Keys**! |
| `iam_humans.tf` | Normal Non-Admin User | **IAM & Admin** → **IAM** | Your Normal User has ONLY `Browser`, `BigQuery Job User`, `Logs Viewer` at project level (no Owner/Editor!), plus read-only dataset/bucket bindings. |
| `iam_wif.tf` | GitHub OIDC Pool & Provider | **IAM & Admin** → **Workload Identity Federation** | Pool `github-actions-pool` → Provider `github-oidc-provider` locked strictly to your GitHub repo. |

---

## Step 3: Enterprise Negative Security Tests (Proof of Least Privilege!)

After switching your terminal to your **Normal Non-Admin User**, we verify the guardrails actually block unauthorized actions:

1. **Normal User cannot read `raw` PII:**
   ```bash
   bq query --use_legacy_sql=false "SELECT COUNT(*) FROM raw.raw_users"
   # Expected: Access Denied (BigQuery: User does not have permission on dataset raw)
   ```
2. **Normal User cannot delete GCS files or drop `conformed` tables:**
   ```bash
   bq rm -f -t conformed.dim_customers
   # Expected: Access Denied (Normal User is strictly Data Viewer on conformed)
   ```
3. **`sa-bi-reader` cannot access `raw` or `staging`:**
   ```bash
   gcloud auth print-access-token --impersonate-service-account=sa-bi-reader@<PROJECT_ID>.iam.gserviceaccount.com
   # Scoped strictly to conformed read-only!
   ```
