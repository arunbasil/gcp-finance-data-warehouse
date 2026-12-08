WITH source AS (
    SELECT * FROM {{ source('raw_ecommerce', 'raw_orders') }}
)

SELECT
    CAST(order_id AS INT64) AS order_id,
    CAST(user_id AS INT64) AS user_id,
    TRIM(CAST(status AS STRING)) AS order_status,
    UPPER(TRIM(CAST(gender AS STRING))) AS order_gender,
    CAST(created_at AS TIMESTAMP) AS order_created_at,
    DATE(CAST(created_at AS TIMESTAMP)) AS order_date,
    CAST(shipped_at AS TIMESTAMP) AS shipped_at,
    CAST(delivered_at AS TIMESTAMP) AS delivered_at,
    CAST(returned_at AS TIMESTAMP) AS returned_at,
    CAST(num_of_item AS INT64) AS num_of_items,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE order_id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY _ingested_at DESC) = 1
