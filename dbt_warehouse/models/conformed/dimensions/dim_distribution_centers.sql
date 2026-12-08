SELECT
    {{ dbt_utils.generate_surrogate_key(['distribution_center_id']) }} AS dc_key,
    distribution_center_id,
    distribution_center_name,
    latitude,
    longitude,
    CURRENT_TIMESTAMP() AS dw_updated_at
FROM {{ ref('stg_distribution_centers') }}
