-- Enterprise PII Governance Test:
-- Asserts that NO unhashed raw email addresses (containing '@') ever leak into `conformed.dim_customers`.
SELECT
    customer_key,
    email_hash,
    customer_full_name_masked
FROM {{ ref('dim_customers') }}
WHERE CONTAINS_SUBSTR(email_hash, '@')
   OR CONTAINS_SUBSTR(customer_full_name_masked, '@')
   OR LENGTH(email_hash) != 64
