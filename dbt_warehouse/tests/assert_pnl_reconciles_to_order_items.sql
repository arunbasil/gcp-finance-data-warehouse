-- Enterprise Financial Reconciliation Test:
-- Asserts that aggregated P&L Net Revenue, COGS, and Gross Margin in `fct_finance_pnl_daily`
-- reconcile to line-level `fct_order_items` to within $0.01!
WITH pnl_totals AS (
    SELECT
        ROUND(SUM(gross_revenue_usd), 2) AS pnl_gross_rev,
        ROUND(SUM(net_revenue_usd), 2) AS pnl_net_rev,
        ROUND(SUM(cogs_usd), 2) AS pnl_cogs,
        ROUND(SUM(gross_margin_usd), 2) AS pnl_margin
    FROM {{ ref('fct_finance_pnl_daily') }}
),

item_totals AS (
    SELECT
        ROUND(SUM(gross_revenue_usd), 2) AS item_gross_rev,
        ROUND(SUM(net_revenue_usd), 2) AS item_net_rev,
        ROUND(SUM(cogs_usd), 2) AS item_cogs,
        ROUND(SUM(gross_profit_usd), 2) AS item_margin
    FROM {{ ref('fct_order_items') }}
)

SELECT
    p.pnl_net_rev,
    i.item_net_rev,
    ABS(p.pnl_net_rev - i.item_net_rev) AS net_rev_diff,
    ABS(p.pnl_cogs - i.item_cogs) AS cogs_diff,
    ABS(p.pnl_margin - i.item_margin) AS margin_diff
FROM pnl_totals AS p
CROSS JOIN item_totals AS i
WHERE ABS(p.pnl_gross_rev - i.item_gross_rev) > 0.01
   OR ABS(p.pnl_net_rev - i.item_net_rev) > 0.01
   OR ABS(p.pnl_cogs - i.item_cogs) > 0.01
   OR ABS(p.pnl_margin - i.item_margin) > 0.01
