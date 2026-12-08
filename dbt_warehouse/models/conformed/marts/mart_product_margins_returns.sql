-- BI Serving Mart 3: Product Margins & Return/Refund Leakage by Category, Brand & Distribution Center
WITH items AS (
    SELECT * FROM {{ ref('fct_order_items') }}
),

products AS (
    SELECT * FROM {{ ref('dim_products') }}
),

dcs AS (
    SELECT * FROM {{ ref('dim_distribution_centers') }}
)

SELECT
    p.department,
    p.category,
    p.brand,
    p.margin_tier,
    d.distribution_center_name,
    COUNT(DISTINCT i.order_id) AS total_orders,
    COUNT(i.order_item_key) AS total_units,
    COUNTIF(i.is_returned) AS returned_units,
    COUNTIF(i.is_cancelled) AS cancelled_units,
    ROUND(SAFE_DIVIDE(COUNTIF(i.is_returned), COUNT(i.order_item_key)) * 100, 2) AS return_rate_pct,
    ROUND(SAFE_DIVIDE(COUNTIF(i.is_cancelled), COUNT(i.order_item_key)) * 100, 2) AS cancel_rate_pct,
    ROUND(SUM(i.gross_revenue_usd), 2) AS gross_revenue_usd,
    ROUND(SUM(i.refund_amount_usd), 2) AS refund_leakage_usd,
    ROUND(SUM(i.net_revenue_usd), 2) AS net_revenue_usd,
    ROUND(SUM(i.cogs_usd), 2) AS cogs_usd,
    ROUND(SUM(i.gross_profit_usd), 2) AS gross_profit_usd,
    ROUND(SAFE_DIVIDE(SUM(i.gross_profit_usd), NULLIF(SUM(i.net_revenue_usd), 0)) * 100, 2) AS realized_gross_margin_pct
FROM items AS i
INNER JOIN products AS p
    ON i.product_key = p.product_key
LEFT JOIN dcs AS d
    ON i.dc_key = d.dc_key
GROUP BY
    p.department,
    p.category,
    p.brand,
    p.margin_tier,
    d.distribution_center_name
HAVING COUNT(i.order_item_key) >= 10
ORDER BY net_revenue_usd DESC
