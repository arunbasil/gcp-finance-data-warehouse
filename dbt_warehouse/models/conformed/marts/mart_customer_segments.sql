-- BI Serving Mart 2B: Customer 360 LTV, Value Tier, Lifecycle & Geo Rollup (Zero PII)
SELECT
    macro_region,
    country,
    acquisition_channel_group,
    traffic_source,
    age_bracket,
    gender,
    customer_lifecycle_stage,
    customer_value_tier,
    COUNT(customer_key) AS customer_count,
    COUNTIF(is_repeat_customer) AS repeat_customers,
    COUNTIF(is_high_return_risk) AS high_return_risk_customers,
    SUM(lifetime_order_count) AS total_orders,
    ROUND(SUM(lifetime_net_revenue_usd), 2) AS total_net_revenue_usd,
    ROUND(SUM(lifetime_gross_profit_usd), 2) AS total_gross_profit_usd,
    ROUND(AVG(lifetime_net_revenue_usd), 2) AS avg_ltv_net_revenue_usd,
    ROUND(AVG(avg_order_value_usd), 2) AS avg_order_value_usd,
    ROUND(AVG(rfm_score), 2) AS avg_rfm_score,
    ROUND(AVG(lifetime_return_rate_pct), 2) AS avg_return_rate_pct
FROM {{ ref('dim_customers') }}
GROUP BY
    macro_region,
    country,
    acquisition_channel_group,
    traffic_source,
    age_bracket,
    gender,
    customer_lifecycle_stage,
    customer_value_tier
ORDER BY total_net_revenue_usd DESC
