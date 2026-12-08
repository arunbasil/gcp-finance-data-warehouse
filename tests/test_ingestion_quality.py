"""Unit tests for Gate 1 Pre-Load Data Quality Circuit Breaker and Finance Feeds."""

import pandas as pd
import pytest

from ingestion.extract_and_load import (
    QUALITY_CONTRACTS,
    DataQualityError,
    validate_dataframe,
)
from ingestion.finance_generator import generate_finance_budgets, generate_fx_rates


def test_finance_budgets_pass_quality_contract() -> None:
    df = generate_finance_budgets(start_year=2024, end_year=2025)
    validate_dataframe(df, QUALITY_CONTRACTS["raw_finance_budgets"])
    assert df["budget_net_revenue_usd"].min() > 0
    assert df["budget_id"].is_unique


def test_fx_rates_pass_quality_contract_and_usd_is_one() -> None:
    df = generate_fx_rates(start_year=2024, end_year=2025)
    validate_dataframe(df, QUALITY_CONTRACTS["raw_fx_rates"])
    usd_rates = df[df["currency_code"] == "USD"]["usd_rate"]
    assert (usd_rates == 1.0).all()


def test_gate1_blocks_duplicate_primary_keys() -> None:
    df = generate_fx_rates(start_year=2024, end_year=2025)
    df_bad = pd.concat([df, df.iloc[[0]]], ignore_index=True)
    with pytest.raises(DataQualityError, match="duplicates"):
        validate_dataframe(df_bad, QUALITY_CONTRACTS["raw_fx_rates"])


def test_gate1_blocks_negative_prices() -> None:
    contract = QUALITY_CONTRACTS["raw_order_items"]
    df_bad = pd.DataFrame(
        {
            "id": list(range(1, 105)),
            "order_id": list(range(1, 105)),
            "user_id": list(range(1, 105)),
            "product_id": [1] * 104,
            "status": ["Complete"] * 104,
            "sale_price": [-5.0] + [25.0] * 103,
            "created_at": ["2025-01-01"] * 104,
        }
    )
    with pytest.raises(DataQualityError, match="negative values"):
        validate_dataframe(df_bad, contract)
