# Silver Layer Data Dictionary

Every column in the Silver layer ([`silver_erd.md`](silver_erd.md), [`silver_erd.png`](silver_erd.png)): what it means, its Silver type, whether it can be empty, and where it comes from in Bronze. `bronzeToSilver.ipynb` builds the tables; row counts are from the 2026-12-11 pull (`2026-12-11T171948`), printed by the notebook and logged in `logs/transformation_log.csv`.

- Only columns that pass the trimming rule are listed (the ones Silver keeps): filled for at least 80% of rows, or needed by a business question.
- **Key:** `PK` primary key, `FK → table.column` foreign key, `UK` part of a unique key.
- **Source** paths are written from the top of the Bronze JSON file. `[i]` means position *i* in a set of parallel lists.

## Lineage columns (on every table)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| pull_id | varchar(20) | | No | Bronze pull the row came from | Bronze folder name |
| loaded_at | datetime | | No | When `bronzeToSilver.ipynb` wrote the row | Set at load time |

---

## `company`
**Grain:** one row per bank · **PK:** `cik` · **Source:** submissions, top-level fields + `addresses.business` · **Rows:** 10

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK | No | SEC Central Index Key, zero-padded to 10 digits | `cik` |
| name | varchar(150) | | No | Current legal name as registered with the SEC | `name` |
| entity_type | varchar(20) | | No | SEC entity type | `entityType` |
| sic | varchar(4) | | No | Standard Industrial Classification code | `sic` |
| sic_description | varchar(100) | | No | Meaning of the SIC code | `sicDescription` |
| owner_org | varchar(50) | | Yes | SEC office that reviews the company's filings | `ownerOrg` |
| category | varchar(50) | | Yes | SEC filer size category | `category` |
| fiscal_year_end | varchar(4) | | No | Last day of the company's fiscal year as MMDD (all 10 banks: `1231`) | `fiscalYearEnd` |
| state_of_incorporation | varchar(2) | | Yes | State where incorporated | `stateOfIncorporation` |
| ein | varchar(9) | | Yes | IRS Employer Identification Number | `ein` |
| phone | varchar(20) | | Yes | Phone number as reported (formats vary) | `phone` |
| insider_transaction_for_owner_exists | boolean | | No | Company has filed insider transactions as an owner (`1` → true) | `insiderTransactionForOwnerExists` |
| insider_transaction_for_issuer_exists | boolean | | No | Insider transactions exist for the company as issuer | `insiderTransactionForIssuerExists` |
| business_street1 | varchar(100) | | No | Street of the business address | `addresses.business.street1` |
| business_city | varchar(50) | | No | City of the business address | `addresses.business.city` |
| business_state_or_country | varchar(2) | | No | State (or country) code of the business address | `addresses.business.stateOrCountry` |
| business_zip_code | varchar(10) | | No | ZIP code, kept as text to keep leading zeros | `addresses.business.zipCode` |

**Not kept** (see "What was trimmed" in `silver_erd.md`): `lei` (10% filled), `description`, `website`, `investorWebsite`, `flags` (0%), `stateOfIncorporationDescription` (repeats the code), the mailing address (identical to the business address for all 10 banks), address `street2` (30%), `isForeignLocation` (50%), `foreignStateTerritory`/`country`/`countryCode` (0%), `stateOrCountryDescription` (repeats the code), `formerNames` (not needed: data joins on CIK), and `entityName` from companyfacts (inconsistent, e.g. `BofA Finance LLC`).

---

## `company_ticker`
**Grain:** one row per ticker listing · **PK:** `cik` + `ticker` · **Source:** submissions `tickers` + `exchanges` · **Rows:** 70

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → company.cik | No | The bank | `cik` |
| ticker | varchar(15) | PK | No | Trading symbol: common stock, preferred series, or other listed security | `tickers[i]` |
| exchange | varchar(20) | | No | Exchange it trades on (same position in `exchanges`) | `exchanges[i]` |

---

## `form_type` (lookup)
**Grain:** one row per SEC form code · **PK:** `form` · **Source:** the distinct form codes in `filing` and `fact`, with descriptions from `reference/form_types.csv` (built by hand from the SEC forms list, sec.gov/forms) · **Rows:** 135 (2026-12-11 pull; every code in `fact` is also in `filing`)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| form | varchar(20) | PK | No | Form code exactly as it appears in the data | Distinct `filing.form` and `fact.form` |
| description | varchar(200) | | Yes | What the form is. NULL for codes not yet in `form_types.csv` (78 codes, 2,981 filings, mostly forms no longer used); each run lists them in the log | `reference/form_types.csv` |
| is_periodic_report | boolean | | No | True for the financial reports: `10-K`, `10-Q`, `10-K/A`, `10-Q/A` | Project rule |

---

## `filing`
**Grain:** one row per filing · **PK:** `accession_number` · **Source:** submissions `filings.recent` and the older-filings files listed in `filings.files` (same 16 fields) · **Rows:** 568,878 (2026-12-11 pull)

**Not kept:** `items` (1% filled, 8-K only), `isXBRLNumeric` (11% filled). `report_date` is only 7% filled but is kept: question 6 needs it and it is filled for every 10-K/10-Q.

**Filings listed under two banks:** 3 Schedule 13G filings (2002–2004, JPMorgan reporting a stake in Capital One) appear in both banks' lists. `cik` is the filer, so the row whose `cik` matches the first 10 digits of the accession number is kept and the other is dropped.

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| accession_number | varchar(20) | PK | No | SEC's unique ID for the filing | `filings.recent.accessionNumber[i]` |
| cik | varchar(10) | FK → company.cik | No | The bank that filed | `cik` |
| form | varchar(20) | FK → form_type.form | No | Form type code | `filings.recent.form[i]` |
| filing_date | date | | No | Date the SEC received the filing | `filings.recent.filingDate[i]` |
| report_date | date | | Yes | Period end the filing reports on. `""` → NULL; empty for 529,750 filings, filled for every 10-K/10-Q | `filings.recent.reportDate[i]` |
| acceptance_datetime | datetime | | No | Exact time the SEC accepted the filing (UTC) | `filings.recent.acceptanceDateTime[i]` |
| act | varchar(5) | | Yes | Securities law the filing is made under: `33`, `34`, `40`, `IC`; `""` → NULL | `filings.recent.act[i]` |
| file_number | varchar(20) | | Yes | SEC file number for the registration | `filings.recent.fileNumber[i]` |
| film_number | varchar(20) | | Yes | SEC internal document number | `filings.recent.filmNumber[i]` |
| core_type | varchar(20) | | Yes | SEC's core document type (usually the same as `form`) | `filings.recent.core_type[i]` |
| size_bytes | int | | Yes | Size of the filing in bytes | `filings.recent.size[i]` |
| is_xbrl | boolean | | No | Filing includes XBRL data (`1` → true) | `filings.recent.isXBRL[i]` |
| is_inline_xbrl | boolean | | No | XBRL is embedded in the HTML document | `filings.recent.isInlineXBRL[i]` |
| primary_document | varchar(100) | | Yes | File name of the main document; `""` → NULL (empty for 5,909 older filings) | `filings.recent.primaryDocument[i]` |
| primary_doc_description | varchar(100) | | Yes | Short description of the main document | `filings.recent.primaryDocDescription[i]` |

---

## `concept`
**Grain:** one row per taxonomy + tag · **PK:** `taxonomy` + `tag` · **Source:** companyfacts `facts.<taxonomy>.<tag>`, all banks combined · **Rows:** 2,934 (8,977 copies across the 10 banks, which agree once `""` is treated as NULL)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| taxonomy | varchar(20) | PK | No | Rulebook the tag belongs to: `us-gaap`, `dei`, `srt`, `ffd`, `ecd`, `invest` | Key under `facts` |
| tag | varchar(255) | PK | No | XBRL tag name | Key under the taxonomy |
| label | varchar(255) | | Yes | Short readable name; `""` or missing → NULL (406 copies; 145 tags have no label in any bank's copy) | `<tag>.label` |
| description | text | | Yes | Full definition; `""` or missing → NULL | `<tag>.description` |

---

## `fact`
**Grain:** one row per reported number (one value, for one period, in one filing) · **PK:** `fact_id` · **UK:** the seven columns marked UK · **Source:** companyfacts `facts.<taxonomy>.<tag>.units.<unit>[]` · **Rows:** 483,737 (2026-12-11 pull)

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| fact_id | bigint | PK | No | Surrogate ID, numbered in key order so reruns give the same IDs | Generated |
| cik | varchar(10) | UK, FK → company.cik | No | The bank (number zero-padded to 10 digits) | `cik` |
| taxonomy | varchar(20) | UK, FK → concept | No | Rulebook of the tag | Key under `facts` |
| tag | varchar(255) | UK, FK → concept | No | Metric reported | Key under the taxonomy |
| unit | varchar(30) | UK | No | Unit of `value`. Mostly `USD`, then `shares`, `USD/shares`, `pure` (ratio); a few filer-made units kept as reported | Key under `units` |
| period_start | date | UK | Yes | Start of the period covered. **NULL = point-in-time value** (balances like `Assets`): 218,226 rows | `start` |
| period_end | date | UK | No | End of the period, or the "as of" date for point-in-time values | `end` |
| accession_number | varchar(20) | UK, FK → filing | No | Filing that reported the number. Every fact's filing is in `filing` (checked on every run) now that the older filings are read | `accn` |
| value | decimal(28,6) | | No | The reported number, in `unit`. Can be negative (losses) | `val` |
| fiscal_year | int | | Yes | Fiscal year **of the filing**, not of the period. `0` → NULL (997 rows); 32,867 NULL in total | `fy` |
| fiscal_period | varchar(2) | | Yes | Fiscal period **of the filing**: `Q1`–`Q4`, `FY`. `""` → NULL (997 rows); 32,867 NULL in total | `fp` |
| form | varchar(20) | FK → form_type.form | No | Form of the filing that reported the number | `form` |
| filed_date | date | | No | Date that filing was filed | `filed` |
| frame | varchar(10) | | Yes | SEC calendar label for the period (`CY2026Q3` = calendar quarter; `I` suffix = point in time; `CY2025` = year). NULL when the SEC did not assign one (297,960 rows, usually repeats or year-to-date figures) | `frame` |

**Watch out:** never add `value`s with different `unit`s together, and don't use `fiscal_year`/`fiscal_period` to find the period a number covers. Use `period_start`/`period_end`: a 2010 10-K (fiscal_year 2009) also reports 2007 profit.

---

## `calendar_day`
**Grain:** one row per calendar date · **PK:** `calendar_date` · **Source:** client business calendar CSV from HR (`business_calendar_from_hr.csv`), copied unchanged into `data/bronze/business_calendar/<pull_id>/` (the newest pull's copy is read) · **Rows:** 10,224 (2000-07-01 to 2028-06-30, 3 days missing in the source)

The client's fiscal year runs **July 1 to June 30** and is named for the year it ends (FY2026 = 2025-07-01 to 2026-06-30). Fiscal quarters: Q1 = Jul–Sep, Q2 = Oct–Dec, Q3 = Jan–Mar, Q4 = Apr–Jun. Only the 8 columns a question needs are kept; the other 16 (weekday names, fiscal months, month-end close fields, previous/next business day) stay in Bronze.

| Column | Type | Key | Null? | Description | Source |
|---|---|---|---|---|---|
| calendar_date | date | PK | No | The date | `calendar_date` |
| fiscal_year | smallint | | No | Client fiscal year (July–June) | Year in `fiscal_quarter_name` (see C-P8) |
| fiscal_quarter | tinyint | | No | Client fiscal quarter 1–4 | Last digit of `fiscal_quarter_name` (see C-P9) |
| fiscal_quarter_name | varchar(10) | | No | Readable fiscal quarter | `fiscal_quarter_name` |
| is_business_day | boolean | | No | Client is open (not a weekend or holiday) | `is_business_day` |
| is_holiday | boolean | | No | Client holiday | `is_holiday` |
| holiday_name | varchar(50) | | Yes | Name of the holiday; NULL on other days | `holiday_name ` |
| business_day_index | int | | Yes | Running count of business days; subtracting two dates' values gives the business days between them | `business_day_index` |

---

# Business Questions and Open Items

This section ties the tables to the questions and records everything still open: additional data sources, a numerical summary of the data, outliers, and known gaps. The numerical summary is from the exploration of the 2026-12-01 pull across all 10 banks (`explore.ipynb`); Silver's own counts for the 2026-12-11 pull are in the table sections above.

## How the tables answer each question

| Q | Question | Tables | Columns used |
|---|---|---|---|
| 1 | What was each bank's profit in every quarter of the last 5 years? | `fact`, `concept` | `tag`, `period_start`, `period_end`, `value`, `frame`, `filed_date` |
| 2 | Which banks grew total assets and deposits fastest? | `fact` | `tag` = `Assets`, `Deposits`; `period_end`, `value`, `frame` |
| 3 | How do the banks rank on return on assets and return on equity each year? | `fact` | Annual profit, `Assets`, `StockholdersEquity`; `period_end`, `value` |
| 4 | How does revenue compare across banks? | `fact`, `concept` | `tag`, `label`, `period_end`, `value` |
| 5 | How have earnings per share changed year over year? | `fact` | `tag` = `EarningsPerShareDiluted`, `unit` = `USD/shares` |
| 6 | How quickly does each bank file after a quarter ends? | `filing`, `form_type` | `form`, `report_date`, `filing_date` |
| 7 | How many of each important filing type does each bank submit per year? | `filing`, `form_type` | `form`, `filing_date`, `description`, `is_periodic_report` |
| 8 | How did interest costs change as a share of revenue in 2022 and 2023? | `fact` | Interest expense tag, revenue tags; `period_start`, `period_end`, `value` |
| 9 | What did each bank earn in the client's fiscal years 2025 and 2026? | `fact`, `calendar_day` | `period_end` → `calendar_date` → `fiscal_year`; quarterly profit from Q1 |

Questions 1–8 could be answered from the six SEC tables; question 9 also needs `calendar_day`. Gold will answer 1, 2, 3, 5, 6 and 9.

## Additional data sources

The two SEC endpoints are not enough on their own. Three more sources are needed:

| Source | Why it's needed | Questions | Status |
|---|---|---|---|
| **Business calendar** (CSV from the client's HR / Finance Ops) | The fiscal year runs July to June and has its own holidays. Only the calendar can say which client fiscal year a quarter belongs to | 9 | Received as `docs/business_calendar_from_hr.csv` (the only calendar source; there is no calendar API) and profiled in `explore.ipynb`. Copied unchanged to Bronze by `ingestion.ipynb` and cleaned into `calendar_day` (see [Calendar data problems](#calendar-data-problems)) |
| **Older SEC filings** (`filings.files`, same SEC API) | `filings.recent` only holds the latest year or 1,000 filings, whichever is more. The other files (listed in each submissions file) hold the rest, back to 1993 | 6, 7 | Downloaded by `ingestion.ipynb` (241 files in the 2026-12-11 pull) and read into `filing`: 476,302 older filings on top of 92,579 recent ones |
| **SEC forms list** (sec.gov/forms) | The data has form codes (`424B2`, `10-Q`) but no descriptions | 7 | Entered by hand in `reference/form_types.csv` |

## Numerical fields summary

**Facts:** 482,593 reported numbers; 40,397 to 64,309 per bank; 652 to 1,050 tags per bank. `period_end` ranges from 2006-11-30 to 2026-12-01; 67% of facts end in 2015 or later. `filed_date` ranges from 2009-08-05 to 2026-12-01.

`value` by unit (the four main units; 99.7% of facts):

| Unit | Count | Min | Median | Max |
|---|---|---|---|---|
| USD | 439,065 | −2.95 trillion | 1.13 billion | 80.8 trillion |
| shares | 17,633 | −65 million | 430 million | 648 trillion *(error, see below)* |
| USD/shares | 14,793 | −8.58 | 1.07 | 51.8 million *(error, see below)* |
| pure (ratio) | 9,876 | −10.16 | 0.04 | 1.44 million |

44,467 values are negative (losses, outflows) and 15,675 are zero. Both are valid.

Length of the period each fact covers (`period_end` − `period_start`):

| Period | Facts |
|---|---|
| Point in time (no `period_start`) | 217,082 |
| Up to about 3 months | 97,132 |
| About 6 months (year to date) | 40,808 |
| About 9 months (year to date) | 41,161 |
| About 1 year | 86,381 |
| Longer than 1 year | 29 |

Key tags for the business questions:

| Tag | Facts | Min | Median | Max |
|---|---|---|---|---|
| `NetIncomeLoss` | 2,143 | −27.7 billion | 4.31 billion | 58.5 billion |
| `Assets` | 1,642 | 0 *(error, see below)* | 1.10 trillion | 5.09 trillion |
| `Deposits` | 1,457 | 27.6 billion | 413 billion | 2.78 trillion |
| `EarningsPerShareDiluted` | 2,584 | −8.58 | 1.91 | 59.45 |

**Filings:** 93,316 filings; 83,560 filed in 2026 and 7,579 in 2025 (older years are thin because of the `filings.recent` limit). Days from period end to filing, from the 108 recent 10-K/10-Q filings:

| Form | Filings | Fastest | Median | Slowest |
|---|---|---|---|---|
| 10-Q | 82 | 27 days | 33 days | 40 days |
| 10-K | 26 | 44 days | 54 days | 59 days |

## Outliers and errors

**Outliers found in the data.** These were found by sorting each unit's values and checking the extremes:

| Value | Where | Verdict |
|---|---|---|
| 648 trillion shares outstanding | Truist, `EntityCommonStockSharesOutstanding`, 2009-07-31 (10-Q/A) | Filer error: the real figure is in the hundreds of millions |
| ~144 trillion treasury shares | PNC, `TreasuryStockCommonShares`, 2022–2023 | Filer error |
| 51.8 million USD per share | PNC, share-based compensation intrinsic value, 2011 | Wrong unit: a dollar total tagged as per-share |
| Total assets of 0 | Bank of America, `Assets`, 2008-12-31 (10-K filed 2011) | Filer error |
| 80.8 trillion USD | JPMorgan, `NotionalAmountOfDerivatives`, 2011 | **Real**: notional amounts of derivatives are this large |
| 1.44 million (pure) | Goldman Sachs, `DerivativeNumberOfInstrumentsHeld`, 2011 | **Real**: a count of contracts |
| Negative values (e.g. EPS −8.58) | Many | **Real**: losses, mostly 2008–2009 |

**How outliers are handled.** Silver keeps every value **exactly as reported**. Silver is meant to be the trustworthy copy of the source, and "fixing" a number would mean inventing one. Instead:
- The Silver quality step logs any value outside a sanity range for the tags the questions use: `Assets` ≤ 0 (1 row in the 2026-12-11 pull: Bank of America, 2008-12-31, `fact_id` 104100) and `EarningsPerShareDiluted` outside −100 to 100 (0 rows).
- Gold will exclude flagged values when it builds the answer tables.

None of the errors above affect the questions as scoped: the shares and compensation tags aren't used, and the Bank of America `Assets` = 0 row is from 2008, before the 2015 scope.

### Calendar data problems

Unlike the SEC data, the calendar file is a hand-maintained spreadsheet export, so Silver **does** clean it: every problem below has one correct answer that can be read from the file itself. Problems in columns that are dropped are left alone.

| # | Problem | Where | Count | Cleanup |
|---|---|---|---|---|
| C-P1 | Byte-order mark before the first header | `calendar_date` header | 1 | Read with `encoding="utf-8-sig"` |
| C-P2 | Trailing space in a column name | `holiday_name ` | 1 | Strip column names |
| C-P3 | Non-data rows: two blank rows, a repeated header row, a footer (`Last updated 6/12/2024 by Finance Ops…`) | Scattered / end | 4 | Keep only rows whose `calendar_date` starts with a digit |
| C-P4 | Leading or trailing spaces in values | Dates, names | 21 | Strip every value |
| C-P5 | Mixed date formats: `2018/02/12`, and all of March 2023 as `3/1/2023` | `calendar_date` | 33 | `pd.to_datetime(format="mixed")`; 0 failures |
| C-P6 | Exact duplicate days | 2018-04-02, 2020-12-31, 2023-11-23, 2026-01-15 | 4 | `drop_duplicates()` |
| C-P7 | Missing days | 2019-08-15, 2021-03-13, 2025-06-02 | 3 | Logged, not invented. None is a quarter end |
| C-P8 | Wrong fiscal year: 2017-07-01 to 07-07 say `2017`, but their `fiscal_quarter_name` says `FY2018-Q1` | `fiscal_year` | 7 | Take the year from `fiscal_quarter_name`, which is right on every row; log the differences |
| C-P9 | Blank fiscal quarter (2014-02-11, 2020-05-06) | `fiscal_quarter` | 2 | Same: take it from `fiscal_quarter_name` |
| C-P10 | Booleans written many ways: `true`, `TRUE`, `Yes`, `Y`, `1` / `false`, `FALSE`, `No`, `N`, `0` | `is_*` columns | 231 | Lower-case, then map to True/False |
| C-P11 | Thousands separator in a number (`5,680`) | `business_day_index` | 31 | Remove `,` before converting |
| C-P12 | Typo: 2019-03-12 is `4862`, should be `4682` (the count on business days goes 4681 → 4862 → 4683) | `business_day_index` | 1 | A business day whose count breaks the +1 step both into and out of it is set to the previous business day's count + 1; logged |
| C-P13 | A day marked both closed and open: 2016-05-30 (Memorial Day) has `is_holiday` = true and `is_business_day` = true. The file's other columns treat it as closed (count not increased, no `business_day_of_period`) | `is_business_day` | 1 | `is_business_day` = false on any weekend or holiday; logged |

**Checks Silver runs before writing (fail → write nothing):** `calendar_date` unique; `fiscal_year` = calendar year + 1 for July–December and = calendar year for January–June on every row; every quarter end from 2015-03-31 to 2026-12-31 present.

**Row counts (from `explore.ipynb`, confirmed by `bronzeToSilver.ipynb`):** 10,232 rows in the file → 10,228 after removing non-data rows → 10,224 after removing duplicates.

## Open items

1. ~~**Older filings not ingested.**~~ Resolved: `ingestion.ipynb` downloads the older filing files and `bronzeToSilver.ipynb` reads them. Every fact now finds its filing (in the 2026-12-01 exploration, before they were read, only 93,585 of 482,593 did), and `filing` goes back to 1993.
2. **Truist's profit tag.** `NetIncomeLoss` stops in 2009 for Truist; it now reports `ProfitLoss` and `NetIncomeLossAvailableToCommonStockholdersBasic`. Gold will need a per-bank profit tag mapping (questions 1, 3, 9); it is drafted in `reference/measure_tag_map.csv`.
3. **Revenue tags differ by bank.** `Revenues` is missing for Truist and Goldman Sachs and stops in 2020 (Wells Fargo) and 2015 (Morgan Stanley). `RevenuesNetOfInterestExpense` covers JPMorgan, Wells Fargo, Goldman Sachs and Morgan Stanley. Truist has no revenue tag in 2026. Only needed for questions 4 and 8, which Gold will not answer; the draft mapping stays in `reference/measure_tag_map.csv`.
4. **Interest expense tag.** `InterestExpense` stops in 2024 for 9 banks; `InterestExpenseOperating` covers all 10 through 2026. Both cover 2022–2023, the window question 8 asks about. Only needed for question 8, which Gold will not answer.
5. **Citigroup's 2026 quarterly numbers are missing.** Citigroup filed 10-Qs on 2026-05-07, 2026-08-06 and 2026-11-05, but companyfacts holds no numbers from them in any pull so far, including 2026-12-11 (its latest 10-K, filed 2026-02-20, is there). Question 1 will be missing Citigroup's 2026 Q1–Q3 unless a later pull includes them.
6. **Form descriptions.** `reference/form_types.csv` describes 57 of the 135 form codes in the data. The other 78 (2,981 filings, mostly forms no longer used) have a NULL description and are listed in the log on every run; adding rows to the CSV fills them in.
7. **Business calendar.** Built into `calendar_day` (see [Calendar data problems](#calendar-data-problems)) and in `silver_erd.dbml`; `silver_erd.png` needs re-exporting to show it.
