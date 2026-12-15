# Gold Layer Data Dictionary

Every column in the Gold layer ([`gold_erd.md`](gold_erd.md), [`gold_erd.png`](gold_erd.png)): what it means, its Gold type, whether it can be empty, and where it comes from in Silver (or the formula that makes it). `silverToGold.ipynb` builds the tables; row counts are from the 2026-12-14 runs.

- Amounts are in USD; the rules are in [`gold_erd.md`](gold_erd.md#transformation-rules-the-model-assumes).
- **Key:** `PK` primary key, `FK → table.column` foreign key, `UK` part of a unique key.
- **Source** is a Silver `table.column`, a reference file, another Gold table, or a formula.

## Lineage column (on every table)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| loaded_at | datetime | | No | When `silverToGold.ipynb` wrote the row (same value for the whole run) | Set at load time |

---

## `dim_bank`
**Grain:** one row per bank · **PK:** `cik` · **Source:** Silver `company` + `company_ticker` · **Rows:** 10

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK | No | SEC ID, the same key as Silver | `company.cik` |
| bank_name | varchar(50) | | No | Short display name for views and charts | Brief's bank list |
| legal_name | varchar(150) | | No | Name registered with the SEC | `company.name` |
| primary_ticker | varchar(10) | | Yes | Common stock ticker | `company_ticker.ticker` |

---

## `dim_date`
**Grain:** one row per calendar date · **PK:** `calendar_date` · **Source:** generated for 2014-01-01 to 2026-12-31; `fiscal_year` from Silver `calendar_day` · **Rows:** 4,748

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| calendar_date | date | PK | No | The date | Generated |
| calendar_year | smallint | | No | Calendar year | `calendar_date` |
| calendar_quarter | tinyint | | No | Calendar quarter 1–4 | `calendar_date` |
| quarter_label | varchar(7) | | No | Readable quarter | `calendar_year` + `calendar_quarter` |
| is_quarter_end | boolean | | No | Last day of a calendar quarter | `calendar_date` |
| fiscal_year | smallint | | Yes | Client fiscal year (July–June, named for the year it ends). NULL on 2019-08-15, 2021-03-13 and 2025-06-02, which are missing from the client's file; none is a quarter end | `calendar_day.fiscal_year` |

---

## `dim_measure`
**Grain:** one row per business measure · **PK:** `measure_name` · **Source:** `reference/measure_tag_map.csv` (distinct measures) · **Rows:** 5

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| measure_name | varchar(30) | PK | No | `net_income`, `eps_diluted`, `total_assets`, `total_deposits`, `stockholders_equity` | CSV `measure` |
| label | varchar(60) | | No | Readable name | Project rule |
| unit | varchar(15) | | No | `USD` or `USD/shares` | CSV `unit` |
| is_additive | boolean | | No | Quarters add up to the year (used for the Q4 calculation). False for EPS and balances | Project rule |

---

## `lkp_form_type`
**Grain:** one row per SEC form code · **PK:** `form` · **Source:** Silver `form_type` · **Rows:** 135 (as Silver `form_type`)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| form | varchar(20) | PK | No | Form code | `form_type.form` |
| description | varchar(200) | | Yes | What the form is; NULL for codes not yet described in `reference/form_types.csv` (78 of 135 in the 2026-12-11 pull) | `form_type.description` |
| is_periodic_report | boolean | | No | True for 10-K, 10-Q, 10-K/A, 10-Q/A; the only forms Gold takes numbers from | `form_type.is_periodic_report` |

---

## `lkp_period_type`
**Grain:** one row per period type code · **PK:** `period_type` · **Source:** project rule · **Rows:** 3

So no analyst has to memorize what `Q`, `FY` and `I` mean in `fact_financial_value`.

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| period_type | varchar(2) | PK | No | `Q`, `FY` or `I` | Project rule |
| description | varchar(60) | | No | `3-month quarter`, `Full year`, `Balance on a date` | Project rule |
| length_rule | varchar(40) | | No | How the type is decided: `80-100 days`, `350-380 days`, `No start date` | Project rule |

---

## `fact_financial_value`
**Grain:** one clean value per bank, measure and period · **PK:** `cik` + `measure_name` + `period_type` + `period_end` · **Source:** Silver `fact` after the Gold rules · **Rows:** 2,652 (2,550 reported + 102 calculated Q4s)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → dim_bank | No | The bank | `fact.cik` |
| measure_name | varchar(30) | PK, FK → dim_measure | No | The measure | `fact.tag` → `measure_tag_map.csv` |
| period_type | varchar(2) | PK, FK → lkp_period_type | No | `Q` = 3-month quarter, `FY` = full year, `I` = balance on a date | Length of `period_end` − `period_start` |
| period_end | date | PK, FK → dim_date | No | End of the period, or the balance date | `fact.period_end` |
| period_start | date | | Yes | Start of the period; NULL for balances; 10-01 for a calculated Q4 | `fact.period_start` |
| value | decimal(28,6) | | No | The chosen value | `fact.value` (or the Q4 formula) |
| source_tag | varchar(255) | | No | Tag the value came from (for a calculated Q4, the full year's tag) | `fact.tag` |
| source_accession_number | varchar(20) | | Yes | Filing the value came from; NULL when calculated | `fact.accession_number` |
| source_filed_date | date | | Yes | When that filing was filed | `fact.filed_date` |
| is_calculated | boolean | | No | True for Q4 = FY − Q1 − Q2 − Q3 | Rule |
| times_reported | tinyint | | No | Periodic filings that reported this period; 0 for a calculated Q4 | Count of `fact` rows |
| was_restated | boolean | | No | Those filings disagreed on the value | Distinct `fact.value` > 1 |

---

## `fact_quarterly_financials`
**Grain:** one row per bank and quarter · **PK:** `cik` + `quarter_end` · **Source:** `fact_financial_value` (`Q` rows for profit, quarter-end `I` rows for balances), pivoted · **Rows:** 467 (2015-Q1 to 2026-Q3; Citigroup has 44 quarters, the others 47)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → dim_bank | No | The bank | `fact_financial_value.cik` |
| quarter_end | date | PK, FK → dim_date | No | Last day of the quarter | `period_end` |
| bank_name | varchar(50) | | No | Copied so views need no join | `dim_bank.bank_name` |
| quarter_label | varchar(7) | | No | Copied so views need no join | `dim_date.quarter_label` |
| net_income | decimal(28,2) | | Yes | Profit for the quarter (Q1, Q9) | `net_income`, `Q` |
| is_q4_calculated | boolean | | No | This quarter's net income was calculated | `is_calculated` |
| total_assets | decimal(28,2) | | Yes | Total assets at quarter end (Q2) | `total_assets`, `I` |
| total_deposits | decimal(28,2) | | Yes | Total deposits at quarter end (Q2) | `total_deposits`, `I` |
| stockholders_equity | decimal(28,2) | | Yes | Stockholders' equity at quarter end | `stockholders_equity`, `I` |
| assets_growth_yoy_pct | decimal(9,4) | | Yes | % change vs. the same quarter end a year earlier (Q2) | Formula |
| deposits_growth_yoy_pct | decimal(9,4) | | Yes | % change vs. the same quarter end a year earlier (Q2) | Formula |

---

## `fact_annual_metrics`
**Grain:** one row per bank and year · **PK:** `cik` + `calendar_year` · **Source:** `fact_financial_value` (`FY` values + year-end `I` values) · **Rows:** 110 (2015 to 2025)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → dim_bank | No | The bank | |
| calendar_year | smallint | PK | No | Year (all 10 banks' fiscal years end 12-31) | Year of `period_end` |
| bank_name | varchar(50) | | No | Copied | `dim_bank.bank_name` |
| net_income | decimal(28,2) | | Yes | Full-year profit | `net_income`, `FY` |
| avg_total_assets | decimal(28,2) | | Yes | (prior year-end + this year-end) ÷ 2 | Formula |
| avg_stockholders_equity | decimal(28,2) | | Yes | (prior year-end + this year-end) ÷ 2 | Formula |
| roa_pct | decimal(9,4) | | Yes | `net_income / avg_total_assets × 100` (Q3) | Formula |
| roe_pct | decimal(9,4) | | Yes | `net_income / avg_stockholders_equity × 100` (Q3) | Formula |
| roa_rank | tinyint | | Yes | Rank among the 10 banks that year, 1 = highest; ties share a rank (Q3) | Formula |
| roe_rank | tinyint | | Yes | As above for ROE (Q3) | Formula |
| eps_diluted | decimal(12,4) | | Yes | Full-year diluted EPS (Q5) | `eps_diluted`, `FY` |
| eps_change_pct | decimal(9,4) | | Yes | `(this − last) / |last| × 100` (Q5) | Formula |

---

## `fact_filing`
**Grain:** one row per periodic filing (10-K, 10-Q, 10-K/A, 10-Q/A) since 2015 · **PK:** `accession_number` · **Source:** Silver `filing` where `form_type.is_periodic_report` · **Rows:** 474 (10-K 110, 10-Q 360, 10-K/A 2, 10-Q/A 2)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| accession_number | varchar(20) | PK | No | SEC filing ID, the same key as Silver | `filing.accession_number` |
| cik | varchar(10) | FK → dim_bank | No | The bank | `filing.cik` |
| form | varchar(20) | FK → lkp_form_type | No | Form | `filing.form` |
| report_date | date | FK → dim_date | No | Period end the filing covers | `filing.report_date` |
| filing_date | date | FK → dim_date | No | Date filed | `filing.filing_date` |
| bank_name | varchar(50) | | No | Copied | `dim_bank.bank_name` |
| days_to_file | smallint | | No | `filing_date − report_date` in calendar days (Q6) | Formula |

---

## `agg_fiscal_year_income`
**Grain:** one row per bank and client fiscal year · **PK:** `cik` + `fiscal_year` · **Source:** `fact_quarterly_financials` joined to `dim_date` on `quarter_end` · **Rows:** 20 (FY2025, FY2026)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → dim_bank | No | The bank | |
| fiscal_year | smallint | PK | No | Client fiscal year (July–June) | `dim_date.fiscal_year` of the quarter end |
| bank_name | varchar(50) | | No | Copied | `dim_bank.bank_name` |
| net_income | decimal(28,2) | | Yes | Sum of the four quarters ending in the fiscal year; NULL if fewer than 4 were found (Q9) | Formula |
| quarters_included | tinyint | | No | Quarters found; 4 for a complete year | `COUNT` |
| includes_calculated_q4 | boolean | | No | One of the quarters is a calculated Q4 | `is_q4_calculated` |

---

# Business Questions and Open Items

This section ties the Gold tables to the client's questions and records what the data check found and what's still open. The findings come from exploring the raw Bronze data (`explore.ipynb`, pull `2026-12-02T163238`), 2015 onward, for the tags in `reference/measure_tag_map.csv`. They shaped the design; they are not Gold output.

## How the tables answer each question

The brief requires at least 4 questions; Gold answers 6.

| Q | Question | Gold table | View (planned `sql/views.sql`) |
|---|---|---|---|
| 1 | What was each bank's profit in every quarter of the last 5 years? | `fact_quarterly_financials` | `vw_quarterly_profit` |
| 2 | Which banks grew total assets and deposits fastest? | `fact_quarterly_financials` | `vw_asset_deposit_growth` |
| 3 | How do the banks rank on ROA and ROE each year? | `fact_annual_metrics` | `vw_roa_roe_rank` |
| 5 | How have earnings per share changed year over year? | `fact_annual_metrics` | `vw_eps_yoy` |
| 6 | How quickly does each bank file after a quarter ends? | `fact_filing` | `vw_filing_speed` |
| 9 | What did each bank earn in client FY2025 and FY2026? | `agg_fiscal_year_income` | `vw_fiscal_year_profit` |

Every question is one `SELECT` from one Gold table, with no join.

**Not planned:** questions 4 (revenue), 7 (filing counts by form) and 8 (interest cost as a share of revenue). They are optional, and 4 and 8 depend on a per-bank revenue mapping that has no tag for Truist. They could be added later from Silver: two measures and two columns for 4 and 8, and a count over Silver `filing` for 7.

## What the data check found

| Finding | Evidence | Response (and result in Gold) |
|---|---|---|
| **PNC reports profit under `ProfitLoss`** (Silver's open items only listed Truist) | PNC `NetIncomeLoss`: 4 three-month quarters since 2015; `ProfitLoss`: all 36 Q1–Q3 quarters (no bank but three reports Q4 as a three-month value) | Bank rows for PNC and Truist in the tag map; a spot-check against the 10-K is still open |
| Truist equity uses a different tag | `StockholdersEquity`: 5 quarter-ends; `StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest`: 47 | Truist row in the tag map |
| Truist deposits have gaps | `Deposits`: 26 of 47 quarter-ends | Left NULL: 21 quarters of `total_deposits` and `deposits_growth_yoy_pct` are NULL, logged as a warning on every run |
| Q4 is rarely reported | 3-month periods ending 12-31: only Citigroup (2015–21), Morgan Stanley (2015–20), Capital One (2015–16) | Q4 is calculated: 102 calculated, 18 reported directly (2014 onward), 0 that couldn't be calculated; the quality check confirms Q1 + Q2 + Q3 + Q4 = full year for all 102 |
| Repeats are common and sometimes disagree | 3,572 of 4,783 bank + tag + period combinations reported more than once; 336 with different values | "Most recently filed" rule; in Gold, 5,951 reports became 2,550 periods: 1,660 reported more than once, 147 restated (`times_reported`, `was_restated`) |
| No quarter is reported only as year-to-date | Every bank has a 3-month profit value for every Q2 and Q3 from 2015 to 2026; the only gaps are Citigroup's 2026 Q2 and Q3, which aren't in companyfacts at all | Year-to-date values are dropped (992 rows of other period lengths, mostly year-to-date), not used to work out quarters |
| **Non-periodic forms repeat numbers, rounded** | In the raw data, JPMorgan's 2023 net income is `49,552,000,000` in three 10-Ks and `49,600,000,000` in a 2026 DEF 14A. Tag-map tags 2015+: 228 facts from 8-K, 5 from DEF 14A | Gold reads only 10-K, 10-Q and amendments (302 other rows dropped) |
| Citigroup 2026 Q1–Q3 missing | 44 of 47 quarter-ends | Left out: Citigroup has 44 quarters in `fact_quarterly_financials`; its FY2026 has `quarters_included` = 2 and a NULL `net_income` |
| Client fiscal year is July–June | Business calendar: every fiscal year runs 07-01 to 06-30 once the 2017 error is fixed (fixed in Silver) | `dim_date.fiscal_year`; FY2025 = quarters ending 2024-09-30 to 2025-06-30 |

## Open items

1. **Spot-check the `verify` tags** in `measure_tag_map.csv` against the 10-Ks: PNC and Truist `ProfitLoss`, Truist equity.
2. **Truist deposits gap** (26 of 47 quarter-ends): NULL in Gold; the tag could still be investigated.
3. ~~**Older filings.**~~ Resolved: Silver reads the older filing files, so `fact_filing` has every periodic filing since 2015 (474).
