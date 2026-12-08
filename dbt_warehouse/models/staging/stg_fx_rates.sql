WITH source AS (
    SELECT * FROM {{ source('raw_finance', 'raw_fx_rates') }}
)

SELECT
    CAST(fx_key AS STRING) AS fx_key,
    DATE(CAST(fx_month AS STRING)) AS fx_month,
    UPPER(TRIM(CAST(currency_code AS STRING))) AS currency_code,
    CAST(usd_rate AS NUMERIC) AS usd_rate,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE fx_key IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY fx_key ORDER BY _ingested_at DESC) = 1
