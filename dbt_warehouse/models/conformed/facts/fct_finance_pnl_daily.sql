{{
    config(
        materialized='incremental',
        unique_key='pnl_key',
        incremental_strategy='merge',
        partition_by={
            'field': 'pnl_date',
            'data_type': 'date',
            'granularity': 'day'
        },
        cluster_by=['department', 'category']
    )
}}

WITH daily_actuals AS (
    SELECT
        order_date AS pnl_date,
        date_key,
        department,
        category,
        COUNT(DISTINCT order_id) AS order_count,
        COUNT(order_item_key) AS units_sold,
        COUNTIF(is_returned) AS units_returned,
        COUNTIF(is_cancelled) AS units_cancelled,
        ROUND(SUM(gross_revenue_usd), 2) AS gross_revenue_usd,
        ROUND(SUM(refund_amount_usd), 2) AS refunds_usd,
        ROUND(SUM(net_revenue_usd), 2) AS net_revenue_usd,
        ROUND(SUM(cogs_usd), 2) AS cogs_usd,
        ROUND(SUM(gross_profit_usd), 2) AS gross_margin_usd
    FROM {{ ref('fct_order_items') }}
    {% if is_incremental() %}
        WHERE order_date >= DATE_SUB(
            (SELECT COALESCE(MAX(pnl_date), DATE '2022-01-01') FROM {{ this }}),
            INTERVAL 7 DAY
        )
    {% endif %}
    GROUP BY order_date, date_key, department, category
),

dates AS (
    SELECT
        full_date,
        month_start_date,
        days_in_month
    FROM {{ ref('dim_date') }}
),

budgets AS (
    SELECT * FROM {{ ref('stg_finance_budgets') }}
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['a.pnl_date', 'a.department', 'a.category']) }} AS pnl_key,
    a.date_key,
    a.pnl_date,
    d.month_start_date AS pnl_month,
    a.department,
    a.category,
    a.order_count,
    a.units_sold,
    a.units_returned,
    a.units_cancelled,
    a.gross_revenue_usd,
    a.refunds_usd,
    a.net_revenue_usd,
    a.cogs_usd,
    a.gross_margin_usd,
    ROUND(SAFE_DIVIDE(a.gross_margin_usd, NULLIF(a.net_revenue_usd, 0)) * 100, 2) AS gross_margin_pct,
    ROUND(SAFE_DIVIDE(COALESCE(b.budget_net_revenue_usd, NUMERIC '0.00'), d.days_in_month), 2) AS budget_net_revenue_usd,
    ROUND(SAFE_DIVIDE(COALESCE(b.budget_cogs_usd, NUMERIC '0.00'), d.days_in_month), 2) AS budget_cogs_usd,
    ROUND(
        a.net_revenue_usd - SAFE_DIVIDE(COALESCE(b.budget_net_revenue_usd, NUMERIC '0.00'), d.days_in_month),
        2
    ) AS budget_variance_usd,
    CURRENT_TIMESTAMP() AS dw_updated_at
FROM daily_actuals AS a
INNER JOIN dates AS d
    ON a.pnl_date = d.full_date
LEFT JOIN budgets AS b
    ON d.month_start_date = b.budget_month
    AND a.department = b.department
    AND a.category = b.category
