-- BI Serving Mart 1: Executive Finance P&L & Actual vs. Budget Variance (Monthly)
WITH monthly_actuals AS (
    SELECT
        pnl_month,
        department,
        category,
        SUM(order_count) AS total_orders,
        SUM(units_sold) AS total_units,
        SUM(units_returned) AS returned_units,
        ROUND(SUM(gross_revenue_usd), 2) AS gross_revenue_usd,
        ROUND(SUM(refunds_usd), 2) AS refunds_usd,
        ROUND(SUM(net_revenue_usd), 2) AS net_revenue_usd,
        ROUND(SUM(cogs_usd), 2) AS cogs_usd,
        ROUND(SUM(gross_margin_usd), 2) AS gross_margin_usd
    FROM {{ ref('fct_finance_pnl_daily') }}
    GROUP BY pnl_month, department, category
),

budgets AS (
    SELECT * FROM {{ ref('stg_finance_budgets') }}
)

SELECT
    a.pnl_month,
    EXTRACT(YEAR FROM a.pnl_month) AS fiscal_year,
    EXTRACT(QUARTER FROM a.pnl_month) AS fiscal_quarter,
    a.department,
    a.category,
    a.total_orders,
    a.total_units,
    a.returned_units,
    ROUND(SAFE_DIVIDE(a.returned_units, NULLIF(a.total_units, 0)) * 100, 2) AS return_rate_pct,
    a.gross_revenue_usd,
    a.refunds_usd,
    a.net_revenue_usd,
    a.cogs_usd,
    a.gross_margin_usd,
    ROUND(SAFE_DIVIDE(a.gross_margin_usd, NULLIF(a.net_revenue_usd, 0)) * 100, 2) AS gross_margin_pct,
    COALESCE(b.budget_net_revenue_usd, NUMERIC '0.00') AS budget_net_revenue_usd,
    COALESCE(b.budget_gross_profit_usd, NUMERIC '0.00') AS budget_gross_profit_usd,
    ROUND(a.net_revenue_usd - COALESCE(b.budget_net_revenue_usd, NUMERIC '0.00'), 2) AS budget_variance_usd,
    ROUND(
        SAFE_DIVIDE(
            a.net_revenue_usd - COALESCE(b.budget_net_revenue_usd, NUMERIC '0.00'),
            NULLIF(b.budget_net_revenue_usd, 0)
        ) * 100,
        2
    ) AS budget_variance_pct
FROM monthly_actuals AS a
LEFT JOIN budgets AS b
    ON a.pnl_month = b.budget_month
    AND a.department = b.department
    AND a.category = b.category
ORDER BY a.pnl_month DESC, a.net_revenue_usd DESC
