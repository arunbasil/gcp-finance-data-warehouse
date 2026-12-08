"""Enterprise ELT Ingestion Pipeline: External Sources -> GCS Raw Lake -> BigQuery raw.

Architecture:
  1. Extract multi-year e-commerce data from `bigquery-public-data.thelook_ecommerce`
     plus Finance Budget Targets & FX Rates.
  2. Run Gate 1 Pre-Load Data Quality Circuit Breaker BEFORE touching GCS or BigQuery.
  3. Land partitioned Parquet (e-commerce) and CSV (finance) files into GCS `raw/`
     (us-central1 Standard storage — Always Free).
  4. Batch-load files from GCS -> BigQuery `raw` dataset (us-central1 — same-region FREE).

Authentication:
  - In GitHub Actions: uses Workload Identity Federation (WIF) automatically as `sa-data-ingestion`.
  - Locally: supports keyless short-lived impersonation (`--impersonate-sa`).
  - Zero static JSON keys anywhere!
"""

from __future__ import annotations

import argparse
import io
import logging
import os
import sys
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path

import google.auth
import pandas as pd
from dotenv import load_dotenv
from google.auth import impersonated_credentials
from google.cloud import bigquery, storage

from ingestion.finance_generator import generate_finance_budgets, generate_fx_rates

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(message)s",
)
logger = logging.getLogger("ingestion")


class DataQualityError(RuntimeError):
    """Raised when Gate 1 pre-load validation fails to protect the warehouse."""


@dataclass(frozen=True)
class QualityContract:
    table_name: str
    required_columns: tuple[str, ...]
    pk_column: str
    min_rows: int = 1
    non_negative_columns: tuple[str, ...] = ()
    strictly_positive_columns: tuple[str, ...] = ()


QUALITY_CONTRACTS: dict[str, QualityContract] = {
    "raw_orders": QualityContract(
        table_name="raw_orders",
        required_columns=("order_id", "user_id", "status", "created_at", "num_of_item"),
        pk_column="order_id",
        min_rows=100,
        non_negative_columns=("num_of_item",),
    ),
    "raw_order_items": QualityContract(
        table_name="raw_order_items",
        required_columns=("id", "order_id", "user_id", "product_id", "status", "sale_price", "created_at"),
        pk_column="id",
        min_rows=100,
        non_negative_columns=("sale_price",),
    ),
    "raw_users": QualityContract(
        table_name="raw_users",
        required_columns=("id", "email", "country", "traffic_source", "created_at"),
        pk_column="id",
        min_rows=100,
    ),
    "raw_products": QualityContract(
        table_name="raw_products",
        required_columns=("id", "cost", "category", "brand", "retail_price", "department", "distribution_center_id"),
        pk_column="id",
        min_rows=100,
        non_negative_columns=("cost", "retail_price"),
    ),
    "raw_distribution_centers": QualityContract(
        table_name="raw_distribution_centers",
        required_columns=("id", "name", "latitude", "longitude"),
        pk_column="id",
        min_rows=5,
    ),
    "raw_finance_budgets": QualityContract(
        table_name="raw_finance_budgets",
        required_columns=(
            "budget_id",
            "budget_month",
            "department",
            "category",
            "budget_net_revenue_usd",
            "budget_cogs_usd",
        ),
        pk_column="budget_id",
        min_rows=50,
        strictly_positive_columns=("budget_net_revenue_usd", "budget_cogs_usd"),
    ),
    "raw_fx_rates": QualityContract(
        table_name="raw_fx_rates",
        required_columns=("fx_key", "fx_month", "currency_code", "usd_rate"),
        pk_column="fx_key",
        min_rows=20,
        strictly_positive_columns=("usd_rate",),
    ),
}


def validate_dataframe(df: pd.DataFrame, contract: QualityContract) -> None:
    """Gate 1 Circuit Breaker: validates extracted DataFrame before GCS/BQ load."""
    if len(df) < contract.min_rows:
        raise DataQualityError(
            f"[{contract.table_name}] Row count {len(df)} is below minimum {contract.min_rows}."
        )

    missing_cols = set(contract.required_columns) - set(df.columns)
    if missing_cols:
        raise DataQualityError(
            f"[{contract.table_name}] Missing required columns: {sorted(missing_cols)}"
        )

    pk_nulls = int(df[contract.pk_column].isna().sum())
    if pk_nulls > 0:
        raise DataQualityError(
            f"[{contract.table_name}] Primary key '{contract.pk_column}' has {pk_nulls} nulls."
        )

    pk_dupes = int(df[contract.pk_column].duplicated().sum())
    if pk_dupes > 0:
        raise DataQualityError(
            f"[{contract.table_name}] Primary key '{contract.pk_column}' has {pk_dupes} duplicates."
        )

    for col in contract.non_negative_columns:
        neg_count = int((df[col].dropna() < 0).sum())
        if neg_count > 0:
            raise DataQualityError(
                f"[{contract.table_name}] Column '{col}' has {neg_count} negative values."
            )

    for col in contract.strictly_positive_columns:
        bad_count = int((df[col].dropna() <= 0).sum())
        if bad_count > 0:
            raise DataQualityError(
                f"[{contract.table_name}] Column '{col}' has {bad_count} non-positive values."
            )

    logger.info(
        "GATE 1 PASSED | %-26s | rows=%7d | pk=%s (unique, 0 nulls)",
        contract.table_name,
        len(df),
        contract.pk_column,
    )


def get_gcp_credentials(impersonate_sa: str | None = None):
    """Acquire keyless GCP credentials (WIF / ADC), optionally impersonating a target SA."""
    scopes = [
        "https://www.googleapis.com/auth/cloud-platform",
        "https://www.googleapis.com/auth/bigquery",
    ]
    source_creds, _ = google.auth.default(scopes=scopes)
    if impersonate_sa:
        logger.info("Using short-lived keyless impersonation as: %s", impersonate_sa)
        return impersonated_credentials.Credentials(
            source_credentials=source_creds,
            target_principal=impersonate_sa,
            target_scopes=scopes,
            lifetime=3600,
        )
    return source_creds


def extract_thelook_tables(
    bq_public_client: bigquery.Client,
    start_date: str,
) -> dict[str, pd.DataFrame]:
    """Extract a rich multi-year slice of thelook_ecommerce from BigQuery public data (US)."""
    queries = {
        "raw_orders": f"""
            SELECT
                order_id,
                user_id,
                status,
                gender,
                created_at,
                returned_at,
                shipped_at,
                delivered_at,
                num_of_item
            FROM `bigquery-public-data.thelook_ecommerce.orders`
            WHERE DATE(created_at) >= '{start_date}'
               OR order_id IN (
                   SELECT DISTINCT order_id
                   FROM `bigquery-public-data.thelook_ecommerce.order_items`
                   WHERE DATE(created_at) >= '{start_date}'
               )
        """,
        "raw_order_items": f"""
            SELECT
                id,
                order_id,
                user_id,
                product_id,
                inventory_item_id,
                status,
                created_at,
                shipped_at,
                delivered_at,
                returned_at,
                sale_price
            FROM `bigquery-public-data.thelook_ecommerce.order_items`
            WHERE DATE(created_at) >= '{start_date}'
        """,
        "raw_users": f"""
            SELECT
                u.id,
                u.first_name,
                u.last_name,
                u.email,
                u.age,
                u.gender,
                u.state,
                u.street_address,
                u.postal_code,
                u.city,
                u.country,
                u.latitude,
                u.longitude,
                u.traffic_source,
                u.created_at
            FROM `bigquery-public-data.thelook_ecommerce.users` u
            WHERE DATE(u.created_at) >= '{start_date}'
               OR u.id IN (
                   SELECT DISTINCT user_id
                   FROM `bigquery-public-data.thelook_ecommerce.order_items`
                   WHERE DATE(created_at) >= '{start_date}'
               )
               OR u.id IN (
                   SELECT DISTINCT user_id
                   FROM `bigquery-public-data.thelook_ecommerce.orders`
                   WHERE DATE(created_at) >= '{start_date}'
               )
        """,
        "raw_products": """
            SELECT
                id,
                cost,
                category,
                name,
                brand,
                retail_price,
                department,
                sku,
                distribution_center_id
            FROM `bigquery-public-data.thelook_ecommerce.products`
        """,
        "raw_distribution_centers": """
            SELECT
                id,
                name,
                latitude,
                longitude
            FROM `bigquery-public-data.thelook_ecommerce.distribution_centers`
        """,
    }

    extracted: dict[str, pd.DataFrame] = {}
    for table_name, sql in queries.items():
        logger.info("Extracting %s from bigquery-public-data.thelook_ecommerce...", table_name)
        job_config = bigquery.QueryJobConfig(maximum_bytes_billed=1_000_000_000)
        df = bq_public_client.query(sql, location="US", job_config=job_config).to_dataframe()
        extracted[table_name] = df

    return extracted


def compute_observed_monthly_rev(
    order_items_df: pd.DataFrame,
    products_df: pd.DataFrame,
) -> pd.DataFrame:
    """Compute observed monthly net revenue per department/category to calibrate budgets realistically."""
    valid_items = order_items_df[~order_items_df["status"].isin(["Cancelled", "Returned"])].copy()
    merged = valid_items.merge(
        products_df[["id", "department", "category"]],
        left_on="product_id",
        right_on="id",
        how="left",
    )
    merged["budget_month"] = (
        pd.to_datetime(merged["created_at"], utc=True)
        .dt.tz_localize(None)
        .dt.to_period("M")
        .dt.to_timestamp()
        .dt.strftime("%Y-%m-%d")
    )
    grouped = (
        merged.groupby(["budget_month", "department", "category"], as_index=False)["sale_price"]
        .sum()
        .rename(columns={"sale_price": "net_revenue_usd"})
    )
    return grouped


def upload_to_gcs_and_load_bq(
    storage_client: storage.Client,
    bq_warehouse_client: bigquery.Client,
    bucket_name: str,
    project_id: str,
    region: str,
    table_name: str,
    df: pd.DataFrame,
    run_date: str,
    file_format: str,
    domain: str,
) -> None:
    """Land validated DataFrame to GCS raw lake and load into BigQuery `raw` dataset."""
    ingested_at = datetime.now(UTC)
    blob_path = f"raw/{domain}/{table_name}/dt={run_date}/data.{file_format}"
    gcs_uri = f"gs://{bucket_name}/{blob_path}"

    df_out = df.copy()
    df_out["_ingested_at"] = ingested_at
    df_out["_source_file"] = gcs_uri

    bucket = storage_client.bucket(bucket_name)
    blob = bucket.blob(blob_path)

    buf = io.BytesIO()
    if file_format == "parquet":
        df_out.to_parquet(buf, index=False, engine="pyarrow")
        content_type = "application/octet-stream"
        bq_format = bigquery.SourceFormat.PARQUET
    elif file_format == "csv":
        df_out.to_csv(buf, index=False)
        content_type = "text/csv"
        bq_format = bigquery.SourceFormat.CSV
    else:
        raise ValueError(f"Unsupported format: {file_format}")

    buf.seek(0)
    blob.upload_from_file(buf, content_type=content_type)
    logger.info("Uploaded GCS object: %s (%d bytes)", gcs_uri, buf.getbuffer().nbytes)

    target_table_id = f"{project_id}.raw.{table_name}"
    load_config = bigquery.LoadJobConfig(
        source_format=bq_format,
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
        autodetect=True,
    )
    if file_format == "csv":
        load_config.skip_leading_rows = 1

    load_job = bq_warehouse_client.load_table_from_uri(
        gcs_uri,
        target_table_id,
        location=region,
        job_config=load_config,
    )
    load_job.result()

    dest_table = bq_warehouse_client.get_table(target_table_id)
    logger.info(
        "Loaded BigQuery %s | rows=%d | size=%.2f MB",
        target_table_id,
        dest_table.num_rows,
        dest_table.num_bytes / (1024 * 1024),
    )


def run_pipeline(
    project_id: str,
    bucket_name: str,
    region: str,
    start_date: str,
    impersonate_sa: str | None = None,
) -> None:
    run_date = datetime.now(UTC).strftime("%Y-%m-%d")
    creds = get_gcp_credentials(impersonate_sa=impersonate_sa)

    bq_public_client = bigquery.Client(project=project_id, credentials=creds, location="US")
    bq_warehouse_client = bigquery.Client(project=project_id, credentials=creds, location=region)
    storage_client = storage.Client(project=project_id, credentials=creds)

    # 1. Extract E-Commerce tables
    ecom_tables = extract_thelook_tables(bq_public_client, start_date=start_date)

    # 2. Generate Finance Feeds (calibrated to observed volume)
    observed_rev = compute_observed_monthly_rev(
        ecom_tables["raw_order_items"],
        ecom_tables["raw_products"],
    )
    start_year = int(start_date[:4])
    end_year = max(
        int(pd.to_datetime(ecom_tables["raw_orders"]["created_at"]).dt.year.max()),
        datetime.now(UTC).year,
    )
    finance_tables = {
        "raw_finance_budgets": generate_finance_budgets(
            start_year=start_year,
            end_year=end_year,
            observed_monthly_rev=observed_rev,
        ),
        "raw_fx_rates": generate_fx_rates(start_year=start_year, end_year=end_year),
    }

    # 3. Gate 1 Circuit Breaker: validate ALL tables BEFORE uploading/loading ANY table
    logger.info("Running Gate 1 Pre-Load Data Quality Circuit Breaker...")
    for table_name, df in {**ecom_tables, **finance_tables}.items():
        validate_dataframe(df, QUALITY_CONTRACTS[table_name])

    # 4. Land to GCS raw lake (Parquet for e-commerce, CSV for finance) & load into BigQuery `raw`
    for table_name, df in ecom_tables.items():
        upload_to_gcs_and_load_bq(
            storage_client=storage_client,
            bq_warehouse_client=bq_warehouse_client,
            bucket_name=bucket_name,
            project_id=project_id,
            region=region,
            table_name=table_name,
            df=df,
            run_date=run_date,
            file_format="parquet",
            domain="ecommerce",
        )

    for table_name, df in finance_tables.items():
        upload_to_gcs_and_load_bq(
            storage_client=storage_client,
            bq_warehouse_client=bq_warehouse_client,
            bucket_name=bucket_name,
            project_id=project_id,
            region=region,
            table_name=table_name,
            df=df,
            run_date=run_date,
            file_format="csv",
            domain="finance",
        )

    logger.info("Ingestion complete! All 7 tables landed in GCS (%s) and BigQuery `raw`.", bucket_name)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    parser = argparse.ArgumentParser(description="Run GCS -> BigQuery raw ingestion pipeline.")
    parser.add_argument("--project-id", default=os.getenv("GCP_PROJECT_ID"), required=not os.getenv("GCP_PROJECT_ID"))
    parser.add_argument("--bucket-name", default=os.getenv("GCS_RAW_BUCKET"))
    parser.add_argument("--region", default=os.getenv("GCP_REGION", "us-central1"))
    parser.add_argument("--start-date", default="2023-01-01", help="Minimum order created_at date (YYYY-MM-DD)")
    parser.add_argument("--impersonate-sa", default=None, help="Optional SA email for keyless local impersonation")
    args = parser.parse_args(argv)
    if not args.bucket_name:
        args.bucket_name = f"{args.project_id}-raw-lake"
    return args


if __name__ == "__main__":
    cli_args = parse_args()
    try:
        run_pipeline(
            project_id=cli_args.project_id,
            bucket_name=cli_args.bucket_name,
            region=cli_args.region,
            start_date=cli_args.start_date,
            impersonate_sa=cli_args.impersonate_sa,
        )
    except DataQualityError as exc:
        logger.error("PIPELINE HALTED BY GATE 1 CIRCUIT BREAKER: %s", exc)
        sys.exit(2)
