"""Unit tests for Google Sheets BI serializer (BigQuery dbdate, Decimal, nulls)."""

import json
from datetime import date
from decimal import Decimal

import pandas as pd

from bi_sync.export_to_sheets import _serialize_df_for_sheets


def test_serialize_df_handles_dbdate_decimal_and_nulls() -> None:
    df = pd.DataFrame(
        {
            "pnl_month": pd.Series([date(2025, 1, 1), date(2025, 2, 1)], dtype="dbdate"),
            "net_revenue_usd": [Decimal("1234.56"), None],
            "total_orders": pd.Series([42, pd.NA], dtype="Int64"),
            "department": ["Women", "Men"],
        }
    )
    values = _serialize_df_for_sheets(df)
    # Must serialize strictly with allow_nan=False just like requests/gspread does
    encoded = json.dumps(values, allow_nan=False)
    assert "2025-01-01" in encoded
    assert values[1] == ["2025-01-01", 1234.56, 42, "Women"]
    assert values[2] == ["2025-02-01", "", "", "Men"]
