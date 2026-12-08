WITH source AS (
    SELECT * FROM {{ source('raw_ecommerce', 'raw_products') }}
)

SELECT
    CAST(id AS INT64) AS product_id,
    TRIM(COALESCE(CAST(name AS STRING), 'Unnamed Product')) AS product_name,
    TRIM(COALESCE(CAST(brand AS STRING), 'Unbranded')) AS brand,
    TRIM(COALESCE(CAST(category AS STRING), 'Uncategorized')) AS category,
    TRIM(COALESCE(CAST(department AS STRING), 'General')) AS department,
    TRIM(CAST(sku AS STRING)) AS sku,
    CAST(distribution_center_id AS INT64) AS distribution_center_id,
    ROUND(CAST(cost AS NUMERIC), 2) AS unit_cost_usd,
    ROUND(CAST(retail_price AS NUMERIC), 2) AS retail_price_usd,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY _ingested_at DESC) = 1
