-- Question 1: What was each bank's profit in every quarter of the last 5 years?
-- The 20 most recent quarters in the data (5 years back from the latest quarter end).
CREATE OR ALTER VIEW vw_quarterly_profit AS
SELECT
    bank_name,
    quarter_label,
    quarter_end,
    net_income,
    is_q4_calculated
FROM fact_quarterly_financials
WHERE quarter_end > DATEADD(YEAR, -5, (SELECT MAX(quarter_end) FROM fact_quarterly_financials));
GO


-- Question 2: Which banks grew total assets and deposits fastest?
-- Growth compares each quarter end with the same quarter end a year earlier.
CREATE OR ALTER VIEW vw_asset_deposit_growth AS
SELECT
    bank_name,
    quarter_label,
    quarter_end,
    total_assets,
    total_deposits,                        -- NULL for 21 Truist quarters (not in the SEC data)
    assets_growth_yoy_pct,
    deposits_growth_yoy_pct
FROM fact_quarterly_financials;
GO


-- Question 3: How do the banks rank on return on assets (ROA) and return on equity (ROE) each year?
-- Rank 1 = highest that year. ROA and ROE use the average of the prior and current year-end balances.
CREATE OR ALTER VIEW vw_roa_roe_rank AS
SELECT
    bank_name,
    calendar_year,
    net_income,
    avg_total_assets,
    roa_pct,
    roa_rank,
    avg_stockholders_equity,
    roe_pct,
    roe_rank
FROM fact_annual_metrics;
GO


-- Question 5: How have earnings per share changed year over year?
CREATE OR ALTER VIEW vw_eps_yoy AS
SELECT
    bank_name,
    calendar_year,
    eps_diluted,
    eps_change_pct                         -- (this year - last year) / |last year| x 100
FROM fact_annual_metrics;
GO


-- Question 6: How quickly does each bank file after a quarter ends?
-- Original 10-K and 10-Q filings only. Amendments are filed months later to correct a report.
-- The form's readable name comes from the lkp_form_type lookup.
CREATE OR ALTER VIEW vw_filing_speed AS
SELECT
    f.bank_name,
    f.form,
    t.description AS form_description,
    f.report_date,
    YEAR(f.report_date) AS report_year,
    f.filing_date,
    f.days_to_file
FROM fact_filing AS f
JOIN lkp_form_type AS t ON t.form = f.form
WHERE f.form IN ('10-K', '10-Q');
GO


-- Question 9: What did each bank earn in the client's fiscal years 2025 and 2026 (July to June)?
-- net_income is NULL when fewer than 4 quarters were found, so an incomplete year never shows as a low total.
CREATE OR ALTER VIEW vw_fiscal_year_profit AS
SELECT
    bank_name,
    fiscal_year,
    net_income,
    quarters_included,
    CAST(CASE WHEN quarters_included = 4 THEN 1 ELSE 0 END AS bit) AS is_complete_year,
    includes_calculated_q4
FROM agg_fiscal_year_income;
GO
