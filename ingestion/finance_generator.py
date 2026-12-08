"""Deterministic Enterprise Finance Feeds Generator (Budgets & FX Rates).

Produces realistic monthly department/category revenue budgets and FX exchange rates
so the warehouse supports Finance P&L vs. Budget Variance and multi-currency USD
normalization alongside thelook_ecommerce operational data.
"""

from __future__ import annotations

import hashlib
from datetime import date

import numpy as np
import pandas as pd

# Standard thelook_ecommerce categories mapped to departments with realistic monthly budget baselines
CATEGORY_BUDGET_BASELINES: list[tuple[str, str, float, float]] = [
    # (department, category, base_monthly_net_rev_usd, target_gross_margin_pct)
    ("Women", "Intimates", 18000.0, 0.54),
    ("Women", "Jeans", 28000.0, 0.52),
    ("Women", "Tops & Tees", 22000.0, 0.50),
    ("Women", "Fashion Hoodies & Sweatshirts", 24000.0, 0.51),
    ("Women", "Sweaters", 21000.0, 0.53),
    ("Women", "Outerwear & Coats", 32000.0, 0.55),
    ("Women", "Dresses", 26000.0, 0.56),
    ("Women", "Active", 19000.0, 0.52),
    ("Women", "Shorts", 14000.0, 0.49),
    ("Women", "Maternity", 11000.0, 0.51),
    ("Women", "Plus", 15000.0, 0.50),
    ("Women", "Swim", 16000.0, 0.54),
    ("Women", "Sleep & Lounge", 15000.0, 0.52),
    ("Women", "Accessories", 12000.0, 0.58),
    ("Women", "Leggings", 9000.0, 0.53),
    ("Women", "Blazers & Jackets", 17000.0, 0.56),
    ("Women", "Skirts", 10000.0, 0.52),
    ("Women", "Pants & Capris", 14000.0, 0.51),
    ("Women", "Socks & Hosiery", 6000.0, 0.55),
    ("Women", "Suits", 8000.0, 0.57),
    ("Women", "Jumpsuits & Rompers", 7000.0, 0.53),
    ("Women", "Clothing Sets", 5000.0, 0.52),
    ("Men", "Jeans", 31000.0, 0.51),
    ("Men", "Tops & Tees", 25000.0, 0.49),
    ("Men", "Fashion Hoodies & Sweatshirts", 26000.0, 0.50),
    ("Men", "Shorts", 18000.0, 0.48),
    ("Men", "Sweaters", 22000.0, 0.52),
    ("Men", "Outerwear & Coats", 35000.0, 0.54),
    ("Men", "Active", 21000.0, 0.51),
    ("Men", "Underwear", 14000.0, 0.53),
    ("Men", "Swim", 17000.0, 0.53),
    ("Men", "Sleep & Lounge", 13000.0, 0.51),
    ("Men", "Accessories", 13000.0, 0.57),
    ("Men", "Pants", 20000.0, 0.50),
    ("Men", "Socks", 7000.0, 0.54),
    ("Men", "Suits & Sport Coats", 24000.0, 0.56),
    ("Men", "Blazers & Jackets", 16000.0, 0.55),
]

# Seasonality multipliers by calendar month (retail Q4 lift)
SEASONALITY = {
    1: 0.88,
    2: 0.84,
    3: 0.94,
    4: 0.97,
    5: 1.02,
    6: 1.04,
    7: 1.01,
    8: 1.05,
    9: 1.03,
    10: 1.08,
    11: 1.24,
    12: 1.32,
}

# Realistic currency exchange rates to USD (base rate, annual drift, volatility)
CURRENCY_SPECS: dict[str, tuple[float, float, float]] = {
    "USD": (1.0000, 0.000, 0.000),
    "EUR": (1.0850, 0.004, 0.018),
    "GBP": (1.2650, 0.003, 0.016),
    "CAD": (0.7350, -0.003, 0.012),
    "AUD": (0.6580, -0.002, 0.015),
    "BRL": (0.1980, -0.008, 0.025),
    "JPY": (0.0067, -0.0002, 0.0004),
    "CNY": (0.1385, -0.001, 0.006),
    "KRW": (0.00074, -0.00001, 0.00003),
}


def _deterministic_noise(seed_str: str, scale: float = 0.04) -> float:
    """Stable hash-based noise in [-scale, +scale] for reproducible budgets."""
    digest = int(hashlib.sha256(seed_str.encode("utf-8")).hexdigest()[:8], 16)
    unit = (digest / 0xFFFFFFFF) * 2.0 - 1.0
    return unit * scale


def generate_finance_budgets(
    start_year: int = 2022,
    end_year: int | None = None,
    observed_monthly_rev: pd.DataFrame | None = None,
) -> pd.DataFrame:
    """Generate monthly department/category budget targets.

    If `observed_monthly_rev` (columns: budget_month, department, category, net_revenue_usd)
    is supplied, budgets are calibrated around actual historical volume (+/- 6-14% variance)
    so Executive Actual-vs-Budget dashboards reflect realistic enterprise variance patterns.
    """
    if end_year is None:
        end_year = date.today().year

    observed_lookup: dict[tuple[str, str, str], float] = {}
    if observed_monthly_rev is not None and not observed_monthly_rev.empty:
        for row in observed_monthly_rev.itertuples(index=False):
            key = (str(row.budget_month)[:10], str(row.department), str(row.category))
            observed_lookup[key] = float(row.net_revenue_usd)

    rows: list[dict] = []
    months = pd.date_range(f"{start_year}-01-01", f"{end_year}-12-01", freq="MS")

    for month_ts in months:
        month_str = month_ts.strftime("%Y-%m-%d")
        year_growth = 1.0 + 0.12 * (month_ts.year - start_year)
        season_mult = SEASONALITY[month_ts.month]

        for department, category, base_rev, target_margin in CATEGORY_BUDGET_BASELINES:
            key = (month_str, department, category)
            noise = _deterministic_noise(f"{month_str}|{department}|{category}", scale=0.11)

            if key in observed_lookup and observed_lookup[key] > 0:
                # Calibrate budget around observed volume with realistic +/- 11% variance
                budget_net_rev = round(observed_lookup[key] * (1.0 + noise), 2)
            else:
                budget_net_rev = round(base_rev * year_growth * season_mult * (1.0 + noise), 2)

            budget_cogs = round(budget_net_rev * (1.0 - target_margin), 2)
            budget_gross_profit = round(budget_net_rev - budget_cogs, 2)

            rows.append(
                {
                    "budget_id": hashlib.md5(f"{month_str}|{department}|{category}".encode()).hexdigest(),
                    "budget_month": month_str,
                    "fiscal_year": int(month_ts.year),
                    "fiscal_quarter": int((month_ts.month - 1) // 3 + 1),
                    "department": department,
                    "category": category,
                    "budget_net_revenue_usd": max(budget_net_rev, 100.0),
                    "budget_cogs_usd": max(budget_cogs, 50.0),
                    "budget_gross_profit_usd": max(budget_gross_profit, 50.0),
                    "target_gross_margin_pct": round(target_margin * 100.0, 2),
                }
            )

    return pd.DataFrame(rows)


def generate_fx_rates(start_year: int = 2022, end_year: int | None = None) -> pd.DataFrame:
    """Generate monthly FX exchange rates for multi-currency USD normalization."""
    if end_year is None:
        end_year = date.today().year

    rng = np.random.default_rng(seed=42)
    months = pd.date_range(f"{start_year}-01-01", f"{end_year}-12-01", freq="MS")

    rows: list[dict] = []
    for currency, (base_rate, annual_drift, vol) in CURRENCY_SPECS.items():
        for idx, month_ts in enumerate(months):
            if currency == "USD":
                rate = 1.0
            else:
                drift = annual_drift * (idx / 12.0)
                shock = float(rng.normal(0.0, vol)) if vol > 0 else 0.0
                rate = max(base_rate + drift + shock, base_rate * 0.65)
            rows.append(
                {
                    "fx_key": f"{month_ts.strftime('%Y-%m')}_{currency}",
                    "fx_month": month_ts.strftime("%Y-%m-%d"),
                    "currency_code": currency,
                    "usd_rate": round(rate, 6),
                }
            )

    return pd.DataFrame(rows)
