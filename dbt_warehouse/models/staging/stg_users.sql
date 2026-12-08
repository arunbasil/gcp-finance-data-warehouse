WITH source AS (
    SELECT * FROM {{ source('raw_ecommerce', 'raw_users') }}
),

cleaned AS (
    SELECT
        CAST(id AS INT64) AS user_id,
        -- Mask full name & SHA-256 hash email in Silver so raw PII never flows to Gold/BI
        CONCAT(
            SUBSTR(TRIM(COALESCE(CAST(first_name AS STRING), 'U')), 1, 1),
            '*** ',
            SUBSTR(TRIM(COALESCE(CAST(last_name AS STRING), 'N')), 1, 1),
            '***'
        ) AS customer_full_name_masked,
        TO_HEX(SHA256(LOWER(TRIM(COALESCE(CAST(email AS STRING), ''))))) AS email_hash,
        LOWER(SPLIT(TRIM(COALESCE(CAST(email AS STRING), '')), '@')[SAFE_OFFSET(1)]) AS email_domain,
        CAST(age AS INT64) AS age,
        CASE
            WHEN CAST(age AS INT64) < 18 THEN 'Under 18'
            WHEN CAST(age AS INT64) BETWEEN 18 AND 24 THEN '18-24'
            WHEN CAST(age AS INT64) BETWEEN 25 AND 34 THEN '25-34'
            WHEN CAST(age AS INT64) BETWEEN 35 AND 44 THEN '35-44'
            WHEN CAST(age AS INT64) BETWEEN 45 AND 54 THEN '45-54'
            WHEN CAST(age AS INT64) BETWEEN 55 AND 64 THEN '55-64'
            WHEN CAST(age AS INT64) >= 65 THEN '65+'
            ELSE 'Unknown'
        END AS age_bracket,
        CASE
            WHEN UPPER(TRIM(CAST(gender AS STRING))) = 'F' THEN 'Female'
            WHEN UPPER(TRIM(CAST(gender AS STRING))) = 'M' THEN 'Male'
            ELSE 'Other/Unknown'
        END AS gender,
        TRIM(COALESCE(CAST(country AS STRING), 'Unknown')) AS country,
        TRIM(COALESCE(CAST(state AS STRING), 'Unknown')) AS state,
        TRIM(COALESCE(CAST(city AS STRING), 'Unknown')) AS city,
        TRIM(COALESCE(CAST(postal_code AS STRING), 'Unknown')) AS postal_code,
        CAST(latitude AS FLOAT64) AS latitude,
        CAST(longitude AS FLOAT64) AS longitude,
        TRIM(COALESCE(CAST(traffic_source AS STRING), 'Unknown')) AS traffic_source,
        CAST(created_at AS TIMESTAMP) AS signup_at,
        DATE(CAST(created_at AS TIMESTAMP)) AS signup_date,
        DATE_TRUNC(DATE(CAST(created_at AS TIMESTAMP)), MONTH) AS signup_cohort_month,
        CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
    FROM source
    WHERE id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY id ORDER BY _ingested_at DESC) = 1
)

SELECT
    *,
    CASE
        WHEN country IN ('United States', 'Canada') THEN 'North America'
        WHEN country IN ('United Kingdom', 'Germany', 'France', 'Spain', 'Belgium', 'Poland', 'Austria', 'Italy', 'Netherlands') THEN 'EMEA'
        WHEN country IN ('China', 'Japan', 'South Korea', 'Australia', 'India', 'Singapore') THEN 'APAC'
        WHEN country IN ('Brasil', 'Brazil', 'Colombia', 'Mexico', 'Argentina') THEN 'LATAM'
        ELSE 'Rest of World'
    END AS macro_region,
    CASE
        WHEN country = 'United States' THEN 'USD'
        WHEN country = 'Canada' THEN 'CAD'
        WHEN country = 'United Kingdom' THEN 'GBP'
        WHEN country IN ('Germany', 'France', 'Spain', 'Belgium', 'Austria', 'Italy', 'Netherlands') THEN 'EUR'
        WHEN country IN ('Brasil', 'Brazil') THEN 'BRL'
        WHEN country = 'Japan' THEN 'JPY'
        WHEN country = 'China' THEN 'CNY'
        WHEN country = 'South Korea' THEN 'KRW'
        WHEN country = 'Australia' THEN 'AUD'
        ELSE 'USD'
    END AS local_currency_code,
    CASE
        WHEN traffic_source IN ('Search', 'Display', 'Facebook') THEN 'Paid'
        WHEN traffic_source IN ('Organic') THEN 'Organic'
        WHEN traffic_source IN ('Email') THEN 'CRM/Email'
        ELSE 'Other'
    END AS acquisition_channel_group
FROM cleaned
