# Solution Design Document: Big Bank Financials Pipeline (SEC EDGAR)

| | |
|---|---|
| Client | A stock research team that compares the ten largest U.S. banks and today copies numbers out of PDF reports by hand |
| Goal | Pull the banks' reported financials from the SEC EDGAR API, clean and model them through Bronze → Silver → Gold, load Gold into SQL Server, and answer the client's questions with SQL views, SQL analysis and Python charts |
| Version | 1.0, submitted for approval 2026-12-10 |
| Status | Bronze ingestion working (latest complete pull 2026-12-11); Silver built (`bronzeToSilver.ipynb`, 7 tables); Gold built (`silverToGold.ipynb`, 10 tables); SQL Server loaded (`goldToSQL.ipynb`: 10 tables, 6 views from `sql/views.sql`); answers built (`sql/analysis.sql`, 9 queries; `analytics.ipynb`, a chart and a written answer per question) |

**Detailed design documents** (this SDD summarizes them):

| Document | Contents |
|---|---|
| [Architecture](architecture/) | Pipeline diagram and the design decisions behind it |
| [Silver ERD](ERD/silver/silver_erd.md) and [data dictionary](ERD/silver/silver_data_dictionary.md) | Silver tables, keys, cleaning rules, every column, data problems, numerical summary |
| [Gold ERD](ERD/gold/gold_erd.md) and [data dictionary](ERD/gold/gold_data_dictionary.md) | Gold tables, transformation rules, every column with its source or formula, findings from exploring the raw data |
| [Tag map](../reference/measure_tag_map.csv) | Which SEC tag feeds each measure, per bank |
| [Project brief](08_sec_edgar_bank_financials.md) | The client, the API, the suggested scope and the nine questions |

---

# 1. Data Summary

## 1.1 Sources and endpoints

| Source | What it gives | Used for |
|---|---|---|
| SEC EDGAR `companyfacts` | Every tagged number a company has reported (profit, assets, deposits, EPS, ...) | Questions 1, 2, 3, 5, 9 |
| SEC EDGAR `submissions` | Company profile and the list of its filings | Bank names and tickers; question 6 |
| SEC EDGAR older filing files (`filings.files`) | The filings that don't fit in `submissions`' recent list | Question 6 history; linking older facts to their filing |
| Client business calendar (CSV from HR / Finance Ops) | Client fiscal year (July to June), holidays, business days | Question 9 |
| SEC forms list (sec.gov/forms) | What each form code means | `form_type` lookup, entered by hand in `reference/form_types.csv` |

**The SEC EDGAR API**

| | |
|---|---|
| Base URL | `https://data.sec.gov` |
| Endpoints | `/api/xbrl/companyfacts/CIK##########.json` and `/submissions/CIK##########.json` (CIK padded to 10 digits); older filing files at `/submissions/<name>` |
| Sign-in | No key. Every request must send a `User-Agent` header with a name and email; without it the SEC returns `403 Forbidden`. `ingestion.ipynb` reads the value from `.env` (`SEC_USER_AGENT`); it is never typed in a notebook |
| Paging | None. One request returns one whole company. The only "paging" is `submissions`: `filings.recent` holds the latest year or 1,000 filings (whichever is more) and lists the older ones as extra files under `filings.files`, which `ingestion.ipynb` fetches one by one |
| Limits | 10 requests per second. `ingestion.ipynb` pauses 0.2 s between calls (5 per second) and retries a failed call after 2 s, 4 s and 8 s. It will also wait for the `Retry-After` header on `429`/`503`, and treat a `403` mid-run as a block and wait before retrying |

**The business calendar.** The client provided the calendar as a CSV export (`docs/business_calendar_from_hr.csv`, 2000-07-01 to 2028-06-30). It is treated like any other source: copied unchanged into Bronze with the same pull ID, then cleaned in Silver into `calendar_day`. The CSV is the only calendar source (there is no calendar API), so no key is needed.

## 1.2 What a raw response looks like

Both endpoints return deeply nested JSON, one file per bank.

**companyfacts:** a number sits five levels down, at `facts` → taxonomy → tag → `units` → unit:

```json
{"cik": 19617, "entityName": "JPMORGAN CHASE & CO",
 "facts": {"us-gaap": {"NetIncomeLoss": {
   "label": "Net Income (Loss) Attributable to Parent", "description": "...",
   "units": {"USD": [
     {"start": "2023-04-01", "end": "2023-06-30", "val": 14472000000,
      "accn": "0000019617-23-000432", "fy": 2023, "fp": "Q2", "form": "10-Q",
      "filed": "2023-08-03", "frame": "CY2023Q2"}]}}}}}
```

**submissions:** the profile is flat, but the filing list is stored as parallel columns, not rows: position *i* in each list describes the same filing.

```json
{"cik": "0000019617", "name": "JPMORGAN CHASE & CO", "tickers": ["JPM", "JPM-PC"], "exchanges": ["NYSE", "NYSE"],
 "filings": {"recent": {"accessionNumber": ["0001628280-26-069523", "..."],
                        "form": ["10-Q", "..."], "filingDate": ["2026-11-03", "..."],
                        "reportDate": ["2026-09-30", "..."]},
             "files": [{"name": "CIK0000019617-submissions-001.json", "filingCount": "..."}]}}
```

**Business calendar:** a 24-column CSV with one row per day (`calendar_date`, `fiscal_year`, `fiscal_quarter_name`, `is_business_day`, `holiday_name`, `business_day_index`, ...).

Raw excerpts are in [`ERD/silver/api_samples/`](ERD/silver/api_samples/).

## 1.3 Scope and volume

| | |
|---|---|
| Banks | The ten in the brief: JPMorgan Chase, Bank of America, Wells Fargo, Citigroup, Goldman Sachs, Morgan Stanley, U.S. Bancorp, PNC Financial, Truist Financial, Capital One |
| Dates | 2015 onward for the answers; 2014 kept only so the 2015 growth, average-balance and EPS-change figures have a prior year |
| Measures | 5: net income, diluted EPS, total assets, total deposits, stockholders' equity |
| API calls per pull | 20 main files (10 companyfacts + 10 submissions) + any older filing files |
| Size per pull | companyfacts ~88 MB, submissions ~24 MB for the 20 main files, measured on the three Bronze pulls so far (2026-11-30 to 2026-12-02; within 0.2 MB of each other), plus the older filing files (241 in the 2026-12-11 pull) |
| Records (2026-12-01 pull, explored) | 482,593 reported numbers (40,397 to 64,309 per bank, 652 to 1,050 tags per bank); 93,316 recent filings; 10,224 calendar days |
| Records in Silver (2026-12-11 pull) | 483,737 reported numbers; 568,878 filings (92,579 recent + 476,302 older, 1993-11-08 to 2026-12-11); 10,224 calendar days |
| Records in Gold (2026-12-14 runs) | 2,652 clean values (2,550 reported + 102 calculated Q4s); 467 bank-quarters; 110 bank-years; 474 periodic filings; 20 bank fiscal years |

Pulling the whole company file is the only option (no filtering by tag or date), so Bronze holds every tag; the scope is applied in Gold. A larger scope (more banks, earlier years, more measures) will be a change to settings and reference files, not code: the bank list and start date are settings, and measures will come from `reference/measure_tag_map.csv`.

## 1.4 Fields kept

Silver keeps a field if it is filled for at least 80% of rows **or** a question needs it, and drops fields that repeat another field. Full list and reasons: [Silver ERD → What was trimmed](ERD/silver/silver_erd.md#what-was-trimmed).

| Silver table | Fields kept |
|---|---|
| `company` | CIK, legal name, entity type, SIC code and description, filer category, fiscal year end, state, EIN, phone, insider flags, business address |
| `company_ticker` | CIK, ticker, exchange |
| `filing` | Accession number, CIK, form, filing date, report date (only 7% filled, but 100% for 10-K/10-Q and needed for question 6), acceptance time, act, file and film numbers, core type, size, XBRL flags, primary document |
| `concept` | Taxonomy, tag, label, description |
| `fact` | CIK, taxonomy, tag, unit, period start and end, accession number, value, fiscal year and period of the filing, form, filed date, frame |
| `calendar_day` | Date, fiscal year, fiscal quarter, fiscal quarter name, business day and holiday flags, holiday name, business day index (8 of 24 columns) |
| `form_type` | Form code, description (from `reference/form_types.csv`, made by hand), periodic-report flag |

Fields dropped, for example: `lei` (10% filled), `website` and `description` (0%), the mailing address (identical to the business address for all 10 banks), `formerNames` (data joins on CIK, which never changes).

## 1.5 Statistical summary (2026-12-01 pull, all 10 banks)

`value` by unit (99.7% of facts):

| Unit | Count | Min | Median | Max |
|---|---|---|---|---|
| USD | 439,065 | −2.95 trillion | 1.13 billion | 80.8 trillion |
| shares | 17,633 | −65 million | 430 million | 648 trillion *(filer error)* |
| USD/shares | 14,793 | −8.58 | 1.07 | 51.8 million *(filer error)* |
| pure (ratio) | 9,876 | −10.16 | 0.04 | 1.44 million |

Tags the questions use:

| Tag | Facts | Min | Median | Max |
|---|---|---|---|---|
| `NetIncomeLoss` | 2,143 | −27.7 billion | 4.31 billion | 58.5 billion |
| `Assets` | 1,642 | 0 *(filer error, 2008)* | 1.10 trillion | 5.09 trillion |
| `Deposits` | 1,457 | 27.6 billion | 413 billion | 2.78 trillion |
| `EarningsPerShareDiluted` | 2,584 | −8.58 | 1.91 | 59.45 |

Period length (`end` − `start`): 217,082 point-in-time values (balances), 97,132 up to about three months, 40,808 six-month and 41,161 nine-month year-to-date, 86,381 one-year. `period_end` runs from 2006-11-30 to 2026-12-01; 67% of facts end in 2015 or later. 44,467 values are negative (losses) and 15,675 are zero; both are valid.

Days from period end to filing (108 recent 10-K/10-Q filings): 10-Q 27 to 40 days (median 33); 10-K 44 to 59 days (median 54).

More detail: [Silver data dictionary → Numerical fields summary](ERD/silver/silver_data_dictionary.md#numerical-fields-summary).

## 1.6 Data cleaning methodology

### Errors

| Kind | Handling |
|---|---|
| Failed API calls | Retried with waits (1.1). Today a call that still fails is reported and the run moves on. Next, after the last retry the file will be marked `failed` in the pull's manifest and the pull marked `incomplete`. Silver reads only `complete` pulls, so half a pull is never used as if it were whole |
| Half-written files | Each file is written as `.tmp` and renamed when complete, so a crash can't leave a file that looks finished. Silver writes all 7 `.tmp` files before renaming any, so it never holds a mix of old and new tables |
| Values that fail to convert (dates, numbers, booleans) | Silver stops the run, logs the error and writes nothing: a value that doesn't convert means the source format changed, so it is never quietly turned into NULL |
| Filer errors in the SEC data (e.g. 648 trillion shares, `Assets` = 0) | Kept exactly as reported in Silver and flagged in the log by a sanity range per tag; Gold excludes impossible values and logs each one (none among the 2014+ values of the five measures). Silver is meant to be the faithful copy of the source, so it never invents a "corrected" number |
| Errors in the client's calendar | Fixed in Silver, because each one has a single correct answer readable from the file itself |

### Nulls

- Empty strings become NULL (529,750 of 568,878 filings have `reportDate` = `""`); `fy` = 0 becomes NULL (997 facts).
- A missing `period_start` is meaningful (a balance on a date), so it stays NULL.
- In Gold, missing stays missing: a quarter that wasn't reported is NULL or absent, never zero (Citigroup's 2026 Q1–Q3 are absent from companyfacts; Truist's deposits are NULL for 21 quarters). A ratio or growth rate with a NULL or zero denominator is NULL. A client fiscal year with fewer than four quarters will get a NULL total, so a partial year never looks like a low one.

### Duplicates

| Kind | Handling |
|---|---|
| Same record in several Bronze pulls | Silver keeps one copy per primary key, from the newest pull. Lists replaced as a whole (a bank's tickers, the HR calendar) take the newest pull's whole list, so a delisted ticker doesn't linger |
| Same filing listed under two banks | 3 Schedule 13G filings (2002–2004) appear under both JPMorgan and Capital One. Silver keeps the filer's row (the CIK at the start of the accession number) and logs the other |
| Same period reported in several filings (last year's profit repeated for comparison) | Silver keeps every repeat (each belongs to a different filing). Gold keeps **one** per bank, measure, period type and period end: the most recently filed, from 10-K/10-Q/amendments only; ties go to the 10-K, then the highest accession number. In the raw data, 336 of 3,572 repeated periods disagree, so restated values are flagged (`was_restated`) and the count kept (`times_reported`). In Gold: 5,951 reports → 2,550 periods, 147 restated |
| Exact duplicate rows in the calendar | Removed (4 days) |

### Outliers

Each unit's values were sorted and the extremes checked. Real extremes (80.8 trillion in derivative notional amounts, negative EPS in 2008–2009) are kept. Filer errors are listed in [Outliers and errors](ERD/silver/silver_data_dictionary.md#outliers-and-errors); none affects the questions as scoped (the tags aren't used or the dates are before 2014), and the sanity ranges will exclude any that would.

### Business calendar problems

The calendar is a hand-maintained spreadsheet export with 13 problems, all fixed in Silver and logged: a byte-order mark, a column name with a trailing space, 4 non-data rows (blank rows, a repeated header, a "Last updated" footer), extra spaces, mixed date formats, 4 duplicate days, 3 missing days (logged, not invented; none is a quarter end), 7 days with the wrong fiscal year (taken instead from `fiscal_quarter_name`, which is right on every row), 2 blank quarters, booleans written 10 ways, thousands separators, one `business_day_index` typo, and one holiday marked as a business day. 10,232 rows in the file → 10,224 clean days. Full list: [Calendar data problems](ERD/silver/silver_data_dictionary.md#calendar-data-problems).

### Silver quality standards

`bronzeToSilver.ipynb` checks every table before writing any of them. If a hard check fails, nothing is written, the failure is logged and the run is marked failed; the Silver files from the last good run stay as they were. All hard checks pass on the 2026-12-11 pull. Report-only findings (form codes without a description, values outside a sanity range) are logged as warnings.

| Standard | Check |
|---|---|
| One row per thing | Primary key unique in every table (fact: the 7-column natural key) |
| Required values present | Columns marked not-null have no nulls |
| Keys match | CIK is 10-digit text everywhere; every `cik` exists in `company`; every `form` exists in `form_type`; every fact's tag exists in `concept` and its filing in `filing` |
| Types right | Dates are dates, booleans are booleans, numbers are numbers; zero conversion failures in required columns |
| Nothing lost silently | Rows in → rows out logged for every step; every dropped row has a logged reason |
| Question 6 data complete | Every 10-K and 10-Q has a report date (1,249 of 1,249) |
| Calendar consistent | Dates unique; fiscal year = calendar year + 1 for July–December and = calendar year for January–June; every quarter end from 2015 to 2026 present |
| Faithful | Values, units and repeated reports kept as the SEC published them |

## 1.7 Combining with other sources

The two SEC endpoints are combined with each other: `submissions` gives the bank names and filings, `companyfacts` gives the numbers, joined on CIK (padded to 10 digits, because companyfacts stores it as a number) and on accession number. Three more sources are needed:

| Source | Why | Question |
|---|---|---|
| Business calendar | Only the client's calendar says which July-to-June fiscal year a quarter belongs to | 9 |
| Older SEC filing files | `filings.recent` covers only about a year for the six largest banks, so filing-speed history needs the older files | 6 |
| SEC forms list | Form codes (`10-Q`, `424B2`) have no description anywhere in the data | lookup for 6 |

## 1.8 How the business calendar joins to the data

| | |
|---|---|
| SEC date matched | The quarter-end date of each quarterly profit value: `period_end` in Silver `fact` → `quarter_end` in Gold `fact_quarterly_financials` |
| Calendar field matched | `calendar_date` (Silver `calendar_day`, to be carried into Gold `dim_date`) |
| Calendar field used | `fiscal_year` (client fiscal year, July to June, named for the year it ends) |
| Result | FY2025 = quarters ending 2024-09-30, 2024-12-31, 2025-03-31, 2025-06-30. FY2026 = quarters ending 2025-09-30 to 2026-06-30 |

Gold's `dim_date` is generated for every day from 2014-01-01 to 2026-12-31 (4,748 days) and takes `fiscal_year` from `calendar_day`, so the 3 days missing from the client's file still exist as dates (with a NULL fiscal year). The other calendar fields (holidays, business days) are kept in Silver but are not needed by the chosen questions.

---

# 2. Proposed Solution

## 2.1 Architecture

![Architecture diagram](architecture/architecture.png)

| Step | Notebook / script | Reads | Writes |
|---|---|---|---|
| 1 | `ingestion.ipynb` (built: logging, manifest, resume, older filings, calendar copy; first full run pending) | SEC EDGAR API; business calendar CSV | `data/bronze/` (raw files, one folder per pull) + a manifest per pull |
| 2 | `bronzeToSilver.ipynb` (built) | Every complete Bronze pull; `reference/form_types.csv` | `data/silver/<table>.parquet` |
| 3 | `silverToGold.ipynb` (built) | Silver; `reference/measure_tag_map.csv` | `data/gold/<table>.parquet` |
| 4 | `goldToSQL.ipynb` (built) | Gold files; `sql/views.sql` | SQL Server database `BankFinancials`: tables, lookups, views |
| 5 | `sql/analysis.sql` (written) | Views | The answers, in SQL |
| 5 | `analytics.ipynb` (built) | Views only (never the Gold files) | Charts and written interpretation |
| all | every notebook | | `logs/transformation_log.csv` (appended, never cleared) |

The notebooks are run by hand, in order. Each one reads one layer and writes the next, so each stage can be run and checked on its own. Shared code (settings and the log helper) lives in one small module, `pipeline_utils.py`, imported by every notebook. More: [Architecture → Design decisions](architecture/README.md#design-decisions-the-diagram-shows).

## 2.2 Silver layer model

![Silver ERD](ERD/silver/silver_erd.png)

| Table | One row per | Primary key | Rows (2026-12-11 pull) |
|---|---|---|---|
| `company` | bank | `cik` | 10 |
| `company_ticker` | ticker listing | `cik` + `ticker` | 70 |
| `form_type` | SEC form code (lookup) | `form` | 135 (57 described) |
| `filing` | filing sent to the SEC | `accession_number` | 568,878 |
| `concept` | metric (XBRL tag) | `taxonomy` + `tag` | 2,934 |
| `fact` | reported number | `fact_id` (unique on 7 columns) | 483,737 |
| `calendar_day` | calendar date | `calendar_date` | 10,224 |

**Why this model.** The rule: *if one company can have many of something, it gets its own table.* Filings, tickers, metrics and reported numbers all repeat inside one company's JSON, so each gets a table; single values stay as columns on `company`. `concept` holds each tag's label and description once instead of on 480,000 facts. Keys are the SEC's own (`cik`, `accession_number`). A fact's natural key needs seven columns and includes the sometimes-NULL `period_start`, so `fact` has a surrogate `fact_id` with the seven columns as a unique constraint. There is no many-to-many: a number repeated in a later filing is a separate fact belonging to that filing. Silver keeps every tag and every date, so it can support questions beyond this brief. `calendar_day` is a separate source that links to the SEC data only by date. Full reasoning: [Silver ERD](ERD/silver/silver_erd.md).

## 2.3 Gold layer model

![Gold ERD](ERD/gold/gold_erd.png)

**Why this model.** Gold is a star schema built for reading: dimensions describe (which bank, date, measure, form), fact tables hold numbers that are already filtered, de-duplicated and calculated. It keeps Silver's keys (`cik`, `accession_number`, real dates) rather than adding surrogate keys, so any Gold row can be traced straight back to Silver. All the hard rules are applied once, in one long table (`fact_financial_value`, one clean value per bank, measure and period, each with the tag and filing it came from); the answer tables are pivots and ratios over it. Full reasoning: [Gold ERD](ERD/gold/gold_erd.md).

## 2.4 Gold tables, views and the questions they answer

**Tables**

| Table | One row per | Denormalized how | Question |
|---|---|---|---|
| `dim_bank` | bank | Short display name and main ticker added | all |
| `dim_date` | calendar date, 2014–2026 | Year, quarter, quarter label, quarter-end flag, client fiscal year on every date | 9 |
| `dim_measure` | measure (5) | Readable label, unit, additive flag | lookup |
| `lkp_form_type` | SEC form code | Description and periodic-report flag | lookup |
| `lkp_period_type` | period type code (`Q`, `FY`, `I`) | Description and length rule | lookup |
| `fact_financial_value` | bank + measure + period | Every chosen value with its source tag, source filing, calculated and restated flags | source for the tables below |
| `fact_quarterly_financials` | bank + quarter | Profit and quarter-end balances pivoted into columns; year-over-year growth computed; bank name and quarter label copied in | 1, 2 (and feeds 9) |
| `fact_annual_metrics` | bank + year | Full-year profit, average assets and equity, ROA, ROE and their ranks, EPS and its change, all on one row | 3, 5 |
| `fact_filing` | periodic filing (10-K, 10-Q, amendments) | Bank name copied; days to file computed | 6 |
| `agg_fiscal_year_income` | bank + client fiscal year | Four quarters summed by the client's fiscal year; count of quarters found | 9 |

Bank names and quarter labels are copied onto the fact tables so each question is one `SELECT` from one table with no join. Gold is rebuilt from Silver on every run, so the copies can't drift.

**Key Gold rules** (full list: [Gold ERD → Transformation rules](ERD/gold/gold_erd.md#transformation-rules-the-model-assumes)):
- Each bank's tag per measure comes from `reference/measure_tag_map.csv` (PNC and Truist report profit as `ProfitLoss`).
- Only numbers from 10-K, 10-Q and their amendments are used; 8-Ks and proxy statements repeat numbers, sometimes rounded.
- Period type by length: quarter = 80–100 days, full year = 350–380 days, balance = no start date. Six- and nine-month year-to-date values are never mixed in.
- Q4 profit is calculated as full year − Q1 − Q2 − Q3, because only three banks ever report a Q4 directly (102 calculated; a quality check confirms each adds back up to the year).
- ROA and ROE use the average of prior and current year-end balances.

**SQL Server lookups:** `lkp_form_type` (form codes), `lkp_period_type` (period codes) and `dim_measure` (measure names) are loaded, so no analyst has to memorize a code. `vw_filing_speed` joins `lkp_form_type` to show each form's name.

**Views** (`sql/views.sql`, created by `goldToSQL.ipynb` after every load; row counts from the 2026-12-14 runs)

| View | Built on | Question | Rows |
|---|---|---|---|
| `vw_quarterly_profit` | `fact_quarterly_financials`, the 20 quarters back from the latest quarter end | 1 | 197 (Citigroup's 3 missing 2026 quarters are absent) |
| `vw_asset_deposit_growth` | `fact_quarterly_financials` | 2 | 467 |
| `vw_roa_roe_rank` | `fact_annual_metrics` | 3 | 110 |
| `vw_eps_yoy` | `fact_annual_metrics` | 5 | 110 |
| `vw_filing_speed` | `fact_filing` + `lkp_form_type`, 10-K and 10-Q only | 6 | 470 |
| `vw_fiscal_year_profit` | `agg_fiscal_year_income`, with `is_complete_year` | 9 | 20 |

## 2.5 Folder structure

```
Project1/
├── ingestion.ipynb  bronzeToSilver.ipynb  silverToGold.ipynb  goldToSQL.ipynb  analytics.ipynb
├── pipeline_utils.py              # settings + log helper, shared by every notebook
├── reference/                     # hand-made lookups, in Git
│   ├── form_types.csv
│   └── measure_tag_map.csv
├── sql/
│   ├── views.sql
│   └── analysis.sql
├── docs/                          # this SDD, architecture, ERDs, brief, calendar CSV
├── logs/
│   └── transformation_log.csv     # appended by every step, never cleared
├── data/                          # not in Git
│   ├── bronze/
│   │   ├── _manifests/<pull_id>.json
│   │   ├── sec_edgar/
│   │   │   ├── companyfacts/<pull_id>/CIK##########.json
│   │   │   └── submissions/<pull_id>/CIK##########.json
│   │   │                          └── files/CIK##########-submissions-###.json
│   │   └── business_calendar/<pull_id>/business_calendar_from_hr.csv
│   ├── silver/<table>.parquet     # 7 tables
│   └── gold/<table>.parquet       # 10 tables
├── .env                           # secrets and connection details, not in Git
└── .env.example                   # blank template
```

This is the planned layout; today the project has `ingestion.ipynb`, `bronzeToSilver.ipynb`, `silverToGold.ipynb`, `explore.ipynb`, `pipeline_utils.py`, both `reference/` files, `docs/`, `logs/transformation_log.csv`, `goldToSQL.ipynb`, `analytics.ipynb`, `sql/views.sql`, `sql/analysis.sql`, the Bronze folders (`sec_edgar` and `business_calendar`), the 7 Silver files and the 10 Gold files. The folder path shows the source (`sec_edgar`, `business_calendar`), the endpoint (`companyfacts`, `submissions`) and the ingestion time (`<pull_id>`). Silver and Gold are Parquet, which keeps the data types between notebooks.

## 2.6 Repeated pulls

- **Organized by ingestion time.** Each run of `ingestion.ipynb` gets a `pull_id` from the time it started (e.g. `2026-12-01T093846`) and writes a new folder. An earlier pull is never overwritten; a file that already exists raises an error instead. The SEC returns a company's full history every time, so organizing by the period a request covers doesn't apply.
- **A manifest per pull** (`data/bronze/_manifests/<pull_id>.json`) records every expected file: URL, HTTP status, time, size, records and `saved`/`failed`, and the pull's overall status, `complete` or `incomplete`. It is rewritten after every file, so it always matches what's on disk. Metadata sits beside the raw files, never inside them. Each file is written as `.tmp` and renamed when complete, so a crash can't leave a half-written file. Pulls made before manifests existed have none, so Silver doesn't read them; it logs each one as skipped.
- **Resume.** If the newest pull is `incomplete`, the next run reuses its `pull_id`, skips files already saved and valid, and fetches only the rest. An interrupted-then-resumed pull ends up the same as one that never stopped.
- **Silver reads every complete pull** and keeps one copy of each record (newest pull wins), so overlapping pulls never create duplicates. Each Silver row records the `pull_id` it came from.

## 2.7 Logging, idempotency and settings

**Transformation log.** One file, `logs/transformation_log.csv`, is appended by every notebook and never cleared. Columns: `timestamp`, `run_id`, `stage`, `step`, `input`, `output`, `action`, `rows_in`, `rows_out`, `status`, `performed_by`. API calls are logged with the URL requested, HTTP status, and bytes and records returned; waits, retries and failures are logged too. Silver logs rows in and out for every table, each data problem it fixes or skips, and each quality check that fails or warns. `performed_by` comes from `.env`.

**Copy at every stage.** Bronze (raw), Silver and Gold stay on disk, and Gold will also be in SQL Server, which meets the requirement to keep the data at every stage.

**Idempotency.**

| Step | How a rerun will give the same result |
|---|---|
| `ingestion.ipynb` | Adds a new pull by design (working today); will resume an incomplete one instead of starting over |
| `bronzeToSilver.ipynb` | Rebuilds every table from all complete pulls and replaces the files; `fact_id` is numbered in key order, so it's the same every run |
| `silverToGold.ipynb` | Rebuilds every table from Silver and replaces the files (all 10 written first as `.tmp`, then renamed). Run twice on 2026-12-14: every logged step and row count identical |
| `goldToSQL.ipynb` | Drops and recreates the 10 tables and loads them in one transaction (a failure keeps the previous tables), compares each table's row count with its file, then recreates the views (`CREATE OR ALTER VIEW`). Run three times on 2026-12-14: every logged step and row count identical |

Check: each notebook is run twice and the row counts in the log compared. They must match. Done for Gold and SQL. Silver and ingestion are still to be compared.

**Settings and portability.** `.env` holds `SEC_USER_AGENT` and `PERFORMED_BY`, and the database connection (`DATABASE_URL`, one SQLAlchemy connection URL, never printed or logged). Nothing secret is typed into a notebook or committed. `goldToSQL.ipynb` loads through SQLAlchemy using generic column types, so switching from SQL Server to PostgreSQL would mean changing the connection URL and the driver. Only `views.sql` is SQL Server specific (`CREATE OR ALTER VIEW`, `GO`, `DATEADD`). Bronze is saved as raw bytes, so pandas never changes a value before Silver; the calendar CSV is read as text in Silver before any type is set.

---

# 3. Use Case

The brief has nine questions and requires at least four. This pipeline answers **six: questions 1, 2, 3, 5, 6 and 9**, with no substitutions. Every answer compares the ten banks across time.

| Q | Question | How it is answered | View | Chart (`analytics.ipynb`) |
|---|---|---|---|---|
| 1 | What was each bank's profit in every quarter of the last 5 years? | Each bank's profit tag; three-month periods only; one value per quarter (most recently filed); Q4 calculated from the full year. `fact_quarterly_financials.net_income`, last 20 quarters | `vw_quarterly_profit` | Small multiples: one panel per bank on a shared scale, profit by quarter, calculated Q4s marked |
| 2 | Which banks grew total assets and deposits fastest? | Quarter-end balances (one per bank per quarter); growth from the end of 2015 to the end of 2025 (10 years, the latest year end where every bank has both balances), also as an average yearly rate; banks ranked | `vw_asset_deposit_growth` | Two bar charts, assets and deposits, each sorted by its own growth |
| 3 | How do the banks rank on return on assets and return on equity each year? | Full-year profit ÷ average of prior and current year-end assets (ROA) or equity (ROE); ranked 1–10 per year | `vw_roa_roe_rank` | Two rank grids (ROA, ROE), bank by year, each sorted by its own average rank |
| 5 | How have earnings per share changed year over year? | Full-year diluted EPS, one per year; change = (this − last) ÷ \|last\| | `vw_eps_yoy` | Grid of yearly % change, bank by year, blue for a rise and red for a fall (color capped at ±100%) |
| 6 | How quickly does each bank file after a quarter ends? | 10-K and 10-Q filings only; days from report date to filing date | `vw_filing_speed` | Median and fastest-to-slowest range per bank, 10-Q and 10-K panels with the deadline marked |
| 9 | What did each bank earn in the client's fiscal years 2025 and 2026? | Quarterly profit from question 1 (with calculated Q4s); each quarter end looked up in the client's calendar for its fiscal year; four quarters summed; NULL if a quarter is missing | `vw_fiscal_year_profit` | Two bar charts, FY2025 and FY2026 on a shared scale, incomplete years labeled |

`sql/analysis.sql` holds the queries for each question against these views, so the answers come from SQL. `analytics.ipynb` reads the same views (never the files) to draw the charts, and writes a short answer under each one using only numbers its own cells show.

**Not planned:** question 4 (revenue), 7 (filing counts by form type) and 8 (interest cost as a share of revenue). Revenue is reported under different tags by different banks and Truist has none, so 4 and 8 would rest on a mapping that can't be completed for every bank. All three could be added later from Silver without re-pulling the data.

## Known limitations

| Limitation | Effect | Plan |
|---|---|---|
| Citigroup's 2026 Q1–Q3 are missing from companyfacts | Its 2026 Q1–Q3 have no rows in `fact_quarterly_financials` (44 quarters) and its FY2026 total is NULL (`quarters_included` = 2) | Shown as incomplete, not as a low number; logged on every run; later pulls will be checked |
| PNC and Truist report profit as `ProfitLoss` (includes non-controlling interests) | Small difference from "net income attributable to the company" | Still to be spot-checked against their 10-Ks (Gold uses `ProfitLoss` as mapped) |
| Truist deposits cover 26 of 47 quarter-ends | 21 quarters of Truist deposits and deposit growth are NULL in question 2 | Left NULL and logged on every run; the tag could still be investigated |
| 78 form codes have no description yet | Those codes (2,981 filings, mostly forms no longer used) show without a readable name; the 10-K and 10-Q filings question 6 uses are described | Add rows to `reference/form_types.csv`; each run lists the missing codes in the log |

---

# Changes since approval

| Date | Change | Why |
|---|---|---|
| 2026-12-14 | `filing.primary_document` can be NULL | Empty for 5,909 of the oldest filings, which only appear now that the older filing files are read |
| 2026-12-14 | `form_type` is built from every form code in the data; `description` can be NULL | The older filings bring 135 codes; 78 aren't in `form_types.csv` yet. Keeping them (with a NULL description) keeps every filing's link to `form_type` |
| 2026-12-14 | A filing listed under two banks keeps only the filer's row | 3 Schedule 13G filings appear under both JPMorgan and Capital One; `accession_number` must be unique and `cik` means the filer |
| 2026-12-14 | Tickers and the calendar take the newest pull's whole list | Keeping the newest copy of each ticker would keep a delisted ticker forever |
| 2026-12-14 | Gold `lkp_form_type.description` can be NULL | Copied from Silver `form_type`, where 78 codes have no description yet; a placeholder would look like a real description |
| 2026-12-14 | Gold: the period type must suit the measure, and every period must end on a calendar quarter end | Silver has a net income and an EPS value with no start date (they would have become a "balance"); every answer works quarter by quarter |
| 2026-12-14 | SQL Server: the small whole-number columns (`calendar_quarter`, `times_reported`, ranks, `quarters_included`) are `smallint`, not `tinyint` | SQLAlchemy has no generic tiny integer, and the SQL Server-only type would break the "change only the URL" portability rule |
| 2026-12-14 | `vw_filing_speed` keeps 10-K and 10-Q only, and `vw_fiscal_year_profit` adds `is_complete_year` | Amendments are filed months later to correct a report. An incomplete fiscal year must be visible as incomplete |
| 2026-12-15 | Question 2 measures growth from the end of 2015 to the end of 2025 instead of averaging year-over-year growth over 5 years | One fixed 10-year span every bank can be measured on: Citigroup's latest quarter is 2025-Q4, and Truist reports deposits only at year end from 2020 |
| 2026-12-15 | Chart forms changed for questions 1, 5 and 6 (small multiples, a change grid, median and range) | Ten lines on one chart overlap, EPS changes from a small or negative year run past +1,000%, and a box plot of 11 10-Ks says little |
| 2026-12-14 | Gold: the tag map's `priority` is not used | Only `interest_expense` (question 8, not answered) has two priorities; each of the five measures has one tag per bank |
| 2026-12-14 | Gold: a calculated Q4 has `times_reported` = 0, `source_tag` = the full year's tag, `period_start` = 10-01 | It comes from four filings, not one |
| 2026-12-14 | `fact.value` is `float64` in Silver; `decimal(28,6)` only in SQL Server | Parquet and pandas have no fixed-decimal type that is simple to use; `float64` is accurate to about 15 significant digits, more than any value in the data needs |
