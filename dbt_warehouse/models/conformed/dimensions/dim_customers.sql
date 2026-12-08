{{
    config(
        materialized='table',
        cluster_by=['macro_region', 'customer_value_tier', 'customer_lifecycle_stage']
    )
}}

-- Enterprise Customer 360 Dimension (PII-Governed, Geography Hierarchy, Acquisition, RFM/LTV & Risk)
WITH users AS (
    SELECT * FROM {{ ref('stg_users') }}
),

metrics AS (
    SELECT * FROM {{ ref('int_customer_order_metrics') }}
),

as_of AS (
    SELECT COALESCE(MAX(most_recent_order_date), CURRENT_DATE()) AS ref_date
    FROM metrics
),

joined AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['u.user_id']) }} AS customer_key,
        u.user_id,
        -- Demographics & Governed PII (raw email is SHA-256 hashed; never exposed in conformed)
        u.customer_full_name_masked,
        u.email_hash,
        u.email_domain,
        u.age,
        u.age_bracket,
        u.gender,
        -- Geography Hierarchy
        u.country,
        u.macro_region,
        u.state,
        u.city,
        u.postal_code,
        u.latitude,
        u.longitude,
        u.local_currency_code,
        -- Acquisition & Attribution
        u.signup_date,
        u.signup_cohort_month,
        u.traffic_source,
        u.acquisition_channel_group,
        CASE
            WHEN m.first_order_date IS NOT NULL
                THEN GREATEST(DATE_DIFF(m.first_order_date, u.signup_date, DAY), 0)
            ELSE NULL
        END AS days_to_first_order,
        -- Recency & Lifecycle
        m.first_order_date,
        m.most_recent_order_date,
        m.days_since_last_order,
        GREATEST(DATE_DIFF(a.ref_date, u.signup_date, DAY), 0) AS customer_tenure_days,
        CASE
            WHEN m.lifetime_order_count IS NULL OR m.lifetime_order_count = 0 THEN 'Never Purchased'
            WHEN m.days_since_last_order <= 30 AND m.lifetime_order_count = 1 THEN 'New (0-30d)'
            WHEN m.days_since_last_order <= 90 THEN 'Active Repeat'
            WHEN m.days_since_last_order <= 180 THEN 'At Risk (91-180d)'
            ELSE 'Churned (>180d)'
        END AS customer_lifecycle_stage,
        -- Lifetime Financial Value (LTV)
        COALESCE(m.lifetime_order_count, 0) AS lifetime_order_count,
        COALESCE(m.lifetime_items_purchased, 0) AS lifetime_items_purchased,
        COALESCE(m.lifetime_gross_revenue_usd, NUMERIC '0.00') AS lifetime_gross_revenue_usd,
        COALESCE(m.lifetime_refunds_usd, NUMERIC '0.00') AS lifetime_refunds_usd,
        COALESCE(m.lifetime_net_revenue_usd, NUMERIC '0.00') AS lifetime_net_revenue_usd,
        COALESCE(m.lifetime_cogs_usd, NUMERIC '0.00') AS lifetime_cogs_usd,
        COALESCE(m.lifetime_gross_profit_usd, NUMERIC '0.00') AS lifetime_gross_profit_usd,
        COALESCE(m.avg_order_value_usd, NUMERIC '0.00') AS avg_order_value_usd,
        -- Risk & Segmentation
        COALESCE(m.lifetime_return_count, 0) AS lifetime_return_count,
        COALESCE(m.lifetime_return_rate_pct, NUMERIC '0.00') AS lifetime_return_rate_pct,
        (COALESCE(m.lifetime_order_count, 0) >= 2) AS is_repeat_customer,
        (COALESCE(m.lifetime_items_purchased, 0) >= 3 AND COALESCE(m.lifetime_return_rate_pct, 0) > 30) AS is_high_return_risk,
        -- Simple interpretable RFM composite score (3 to 15)
        CASE
            WHEN COALESCE(m.lifetime_order_count, 0) = 0 THEN 0
            ELSE
                (CASE WHEN m.days_since_last_order <= 30 THEN 5 WHEN m.days_since_last_order <= 90 THEN 4 WHEN m.days_since_last_order <= 180 THEN 3 WHEN m.days_since_last_order <= 365 THEN 2 ELSE 1 END)
                + (CASE WHEN m.lifetime_order_count >= 5 THEN 5 WHEN m.lifetime_order_count >= 3 THEN 4 WHEN m.lifetime_order_count = 2 THEN 3 ELSE 2 END)
                + (CASE WHEN m.lifetime_net_revenue_usd >= 500 THEN 5 WHEN m.lifetime_net_revenue_usd >= 250 THEN 4 WHEN m.lifetime_net_revenue_usd >= 100 THEN 3 WHEN m.lifetime_net_revenue_usd >= 40 THEN 2 ELSE 1 END)
        END AS rfm_score,
        CASE
            WHEN COALESCE(m.lifetime_order_count, 0) = 0 THEN 'Prospect'
            WHEN COALESCE(m.lifetime_net_revenue_usd, 0) >= 500 THEN 'Platinum / VIP'
            WHEN COALESCE(m.lifetime_net_revenue_usd, 0) >= 200 THEN 'Gold'
            WHEN COALESCE(m.lifetime_net_revenue_usd, 0) >= 75 THEN 'Silver'
            ELSE 'Bronze'
        END AS customer_value_tier,
        -- Audit Metadata
        u._ingested_at AS dw_created_at,
        CURRENT_TIMESTAMP() AS dw_updated_at
    FROM users AS u
    LEFT JOIN metrics AS m
        ON u.user_id = m.user_id
    CROSS JOIN as_of AS a
)

SELECT * FROM joined
