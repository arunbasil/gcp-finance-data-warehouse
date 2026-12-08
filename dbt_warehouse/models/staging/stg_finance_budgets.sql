WITH source AS (
    SELECT * FROM {{ source('raw_finance', 'raw_finance_budgets') }}
)

SELECT
    CAST(budget_id AS STRING) AS budget_id,
    DATE(CAST(budget_month AS STRING)) AS budget_month,
    CAST(fiscal_year AS INT64) AS fiscal_year,
    CAST(fiscal_quarter AS INT64) AS fiscal_quarter,
    TRIM(CAST(department AS STRING)) AS department,
    TRIM(CAST(category AS STRING)) AS category,
    ROUND(CAST(budget_net_revenue_usd AS NUMERIC), 2) AS budget_net_revenue_usd,
    ROUND(CAST(budget_cogs_usd AS NUMERIC), 2) AS budget_cogs_usd,
    ROUND(CAST(budget_gross_profit_usd AS NUMERIC), 2) AS budget_gross_profit_usd,
    ROUND(CAST(target_gross_margin_pct AS NUMERIC), 2) AS target_gross_margin_pct,
    CAST(_ingested_at AS TIMESTAMP) AS _ingested_at
FROM source
WHERE budget_id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY budget_id ORDER BY _ingested_at DESC) = 1
