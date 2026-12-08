{% snapshot snp_products %}

{{
    config(
      target_schema='snapshots' if target.name == 'prod' else target.schema,
      unique_key='product_id',
      strategy='check',
      check_cols=['unit_cost_usd', 'retail_price_usd', 'category', 'department', 'brand'],
      invalidate_hard_deletes=True
    )
}}

SELECT
    product_id,
    product_name,
    brand,
    category,
    department,
    sku,
    distribution_center_id,
    unit_cost_usd,
    retail_price_usd,
    _ingested_at
FROM {{ ref('stg_products') }}

{% endsnapshot %}
