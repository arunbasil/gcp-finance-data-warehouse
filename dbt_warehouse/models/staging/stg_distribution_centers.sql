WITH source AS (
    SELECT * FROM {{ source('raw_ecommerce', 'raw_distribution_centers') }}
)

SELECT
    CAST(id AS INT64) AS distribution_center_id,
    TRIM(CAST(name AS STRING)) AS distribution_center_name,
    CAST(latitude AS FLOAT64) AS latitude,
    CAST(longitude AS FLOAT64) AS longitude,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY _ingested_at DESC) = 1
