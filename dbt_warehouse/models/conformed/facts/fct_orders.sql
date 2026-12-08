{{
    config(
        materialized='incremental',
        unique_key='order_key',
        incremental_strategy='merge',
        partition_by={
            'field': 'order_date',
            'data_type': 'date',
            'granularity': 'day'
        },
        cluster_by=['customer_key', 'order_status']
    )
}}

WITH order_agg AS (
    SELECT
        order_id,
        MIN(order_date) AS order_date,
        ANY_VALUE(customer_key) AS customer_key,
        ANY_VALUE(channel_key) AS channel_key,
        COUNT(order_item_key) AS items_count,
        ROUND(SUM(gross_revenue_usd), 2) AS gross_revenue_usd,
        ROUND(SUM(refund_amount_usd), 2) AS refund_amount_usd,
        ROUND(SUM(net_revenue_usd), 2) AS net_revenue_usd,
        ROUND(SUM(cogs_usd), 2) AS cogs_usd,
        ROUND(SUM(gross_profit_usd), 2) AS gross_profit_usd,
        LOGICAL_OR(is_returned) AS has_returned_item,
        LOGICAL_OR(is_cancelled) AS has_cancelled_item
    FROM {{ ref('fct_order_items') }}
    GROUP BY order_id
),

orders_hdr AS (
    SELECT
        order_id,
        order_status,
        order_created_at
    FROM {{ ref('stg_orders') }}
),

sequenced AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['a.order_id']) }} AS order_key,
        a.order_id,
        CAST(FORMAT_DATE('%Y%m%d', a.order_date) AS INT64) AS date_key,
        a.order_date,
        a.customer_key,
        a.channel_key,
        h.order_status,
        a.items_count,
        a.gross_revenue_usd,
        a.refund_amount_usd,
        a.net_revenue_usd,
        a.cogs_usd,
        a.gross_profit_usd,
        a.has_returned_item,
        a.has_cancelled_item,
        ROW_NUMBER() OVER (PARTITION BY a.customer_key ORDER BY h.order_created_at, a.order_id) AS customer_order_seq_num,
        h.order_created_at,
        CURRENT_TIMESTAMP() AS dw_updated_at
    FROM order_agg AS a
    INNER JOIN orders_hdr AS h
        ON a.order_id = h.order_id
)

SELECT
    *,
    (customer_order_seq_num = 1) AS is_first_order
FROM sequenced
{% if is_incremental() %}
WHERE order_date >= DATE_SUB(
    (SELECT COALESCE(MAX(order_date), DATE '2022-01-01') FROM {{ this }}),
    INTERVAL 7 DAY
)
{% endif %}
