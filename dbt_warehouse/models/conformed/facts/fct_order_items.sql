{{
    config(
        materialized='incremental',
        unique_key='order_item_key',
        incremental_strategy='merge',
        partition_by={
            'field': 'order_date',
            'data_type': 'date',
            'granularity': 'day'
        },
        cluster_by=['department', 'category', 'customer_key']
    )
}}

WITH enriched AS (
    SELECT * FROM {{ ref('int_order_items_enriched') }}
    {% if is_incremental() %}
        -- Reprocess rolling 7-day window to capture late-arriving returns/cancellations cleanly
        WHERE order_date >= DATE_SUB(
            (SELECT COALESCE(MAX(order_date), DATE '2022-01-01') FROM {{ this }}),
            INTERVAL 7 DAY
        )
    {% endif %}
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['order_item_id']) }} AS order_item_key,
    order_item_id,
    order_id,
    CAST(FORMAT_DATE('%Y%m%d', order_date) AS INT64) AS date_key,
    order_date,
    {{ dbt_utils.generate_surrogate_key(['user_id']) }} AS customer_key,
    {{ dbt_utils.generate_surrogate_key(['product_id']) }} AS product_key,
    {{ dbt_utils.generate_surrogate_key(['distribution_center_id']) }} AS dc_key,
    {{ dbt_utils.generate_surrogate_key(['traffic_source']) }} AS channel_key,
    department,
    category,
    item_status,
    gross_revenue_usd,
    refund_amount_usd,
    net_revenue_usd,
    cogs_usd,
    gross_profit_usd,
    fx_usd_rate,
    is_returned,
    is_cancelled,
    is_completed,
    item_created_at,
    shipped_at,
    delivered_at,
    returned_at,
    CURRENT_TIMESTAMP() AS dw_updated_at
FROM enriched
