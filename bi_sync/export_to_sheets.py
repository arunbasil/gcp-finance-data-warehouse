"""Automated BI Serving Publisher: BigQuery `conformed` Marts -> Google Sheets (for Tableau Public).

Runs strictly under `sa-bi-publisher` (which has read-only access ONLY to the PII-safe
`conformed` dataset — zero access to `raw` or `staging`).
"""

from __future__ import annotations

import argparse
import logging
import os
from datetime import UTC, date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any

import google.auth
import gspread
import pandas as pd
from dotenv import load_dotenv
from google.cloud import bigquery

logging.basicConfig(level=logging.INFO, format="%(asctime)s | %(levelname)s | %(message)s")
logger = logging.getLogger("bi_sync")

MART_EXPORTS: list[tuple[str, str, str]] = [
    (
        "Exec_PnL_Monthly",
        "mart_exec_pnl_monthly",
        "SELECT * FROM `{project}.conformed.mart_exec_pnl_monthly` ORDER BY pnl_month DESC, net_revenue_usd DESC",
    ),
    (
        "Customer_Cohorts",
        "mart_customer_cohorts",
        "SELECT * FROM `{project}.conformed.mart_customer_cohorts` ORDER BY cohort_month DESC, months_since_acquisition ASC",
    ),
    (
        "Customer_Segments",
        "mart_customer_segments",
        "SELECT * FROM `{project}.conformed.mart_customer_segments` ORDER BY total_net_revenue_usd DESC LIMIT 5000",
    ),
    (
        "Product_Margins_Returns",
        "mart_product_margins_returns",
        "SELECT * FROM `{project}.conformed.mart_product_margins_returns` ORDER BY net_revenue_usd DESC LIMIT 5000",
    ),
]


def _to_sheet_scalar(val: Any) -> str | int | float | bool:
    """Convert any pandas / BigQuery / db-dtypes scalar into a JSON-serializable Sheets cell."""
    if val is None or pd.isna(val):
        return ""
    if isinstance(val, (datetime, pd.Timestamp)):
        return val.strftime("%Y-%m-%d")
    if isinstance(val, date):
        return val.isoformat()
    if isinstance(val, Decimal):
        return float(val)
    if hasattr(val, "item"):
        # numpy scalar (np.int64, np.float64, np.bool_)
        val = val.item()
    if isinstance(val, (bool, int, float, str)):
        return val
    return str(val)


def _serialize_df_for_sheets(df: pd.DataFrame) -> list[list]:
    """Convert a DataFrame (including dbdate, date & Decimals) into JSON-safe Sheets values."""
    header = [str(col) for col in df.columns]
    rows = [[_to_sheet_scalar(val) for val in row] for row in df.itertuples(index=False, name=None)]
    return [header, *rows]


def upsert_worksheet(spreadsheet: gspread.Spreadsheet, title: str, values: list[list]) -> None:
    """Create or overwrite a worksheet tab atomically."""
    rows = max(len(values), 1)
    cols = max(len(values[0]) if values else 1, 1)
    try:
        ws = spreadsheet.worksheet(title)
        ws.clear()
        ws.resize(rows=rows, cols=cols)
    except gspread.WorksheetNotFound:
        ws = spreadsheet.add_worksheet(title=title, rows=rows, cols=cols)
    ws.update(range_name="A1", values=values, value_input_option="USER_ENTERED")


def export_marts_to_sheets(project_id: str, region: str, sheet_id: str) -> None:
    scopes = [
        "https://www.googleapis.com/auth/bigquery",
        "https://www.googleapis.com/auth/spreadsheets",
        "https://www.googleapis.com/auth/drive",
    ]
    creds, _ = google.auth.default(scopes=scopes)
    bq_client = bigquery.Client(project=project_id, credentials=creds, location=region)
    gc = gspread.authorize(creds)
    spreadsheet = gc.open_by_key(sheet_id)

    synced_at = datetime.now(UTC).strftime("%Y-%m-%d %H:%M:%S UTC")
    meta_rows = [["worksheet_tab", "source_table", "row_count", "last_synced_utc"]]

    for tab_name, mart_name, query_tpl in MART_EXPORTS:
        sql = query_tpl.format(project=project_id)
        logger.info("Querying conformed.%s...", mart_name)
        job_config = bigquery.QueryJobConfig(maximum_bytes_billed=500_000_000)
        df = bq_client.query(sql, location=region, job_config=job_config).to_dataframe()
        values = _serialize_df_for_sheets(df)
        upsert_worksheet(spreadsheet, tab_name, values)
        meta_rows.append([tab_name, f"conformed.{mart_name}", len(df), synced_at])
        logger.info("Synced %-24s | rows=%d", tab_name, len(df))

    upsert_worksheet(spreadsheet, "Sync_Metadata", meta_rows)
    logger.info("All 4 BI serving marts synced cleanly to Google Sheet %s!", sheet_id)


def parse_args() -> argparse.Namespace:
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    parser = argparse.ArgumentParser(description="Export BigQuery conformed marts to Google Sheets.")
    parser.add_argument("--project-id", default=os.getenv("GCP_PROJECT_ID", "gcp-finance-dw-prod"))
    parser.add_argument("--region", default=os.getenv("GCP_REGION", "us-central1"))
    parser.add_argument("--sheet-id", default=os.getenv("TABLEAU_GOOGLE_SHEET_ID"), required=not os.getenv("TABLEAU_GOOGLE_SHEET_ID"))
    return parser.parse_args()


if __name__ == "__main__":
    args = parse_args()
    export_marts_to_sheets(project_id=args.project_id, region=args.region, sheet_id=args.sheet_id)
