WITH date_spine AS (
    SELECT day AS full_date
    FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2022-01-01', DATE '2027-12-31', INTERVAL 1 DAY)) AS day
)

SELECT
    CAST(FORMAT_DATE('%Y%m%d', full_date) AS INT64) AS date_key,
    full_date,
    EXTRACT(YEAR FROM full_date) AS fiscal_year,
    EXTRACT(QUARTER FROM full_date) AS fiscal_quarter,
    CONCAT('FY', CAST(EXTRACT(YEAR FROM full_date) AS STRING), '-Q', CAST(EXTRACT(QUARTER FROM full_date) AS STRING)) AS fiscal_year_quarter,
    EXTRACT(MONTH FROM full_date) AS month_number,
    FORMAT_DATE('%B', full_date) AS month_name,
    FORMAT_DATE('%Y-%m', full_date) AS year_month,
    DATE_TRUNC(full_date, MONTH) AS month_start_date,
    LAST_DAY(full_date, MONTH) AS month_end_date,
    EXTRACT(DAY FROM LAST_DAY(full_date, MONTH)) AS days_in_month,
    EXTRACT(DAYOFWEEK FROM full_date) AS day_of_week_num,
    FORMAT_DATE('%A', full_date) AS day_of_week_name,
    (EXTRACT(DAYOFWEEK FROM full_date) IN (1, 7)) AS is_weekend
FROM date_spine
