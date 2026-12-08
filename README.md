# Enterprise Cloud Data Warehouse & Financial Analytics Pipeline on GCP

[![Daily Enterprise ELT & BI Pipeline](https://github.com/arunbasil/gcp-finance-data-warehouse/actions/workflows/daily_pipeline.yml/badge.svg)](https://github.com/arunbasil/gcp-finance-data-warehouse/actions/workflows/daily_pipeline.yml)
[![PR Continuous Integration](https://github.com/arunbasil/gcp-finance-data-warehouse/actions/workflows/ci_pr.yml/badge.svg)](https://github.com/arunbasil/gcp-finance-data-warehouse/actions/workflows/ci_pr.yml)
![Cloud](https://img.shields.io/badge/Google%20Cloud-BigQuery%20%2B%20GCS-4285F4?logo=googlecloud&logoColor=white)
![dbt](https://img.shields.io/badge/dbt%20Core-Star%20Schema%20%2B%20SCD2-FF694B?logo=dbt&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-IaC%20%2B%20Keyless%20WIF-7B42BC?logo=terraform&logoColor=white)
![Cost](https://img.shields.io/badge/Monthly%20Cost-%240.00%20Always%20Free-2EA44F)

An end-to-end, **enterprise-grade Cloud Data Warehouse on Google Cloud Platform (GCP)** implementing the Modern Data Stack (**GCS → BigQuery → dbt Core → GitHub Actions → Tableau Public & Looker Studio**) with **Zero-Standing-Admin IAM**, **keyless Workload Identity Federation (WIF)**, **Kimball Star Schema + Customer 360 + SCD Type 2**, and **2-Gate automated daily data quality testing** — engineered to operate at **\$0.00/month** inside GCP Always Free quotas.

### Live Project Artifacts
- **Interactive dbt Docs & Lineage DAG:** [https://arunbasil.github.io/gcp-finance-data-warehouse/](https://arunbasil.github.io/gcp-finance-data-warehouse/) *(auto-deployed daily via GitHub Pages)*
- **Daily Automated Pipeline Runs:** [GitHub Actions History](https://github.com/arunbasil/gcp-finance-data-warehouse/actions/workflows/daily_pipeline.yml)
- **Executive Tableau Public Dashboard:** *(Publish via [dashboards/TABLEAU_BUILD_GUIDE.md](dashboards/TABLEAU_BUILD_GUIDE.md) and paste your live Tableau Public URL here!)*

---

## Architecture Overview

```mermaid
flowchart LR
    subgraph Sources["External Data Sources"]
        S1["thelook_ecommerce\n(Orders, Items, Users, Products, DCs)"]
        S2["Enterprise Finance Feeds\n(Monthly Budgets & FX Rates)"]
    end

    subgraph GCS["Google Cloud Storage (us-central1)"]
        B1["gs://gcp-finance-dw-prod-raw-lake\n/raw/ecommerce/dt=YYYY-MM-DD/*.parquet\n/raw/finance/dt=YYYY-MM-DD/*.csv"]
    end

    subgraph BQ["Google BigQuery (us-central1)"]
        R["raw (Bronze)\n7 Untouched Source Tables"]
        STG["staging (Silver)\n7 Cleaned Views + PII Hashing"]
        SNP["snapshots\nSCD Type 2 Product History"]
        CONF["conformed (Gold - Star Schema)\n5 Dims + 3 Incremental Facts + 4 BI Marts"]
        R --> STG --> SNP --> CONF
        STG --> CONF
    end

    subgraph Actions["GitHub Actions (Keyless WIF Auth)"]
        J1["1. sa-data-ingestion\nGate 1 Quality + GCS + BQ raw"]
        J2["2. sa-dbt-transformer\ndbt snapshot + build + 89 tests"]
        J3["3. sa-bi-publisher\nSync Marts -> Google Sheets"]
        J4["4. GitHub Pages\nDeploy Interactive dbt Docs"]
        J1 --> J2 --> J3
        J2 --> J4
    end

    subgraph BI["BI & Analytics ($0 Forever)"]
        TP["Tableau Public\n3-View Executive Suite\n(Daily Auto-Refresh)"]
        LS["Looker Studio\nLive Direct SQL to BigQuery"]
    end

    Sources --> J1 --> B1 --> R
    CONF --> J3 --> TP
    CONF --> LS
```

---

## Enterprise Security: Zero-Standing-Admin IAM & Keyless Auth

Rather than using Project Owner credentials or downloadable `.json` Service Account keys, all infrastructure and permissions are codified in `infra/terraform/` using **strict Separation of Duties** and **resource-scoped IAM** (bucket-level and dataset-level):

| Identity | Type | Exact Scoped Access | Blast-Radius Protection |
| :--- | :--- | :--- | :--- |
| **Break-Glass Admin** | Human | `roles/owner` (one-time bootstrap only) | Never used for daily queries, dbt, or CI/CD |
| **Normal Day-to-Day User** | Human | `roles/browser`, `bigquery.jobUser`, read-only on `staging`/`conformed` & GCS, write on `dev_dbt` sandbox | Zero Admin/Editor/Billing rights; **blocked from `raw` PII** and prod writes |
| **`sa-terraform-infra`** | Service Account | Scoped IaC admin roles (no Billing/Owner) | Authenticated via GitHub WIF (0 JSON keys) |
| **`sa-data-ingestion`** | Service Account | `storage.objectAdmin` on raw bucket + `bigquery.dataEditor` on **`raw` ONLY** | Zero access to `staging`, `snapshots`, or `conformed` |
| **`sa-dbt-transformer`** | Service Account | `bigquery.dataViewer` on **`raw` (read-only)** + `dataEditor` on `staging`/`snapshots`/`conformed` | Cannot corrupt or delete raw Bronze tables |
| **`sa-bi-publisher`** | Service Account | `bigquery.dataViewer` on **`conformed` ONLY** + target Google Sheet Editor | Zero access to `raw` PII, `staging`, or GCS |
| **`sa-bi-reader`** | Service Account | `bigquery.dataViewer` on **`conformed` ONLY** | Strictly read-only BI consumer |
| **`sa-dbt-dev`** | Service Account | Read prod layers + `dataEditor` on auto-expiring **`dev_dbt` ONLY** | Used for PR CI dry-runs & safe local dev |

---

## Kimball Star Schema & Customer 360 Data Model

- **Dimensions (`conformed`):**
  - `dim_customers` (**Customer 360**): Surrogate key, masked full name, **SHA-256 hashed email (`email_hash`)**, `email_domain`, `age_bracket`, full geography hierarchy (`macro_region` → `country` → `state` → `city` + lat/long), acquisition attribution (`traffic_source`, `acquisition_channel_group`, `days_to_first_order`), recency/lifecycle (`New`, `Active Repeat`, `At Risk`, `Churned`), lifetime financial value (`LTV`, `AOV`, `gross_profit_usd`), return-risk flags, `rfm_score`, and `customer_value_tier` (`Platinum / VIP`, `Gold`, `Silver`, `Bronze`).
  - `dim_products` (backed by **SCD Type 2** `snapshots.snp_products` tracking unit cost & retail price history), `dim_date`, `dim_distribution_centers`, `dim_channels`.
- **Incremental Partitioned/Clustered Facts (`conformed`):**
  - `fct_order_items` (`merge` incremental, partitioned by `order_date`, clustered by `department, category, customer_key`)
  - `fct_orders` (order sequence numbering & new vs. repeat buyer attribution)
  - `fct_finance_pnl_daily` (Gross Revenue, Refunds, Net Revenue, COGS, Gross Margin, Budget Target & Variance)
- **BI Serving Marts (`conformed`):** `mart_exec_pnl_monthly`, `mart_customer_cohorts`, `mart_customer_segments`, `mart_product_margins_returns`.

---

## 2-Gate Automated Daily Data Quality Framework

Every scheduled daily run enforces two independent quality gates:
1. **Gate 1 — Pre-Load Python Circuit Breaker (`ingestion/extract_and_load.py`):** Validates every source DataFrame *before* touching GCS or BigQuery (row-count minimums, exact schema contracts, primary key uniqueness & 0 nulls, non-negative prices/costs, positive FX rates).
2. **Gate 2 — Warehouse dbt Tests (`dbt build`):**
   - **89 automated tests** across `staging` and `conformed`: `unique`, `not_null`, `accepted_values`, Star Schema `relationships` (referential integrity), and **`dbt-expectations`** statistical/domain range checks.
   - **Financial Reconciliation Test (`assert_pnl_reconciles_to_order_items.sql`):** Proves daily P&L Net Revenue, COGS, and Gross Margin match line-level `fct_order_items` to within **\$0.01**.
   - **PII Leak Guard (`assert_no_raw_email_in_conformed.sql`):** Guarantees zero unhashed `@` email addresses ever appear in `conformed.dim_customers`.

---

## Cost Engineering (\$0.00 / Month Always Free)

| Service | GCP Always Free Quota | Project Usage | Monthly Cost |
| :--- | :--- | :--- | :---: |
| BigQuery Storage (`us-central1`) | 10 GiB active / month | ~0.12 GiB | **\$0.00** |
| BigQuery Queries | 1 TB processed / month | ~2–5 GB / month (`1 GB` per-query guardrail enforced) | **\$0.00** |
| Cloud Storage (`us-central1` Standard) | 5 GB-months | ~0.02 GB (with 7d `tmp/` + version lifecycle cleanup) | **\$0.00** |
| IAM, WIF, GitHub Actions, GitHub Pages, Tableau Public | Free forever | Full daily pipeline + live docs + dashboards | **\$0.00** |

---

## Repository Layout

- [`infra/terraform/`](infra/terraform/) — Modular Terraform IaC + [`CONSOLE_WALKTHROUGH.md`](infra/terraform/CONSOLE_WALKTHROUGH.md)
- [`ingestion/`](ingestion/) — Source extraction, deterministic finance budgets/FX generator, Gate 1 circuit breaker, GCS & BigQuery loader
- [`dbt_warehouse/`](dbt_warehouse/) — Complete dbt Core project (`staging`, `intermediate`, `snapshots`, `conformed`, tests, macros)
- [`bi_sync/`](bi_sync/) — Keyless `sa-bi-publisher` BigQuery → Google Sheets sync for Tableau Public auto-refresh
- [`dashboards/TABLEAU_BUILD_GUIDE.md`](dashboards/TABLEAU_BUILD_GUIDE.md) — Step-by-step recipe for the 3-View Executive Suite + Looker Studio bonus
- [`.github/workflows/`](.github/workflows/) — PR CI validation (`ci_pr.yml`) & keyless per-step WIF daily ELT + GitHub Pages deployment (`daily_pipeline.yml`)
