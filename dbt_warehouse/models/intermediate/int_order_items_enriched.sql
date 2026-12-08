WITH items AS (
    SELECT * FROM {{ ref('stg_order_items') }}
),

products AS (
    SELECT * FROM {{ ref('stg_products') }}
),

users AS (
    SELECT * FROM {{ ref('stg_users') }}
),

fx AS (
    SELECT * FROM {{ ref('stg_fx_rates') }}
)

SELECT
    i.order_item_id,
    i.order_id,
    i.user_id,
    i.product_id,
    p.distribution_center_id,
    u.traffic_source,
    u.acquisition_channel_group,
    u.country,
    u.macro_region,
    u.local_currency_code,
    p.department,
    p.category,
    p.brand,
    i.item_status,
    i.item_created_at,
    i.order_date,
    i.shipped_at,
    i.delivered_at,
    i.returned_at,
    COALESCE(fx.usd_rate, NUMERIC '1.0') AS fx_usd_rate,
    -- Financial Accounting Logic
    i.sale_price_usd AS gross_revenue_usd,
    CASE
        WHEN i.item_status IN ('Returned', 'Cancelled') THEN i.sale_price_usd
        ELSE NUMERIC '0.00'
    END AS refund_amount_usd,
    CASE
        WHEN i.item_status IN ('Returned', 'Cancelled') THEN NUMERIC '0.00'
        ELSE i.sale_price_usd
    END AS net_revenue_usd,
    CASE
        WHEN i.item_status IN ('Returned', 'Cancelled') THEN NUMERIC '0.00'
        ELSE COALESCE(p.unit_cost_usd, NUMERIC '0.00')
    END AS cogs_usd,
    CASE
        WHEN i.item_status IN ('Returned', 'Cancelled') THEN NUMERIC '0.00'
        ELSE ROUND(i.sale_price_usd - COALESCE(p.unit_cost_usd, NUMERIC '0.00'), 2)
    END AS gross_profit_usd,
    (i.item_status = 'Returned') AS is_returned,
    (i.item_status = 'Cancelled') AS is_cancelled,
    (i.item_status = 'Complete') AS is_completed,
    i._ingested_at
FROM items AS i
LEFT JOIN products AS p
    ON i.product_id = p.product_id
LEFT JOIN users AS u
    ON i.user_id = u.user_id
LEFT JOIN fx
    ON u.local_currency_code = fx.currency_code
    AND DATE_TRUNC(i.order_date, MONTH) = fx.fx_month
