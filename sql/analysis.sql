-- Question 1: What was each bank's profit in every quarter of the last 5 years?

-- 1a. Each bank's average, lowest and highest quarter over the 20 quarters, largest average first.
SELECT
    bank_name,
    COUNT(*)                             AS quarters,
    ROUND(AVG(net_income) / 1e9, 2)      AS average_bn,
    ROUND(MIN(net_income) / 1e9, 2)      AS lowest_bn,
    ROUND(MAX(net_income) / 1e9, 2)      AS highest_bn
FROM vw_quarterly_profit
GROUP BY bank_name
ORDER BY average_bn DESC;

-- 1b. The losing quarters (net income below zero).
SELECT
    bank_name,
    quarter_label,
    ROUND(net_income / 1e9, 2)           AS net_income_bn
FROM vw_quarterly_profit
WHERE net_income < 0
ORDER BY quarter_end;


-- Question 2: Which banks grew total assets and deposits fastest?

-- Growth from the end of 2015 to the end of 2025 (10 years), the latest year end where every bank has both balances.
-- The CTE puts each bank's two year-end balances side by side, then the growth is worked out from them.
WITH year_ends AS (
    SELECT
        bank_name,
        MAX(CASE WHEN quarter_end = '2015-12-31' THEN total_assets END)   AS assets_2015,
        MAX(CASE WHEN quarter_end = '2025-12-31' THEN total_assets END)   AS assets_2025,
        MAX(CASE WHEN quarter_end = '2015-12-31' THEN total_deposits END) AS deposits_2015,
        MAX(CASE WHEN quarter_end = '2025-12-31' THEN total_deposits END) AS deposits_2025
    FROM vw_asset_deposit_growth
    GROUP BY bank_name
)
SELECT
    bank_name,
    ROUND(assets_2015 / 1e9, 1)                                  AS assets_2015_bn,
    ROUND(assets_2025 / 1e9, 1)                                  AS assets_2025_bn,
    ROUND((assets_2025 / assets_2015 - 1) * 100, 1)              AS assets_growth_pct,
    ROUND(deposits_2015 / 1e9, 1)                                AS deposits_2015_bn,
    ROUND(deposits_2025 / 1e9, 1)                                AS deposits_2025_bn,
    ROUND((deposits_2025 / deposits_2015 - 1) * 100, 1)          AS deposits_growth_pct
FROM year_ends
ORDER BY assets_growth_pct DESC;


-- Question 3: How do the banks rank on ROA and ROE each year?

-- 3a. Each bank's average ROA and ROE, average rank, and years ranked first, best average ROA rank first.
SELECT
    bank_name,
    ROUND(AVG(roa_pct), 2)                                       AS average_roa_pct,
    ROUND(AVG(CAST(roa_rank AS float)), 2)                       AS average_roa_rank,
    SUM(CASE WHEN roa_rank = 1 THEN 1 ELSE 0 END)                AS years_first_roa,
    ROUND(AVG(roe_pct), 2)                                       AS average_roe_pct,
    ROUND(AVG(CAST(roe_rank AS float)), 2)                       AS average_roe_rank,
    SUM(CASE WHEN roe_rank = 1 THEN 1 ELSE 0 END)                AS years_first_roe
FROM vw_roa_roe_rank
GROUP BY bank_name
ORDER BY average_roa_rank;
-- CAST to float: the ranks are whole numbers, and AVG of whole numbers in SQL Server drops the decimals.

-- 3b. The leader on each measure every year.
SELECT
    calendar_year,
    MAX(CASE WHEN roa_rank = 1 THEN bank_name END)               AS roa_leader,
    MAX(CASE WHEN roe_rank = 1 THEN bank_name END)               AS roe_leader
FROM vw_roa_roe_rank
GROUP BY calendar_year
ORDER BY calendar_year;


-- Question 5: How have earnings per share changed year over year?

-- Each bank's EPS at both ends, years up and down, and median yearly change, highest median first.
-- PERCENTILE_CONT (the median) only works as a window function in SQL Server, so it is worked out per bank first.
WITH medians AS (
    SELECT DISTINCT
        bank_name,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY eps_change_pct) OVER (PARTITION BY bank_name) AS median_change_pct
    FROM vw_eps_yoy
)
SELECT
    e.bank_name,
    MAX(CASE WHEN e.calendar_year = 2015 THEN e.eps_diluted END) AS eps_2015,
    MAX(CASE WHEN e.calendar_year = 2025 THEN e.eps_diluted END) AS eps_2025,
    SUM(CASE WHEN e.eps_change_pct > 0 THEN 1 ELSE 0 END)        AS years_up,
    SUM(CASE WHEN e.eps_change_pct < 0 THEN 1 ELSE 0 END)        AS years_down,
    ROUND(m.median_change_pct, 2)                                AS median_change_pct
FROM vw_eps_yoy AS e
JOIN medians AS m ON m.bank_name = e.bank_name
GROUP BY e.bank_name, m.median_change_pct
ORDER BY median_change_pct DESC;


-- Question 6: How quickly does each bank file after a quarter ends?

-- 6a. Each bank's filings, median, fastest and slowest days to file, by form, fastest median first.
WITH medians AS (
    SELECT DISTINCT
        bank_name,
        form,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY days_to_file) OVER (PARTITION BY bank_name, form) AS median_days
    FROM vw_filing_speed
)
SELECT
    f.bank_name,
    f.form,
    COUNT(*)                                                     AS filings,
    m.median_days,
    MIN(f.days_to_file)                                          AS fastest_days,
    MAX(f.days_to_file)                                          AS slowest_days
FROM vw_filing_speed AS f
JOIN medians AS m ON m.bank_name = f.bank_name AND m.form = f.form
GROUP BY f.bank_name, f.form, m.median_days
ORDER BY f.form, m.median_days;

-- 6b. Filings past the deadline mark: 40 days for a 10-Q, 60 for a 10-K.
-- A deadline on a weekend or holiday moves to the next business day, so some of these are still on time.
SELECT
    bank_name,
    form,
    report_date,
    filing_date,
    days_to_file
FROM vw_filing_speed
WHERE days_to_file > CASE WHEN form = '10-K' THEN 60 ELSE 40 END
ORDER BY days_to_file DESC;


-- Question 9: What did each bank earn in the client's fiscal years 2025 and 2026 (July to June)?

-- Each bank's total per fiscal year, largest first. An incomplete year has no total (is_complete_year = 0).
SELECT
    bank_name,
    fiscal_year,
    ROUND(net_income / 1e9, 2)                                   AS net_income_bn,
    quarters_included,
    is_complete_year
FROM vw_fiscal_year_profit
ORDER BY fiscal_year, net_income_bn DESC;
