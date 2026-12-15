# Gold Layer Data Model

The Gold layer turns the normalized Silver tables into a **star schema** shaped around the client's questions. Dimensions describe (which bank, which date, which measure, which form); fact tables hold the numbers, already filtered, de-duplicated and calculated, so I can answer each question with one `SELECT` from one table.

- Editable source: [`gold_erd.dbml`](gold_erd.dbml) (paste into dbdiagram.io)
- Image: [`gold_erd.png`](gold_erd.png) (exported from dbdiagram.io)
- Column-level detail: [`gold_data_dictionary.md`](gold_data_dictionary.md)
- Model it is built from: [`../silver/silver_erd.md`](../silver/silver_erd.md)
- Tag choices per bank: [`reference/measure_tag_map.csv`](../../../reference/measure_tag_map.csv)

**Questions it answers:** 1, 2, 3, 5, 6 and 9 (the brief requires at least 4). Questions 4, 7 and 8 are left out; see [What is left out](#what-is-left-out).

`silverToGold.ipynb` builds it from the Silver files and writes one Parquet file per table to `data/gold/`. Row counts below are from the runs on 2026-12-14 (`2026-12-14T212416` and `2026-12-14T212440`, identical), printed by the notebook and logged in `logs/transformation_log.csv`. The design checks come from exploring the raw Bronze data (`explore.ipynb`, pull `2026-12-02T163238`). Before the build, `fact_financial_value` was estimated at about 2,280 rows by arithmetic; the real 2,652 is higher mainly because quarterly EPS values are kept too (405 rows).

## Diagram

![Gold layer ERD](gold_erd.png)

## Tables

| Table | One row is one... | Primary key | Rows | Source |
|---|---|---|---|---|
| `dim_bank` | bank | `cik` | 10 | Silver `company` + `company_ticker` |
| `dim_date` | calendar date | `calendar_date` | 4,748 | Generated for 2014-01-01 to 2026-12-31; `fiscal_year` from Silver `calendar_day` |
| `dim_measure` | business measure | `measure_name` | 5 | `reference/measure_tag_map.csv` |
| `lkp_form_type` | SEC form code | `form` | 135 | Silver `form_type` |
| `lkp_period_type` | period type code (`Q`, `FY`, `I`) | `period_type` | 3 | Project rule (the period-length rule below) |
| `fact_financial_value` | clean value for one bank, measure and period | `cik` + `measure_name` + `period_type` + `period_end` | 2,652 | Silver `fact`, after the Gold rules below |
| `fact_quarterly_financials` | bank + quarter | `cik` + `quarter_end` | 467 | `fact_financial_value` (`Q` and quarter-end `I` rows), pivoted |
| `fact_annual_metrics` | bank + year | `cik` + `calendar_year` | 110 | `fact_financial_value` (`FY` and year-end `I` rows) |
| `fact_filing` | periodic filing (10-K, 10-Q, amendments) | `accession_number` | 474 | Silver `filing` |
| `agg_fiscal_year_income` | bank + client fiscal year | `cik` + `fiscal_year` | 20 | `fact_quarterly_financials` + `dim_date.fiscal_year` |

## Relationships

| Relationship | Joined on | Cardinality |
|---|---|---|
| A bank has many rows in every fact table | `cik` | 1 : many |
| A measure has many values | `measure_name` | 1 : many |
| A date is the end of many values and quarters | `calendar_date` = `period_end`, `quarter_end` | 1 : many |
| A date is the report date and the filing date of many filings | `calendar_date` = `report_date`, `filing_date` | 1 : many each |
| A form type classifies many filings | `form` | 1 : many |
| A period type classifies many values | `period_type` | 1 : many |

**There is no many-to-many**, as in Silver. `fact_annual_metrics` and `agg_fiscal_year_income` are keyed on a year rather than a date, so they join to `dim_bank` only.

## Why this model

**Why the same keys as Silver.** Silver uses the SEC's own keys (`cik`, `accession_number`), and Gold keeps them instead of adding surrogate keys. With only 10 banks and 2,652 values there is no size reason for integer keys, and every Gold row can be joined straight back to Silver and the SEC without a lookup. Dates are joined as real dates (`calendar_date`), the same way Silver's `calendar_day` is keyed. `dim_measure` uses its readable name (`net_income`) as its key, so fact rows explain themselves.

**Why one long table first (`fact_financial_value`).** All the hard rules (keeping only periodic reports, picking one of several repeated reports, calculating Q4, choosing each bank's tag) are applied **once**, to one table with one row per bank, measure and period. The answer tables are then simple pivots and ratios over it. Every value keeps the tag and filing it came from (`source_tag`, `source_accession_number`) and is flagged if it was calculated or restated, so any number can be traced and spot-checked. This plays the role Silver's `fact` plays: one row per number, everything else built from it.

**Why one quarterly table.** Profit (a 3-month amount) and assets, deposits and equity (balances on the quarter-end date) share the same grain, bank + quarter. One wide table answers questions 1 and 2 and feeds question 9.

**Why `bank_name` and `quarter_label` are copied onto fact rows.** Most questions then need no join at all. Gold is rebuilt from Silver on every run, so the copies can't drift from `dim_bank` and `dim_date`.

**Why a measure dimension.** A *measure* is the business idea (net income); a *tag* is the name a bank used in its filing (`NetIncomeLoss`, `ProfitLoss`). Banks differ, so the tag choice is data, not code: `reference/measure_tag_map.csv` is reviewable in Git and is read when Gold is built, the same way `reference/form_types.csv` feeds Silver's `form_type`. The tag actually used is kept on every value as `source_tag`.

**Why `dim_date` comes from the business calendar.** The client's fiscal year runs July to June, so only its calendar can say which fiscal year a quarter belongs to. `dim_date` is generated for every day in scope and takes `fiscal_year` from Silver `calendar_day`. Question 9 is then: quarterly profit → `dim_date.fiscal_year` → sum the four quarters. Generating the dates (rather than copying `calendar_day`) keeps every date present even on the 3 days missing from the client's file.

**Why `dim_date` starts in 2014.** The 2015 rows need 2014 values: the 2014-12-31 balances for 2015 average assets and equity, 2014 quarter-ends for 2015 year-over-year growth, and 2014 EPS for the 2015 EPS change. `fact_financial_value` keeps 2014 for these comparisons; the answer tables start in 2015.

**Why `fact_filing` only holds periodic reports.** Question 6 is about 10-K and 10-Q timing. The other 567,000+ filings (mostly `424B2` bond paperwork) answer no chosen question.

## What is left out

**Rule:** Gold keeps only what a chosen question needs. Everything else stays in Silver, where it can be added later without touching Bronze.

| Silver data | Plan | Reason |
|---|---|---|
| Tags not in `measure_tag_map.csv` (all but the 7 mapped tags) | Drop | The chosen questions need 5 measures |
| Revenue and interest expense (questions 4 and 8) | Leave out | Optional questions. Revenue tags differ by bank and Truist has none; the draft map rows stay in `measure_tag_map.csv` for a later extension |
| Filing counts by form (question 7) | Leave out | Optional question; Silver `filing` + `form_type` can answer it directly |
| Facts ending before 2014-01-01 | Drop | Scope from the brief is 2015 on; 2014 is kept only for comparisons |
| Facts from forms other than 10-K, 10-Q, 10-K/A, 10-Q/A (8-K, DEF 14A, ...) | Drop | They repeat periodic numbers, sometimes rounded: in the raw data, JPMorgan's 2023 net income is `49,552,000,000` in its 10-Ks but `49,600,000,000` in a 2026 proxy statement (DEF 14A), which "latest filed" would otherwise pick |
| 6- and 9-month year-to-date values | Drop | Mixing them with 3-month values is the main trap in 10-Q data. Every bank reports a 3-month value for every Q2 and Q3 since 2015, so none is needed to fill a gap |
| Units other than `USD` and `USD/shares` | Drop | The 5 measures use only these |
| Repeated reports of the same period | Keep one (see rules) | Count kept as `times_reported`; disagreement as `was_restated` |
| `company` address, phone, EIN, SIC, state, filer category | Drop | No question uses them |
| `company_ticker` other than the main common stock ticker | Drop | `primary_ticker` is enough for labels |
| `filing` columns other than form and dates | Drop | Not needed for question 6 |
| `concept` labels and descriptions | Drop | `dim_measure.label` replaces them |
| `calendar_day` columns other than `fiscal_year` | Not used | Only question 9 needs the calendar, and only the fiscal year |

## Transformation rules the model assumes

These are the rules `silverToGold.ipynb` applies so the data fits this model.

| Rule | Why |
|---|---|
| Tags chosen per bank from `measure_tag_map.csv`: a bank's own rows override the all-bank rows (each of the five measures has one tag per bank, so the map's `priority` column isn't needed) | PNC and Truist report profit as `ProfitLoss`; Truist reports equity under a longer tag |
| Only facts from 10-K, 10-Q, 10-K/A, 10-Q/A (`lkp_form_type.is_periodic_report`) | 8-Ks and proxy statements repeat numbers, sometimes rounded |
| Period type by length: **Q** = 80–100 days, **FY** = 350–380 days, **I** = no start date | Keeps 3-month, year-to-date and full-year values apart |
| The period type must suit the measure: balances are **I**; net income and EPS are **Q** or **FY** | A profit with no start date can't be placed in a quarter |
| Every period ends on a calendar quarter end (03-31, 06-30, 09-30, 12-31) | Every value then has a quarter to belong to |
| One value per bank + measure + period type + period end: the **most recently filed**; ties → 10-K over 10-Q, then highest accession number | Uses restatements (the bank's current view of its history). In the raw data, 336 of 3,572 repeated periods disagree, so the choice matters; restated rows are flagged |
| Q4 = FY − Q1 − Q2 − Q3 when no 3-month Q4 was reported and all four inputs exist; additive measures only (net income, not EPS or balances) | Only Citigroup (2015–21), Morgan Stanley (2015–20) and Capital One (2015–16) ever report Q4. |
| Missing stays missing (NULL), never zero | Citigroup 2026 Q1–Q3 aren't in companyfacts; a zero would read as a real result |
| Any ratio or growth with a NULL or zero denominator is NULL | No divide-by-zero, no infinite growth |
| Impossible values are excluded and each one logged: a balance ≤ 0, diluted EPS outside −100 to 100, or a dollar amount of 10 trillion or more | Silver keeps filer errors as reported; Gold shouldn't chart them |
| ROA / ROE use the average of prior and current year-end assets / equity | Standard definition; less distorted by one year-end balance |
| EPS change = (this year − last year) ÷ \|last year\| | Correct sign when the prior year was a loss |
| Year-over-year growth joins to the quarter end one year earlier, not the row above | A missing quarter gives NULL instead of comparing the wrong quarters |
| Days to file = `filing_date` − `report_date` | Question 6 definition |
| Fiscal-year profit = sum of the 4 quarters whose `quarter_end` falls in the fiscal year; NULL if fewer than 4 | A partial year must not look like a low year |
| Every table replaced on each run | Idempotent, like Silver |

Every table also gets a lineage column, `loaded_at` (when Gold wrote it), as in Silver.

## Business questions, findings and open items

How each table answers the client's questions, what the data check found, and open items are in the data dictionary:
[`gold_data_dictionary.md` → Business Questions and Open Items](gold_data_dictionary.md#business-questions-and-open-items).
