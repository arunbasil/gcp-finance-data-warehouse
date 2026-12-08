WITH source AS (
    SELECT * FROM {{ source('raw_ecommerce', 'raw_order_items') }}
)

SELECT
    CAST(id AS INT64) AS order_item_id,
    CAST(order_id AS INT64) AS order_id,
    CAST(user_id AS INT64) AS user_id,
    CAST(product_id AS INT64) AS product_id,
    CAST(inventory_item_id AS INT64) AS inventory_item_id,
    TRIM(CAST(status AS STRING)) AS item_status,
    CAST(created_at AS TIMESTAMP) AS item_created_at,
    DATE(CAST(created_at AS TIMESTAMP)) AS order_date,
    CAST(shipped_at AS TIMESTAMP) AS shipped_at,
    CAST(delivered_at AS TIMESTAMP) AS delivered_at,
    CAST(returned_at AS TIMESTAMP) AS returned_at,
    ROUND(CAST(sale_price AS NUMERIC), 2) AS sale_price_usd,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY _ingested_at DESC) = 1
