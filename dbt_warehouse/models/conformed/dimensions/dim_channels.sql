WITH distinct_channels AS (
    SELECT DISTINCT
        traffic_source,
        acquisition_channel_group
    FROM {{ ref('stg_users') }}
)

SELECT
    {{ dbt_utils.generate_surrogate_key(['traffic_source']) }} AS channel_key,
    traffic_source,
    acquisition_channel_group AS channel_group,
    CURRENT_TIMESTAMP() AS dw_updated_at
FROM distinct_channels
