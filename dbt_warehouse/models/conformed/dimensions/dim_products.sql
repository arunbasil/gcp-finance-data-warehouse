{{
    config(
        materialized='table',
        cluster_by=['department', 'category', 'brand']
    )
}}

WITH current_products AS (
    SELECT *
    FROM {{ ref('snp_products') }}
    WHERE dbt_valid_to IS NULL
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['product_id']) }} AS product_key,
    product_id,
    product_name,
    brand,
    category,
    department,
    sku,
    distribution_center_id,
    unit_cost_usd,
    retail_price_usd,
    ROUND(retail_price_usd - unit_cost_usd, 2) AS standard_unit_margin_usd,
    ROUND(SAFE_DIVIDE(retail_price_usd - unit_cost_usd, NULLIF(retail_price_usd, 0)) * 100, 2) AS standard_margin_pct,
    CASE
        WHEN SAFE_DIVIDE(retail_price_usd - unit_cost_usd, NULLIF(retail_price_usd, 0)) >= 0.55 THEN 'High Margin (>=55%)'
        WHEN SAFE_DIVIDE(retail_price_usd - unit_cost_usd, NULLIF(retail_price_usd, 0)) >= 0.45 THEN 'Medium Margin (45-55%)'
        ELSE 'Low Margin (<45%)'
    END AS margin_tier,
    dbt_valid_from AS scd_valid_from,
    CURRENT_TIMESTAMP() AS dw_updated_at
FROM current_products
