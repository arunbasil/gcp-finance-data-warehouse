WITH enriched AS (
    SELECT * FROM {{ ref('int_order_items_enriched') }}
),

reference_date AS (
    SELECT COALESCE(MAX(order_date), CURRENT_DATE()) AS as_of_date
    FROM enriched
)

SELECT
    e.user_id,
    MIN(e.order_date) AS first_order_date,
    MAX(e.order_date) AS most_recent_order_date,
    DATE_DIFF(MAX(r.as_of_date), MAX(e.order_date), DAY) AS days_since_last_order,
    COUNT(DISTINCT e.order_id) AS lifetime_order_count,
    COUNT(e.order_item_id) AS lifetime_items_purchased,
    ROUND(SUM(e.gross_revenue_usd), 2) AS lifetime_gross_revenue_usd,
    ROUND(SUM(e.refund_amount_usd), 2) AS lifetime_refunds_usd,
    ROUND(SUM(e.net_revenue_usd), 2) AS lifetime_net_revenue_usd,
    ROUND(SUM(e.cogs_usd), 2) AS lifetime_cogs_usd,
    ROUND(SUM(e.gross_profit_usd), 2) AS lifetime_gross_profit_usd,
    ROUND(SAFE_DIVIDE(SUM(e.net_revenue_usd), COUNT(DISTINCT e.order_id)), 2) AS avg_order_value_usd,
    COUNTIF(e.is_returned) AS lifetime_return_count,
    ROUND(SAFE_DIVIDE(COUNTIF(e.is_returned), COUNT(e.order_item_id)) * 100, 2) AS lifetime_return_rate_pct
FROM enriched AS e
CROSS JOIN reference_date AS r
GROUP BY e.user_id
