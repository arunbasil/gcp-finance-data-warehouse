-- BI Serving Mart 2A: Monthly Acquisition Cohort Retention Matrix
WITH customer_first_order AS (
    SELECT
        customer_key,
        DATE_TRUNC(first_order_date, MONTH) AS cohort_month,
        acquisition_channel_group,
        macro_region
    FROM {{ ref('dim_customers') }}
    WHERE first_order_date IS NOT NULL
),

cohort_sizes AS (
    SELECT
        cohort_month,
        COUNT(DISTINCT customer_key) AS cohort_customers
    FROM customer_first_order
    GROUP BY cohort_month
),

order_activity AS (
    SELECT
        c.cohort_month,
        DATE_DIFF(DATE_TRUNC(o.order_date, MONTH), c.cohort_month, MONTH) AS months_since_acquisition,
        COUNT(DISTINCT o.customer_key) AS active_customers,
        COUNT(DISTINCT o.order_id) AS orders_count,
        ROUND(SUM(o.net_revenue_usd), 2) AS cohort_net_revenue_usd
    FROM {{ ref('fct_orders') }} AS o
    INNER JOIN customer_first_order AS c
        ON o.customer_key = c.customer_key
    GROUP BY c.cohort_month, months_since_acquisition
)

SELECT
    a.cohort_month,
    a.months_since_acquisition,
    s.cohort_customers,
    a.active_customers,
    ROUND(SAFE_DIVIDE(a.active_customers, s.cohort_customers) * 100, 2) AS retention_rate_pct,
    a.orders_count,
    a.cohort_net_revenue_usd,
    ROUND(SAFE_DIVIDE(a.cohort_net_revenue_usd, s.cohort_customers), 2) AS rev_per_cohort_customer_usd
FROM order_activity AS a
INNER JOIN cohort_sizes AS s
    ON a.cohort_month = s.cohort_month
WHERE a.months_since_acquisition BETWEEN 0 AND 12
ORDER BY a.cohort_month DESC, a.months_since_acquisition ASC
