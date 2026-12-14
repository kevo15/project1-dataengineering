# Silver Layer Data Model

The Silver layer is a cleaned, normalized copy of the two SEC EDGAR endpoints (company facts and submissions, including the older filing files) for the ten banks, plus the client's business calendar. Each repeating list in the raw JSON becomes its own table, so every row in Silver is exactly one thing. `bronzeToSilver.ipynb` builds it and writes one Parquet file per table to `data/silver/`.

- Editable source: [`silver_erd.dbml`](silver_erd.dbml) (paste into dbdiagram.io)
- Image: [`silver_erd.png`](silver_erd.png) (exported from dbdiagram.io)
- Column-level detail: [`silver_data_dictionary.md`](silver_data_dictionary.md)
- Raw shape for comparison: [`api_samples/`](api_samples/)

Row counts below are from the Silver tables built from the 2026-12-11 Bronze pull (`2026-12-11T171948`), the only complete pull; they are printed by `bronzeToSilver.ipynb` and logged in `logs/transformation_log.csv`. Numbers labelled "2026-12-01 pull" come from the earlier exploration in `explore.ipynb`.

## Diagram

![Silver layer ERD](silver_erd.png)

## Tables

| Table | One row is one... | Primary key | Rows | Source |
|---|---|---|---|---|
| `company` | bank | `cik` | 10 | submissions, top-level fields + business address |
| `company_ticker` | ticker listing | `cik` + `ticker` | 70 | submissions `tickers` + `exchanges` (parallel lists) |
| `form_type` | SEC form code | `form` | 135 | Every form code in `filing` and `fact`; descriptions from `reference/form_types.csv`, built by hand from the SEC forms list (sec.gov/forms) |
| `filing` | report sent to the SEC | `accession_number` | 568,878 | submissions `filings.recent` and the older filing files (parallel lists) |
| `concept` | metric (XBRL tag) | `taxonomy` + `tag` | 2,934 | companyfacts `facts.<taxonomy>.<tag>` |
| `fact` | reported number | `fact_id` (unique on 7 columns) | 483,737 | companyfacts `facts.<taxonomy>.<tag>.units.<unit>[]` |
| `calendar_day` | calendar date | `calendar_date` | 10,224 | Client business calendar CSV from HR (one row per day) |

## Relationships

| Relationship | Joined on | Cardinality |
|---|---|---|
| A company has many tickers | `cik` | 1 : many |
| A company files many filings | `cik` | 1 : many |
| A company reports many facts | `cik` | 1 : many |
| A form type classifies many filings and many facts | `form` | 1 : many |
| A filing contains many facts | `accession_number` | 1 : 0-or-many (a 424B2 usually has none) |
| A concept defines many facts | `taxonomy` + `tag` | 1 : many |

**There is no many-to-many.** The same number (same company, tag and period) is often repeated in later filings, for example last year's profit shown again for comparison. Each repeat has a different `accession_number`, so it is a separate `fact` row belonging to exactly one filing. Choosing which repeat to use will be a Gold rule, not a Silver one.

## Why this model

**Why these tables.** Both endpoints return one JSON document per company, but each document holds several kinds of things. The rule used: *if one company can have many of something, it gets its own table.* Filings, tickers, metrics and reported numbers all repeat inside a single company record, so each gets a table. Single values (`name`, `sic`, `fiscalYearEnd`) and the one address stay as columns on `company`.

**What `concept` is and why it is separate from `fact`.** A *concept* is a metric the SEC defines, such as `NetIncomeLoss`, `Assets` or `Deposits`. In the raw JSON each one sits at `facts` → taxonomy → tag, with a readable `label` ("Net Income (Loss) Attributable to Parent") and a `description`, and the reported numbers sit underneath it. The label and description are the same for every number under the tag, so storing them on each fact would repeat the same text about 480,000 times. `concept` holds them once per tag, and each `fact` points to its concept. It also makes the tags searchable, which question 4 needs to find each bank's revenue tag. Across the ten banks, the copies of each tag's label agree once empty strings are treated as NULL (`bronzeToSilver.ipynb` checks this on every run: 0 conflicts), so one row per `taxonomy` + `tag` is safe.

**Why tickers and exchanges are one table.** `tickers` and `exchanges` are parallel lists: position *i* in each describes the same listing. Splitting them would lose which exchange belongs to which ticker.

**Why the address is columns on `company`, not a separate table.** Each bank has a mailing and a business address, and for all 10 banks they are identical. One address per bank is a single value, so it is stored on `company` as four `business_*` columns. `bronzeToSilver.ipynb` compares the two addresses on every run and logs a warning if a bank's ever differ.

**Why there is no former-name table.** `formerNames` is not needed. Every table joins on CIK, which the SEC never changes when a company is renamed, so names are never needed to link data. No business question uses the name history, and the current name is already `company.name`. The list stays in Bronze if it's ever needed.

**Why these keys.** Natural keys from the SEC are used where they exist: `cik` for companies and `accession_number` for filings (unique across all 568,878 filings from all banks, once three filings listed under two banks are resolved: see the data dictionary's `filing` section). A fact's natural key is seven columns (`cik`, `taxonomy`, `tag`, `unit`, `period_start`, `period_end`, `accession_number`). It is unique across all 483,737 facts and breaks without `period_start` (in the 2026-12-01 pull, only 429,108 of 482,593 were unique without it), so all seven are needed. Because `period_start` is NULL for point-in-time values, it cannot be part of a primary key. `fact_id` is therefore a surrogate primary key, and the seven columns a unique constraint. The keys were first tested in `explore.ipynb` section 4; `bronzeToSilver.ipynb` checks every one before writing, on every run.

**Why `form_type` is a lookup table.** The `form` code (`424B2`, `10-Q`, ...) has no description anywhere in the data. The lookup adds a readable description and an `is_periodic_report` flag that separates the financial reports from bond paperwork (business question 7). It covers every code in `filing.form` and `fact.form` (135, all of which appear in `filing` now that the older filings are read). Codes not yet described in `reference/form_types.csv` are kept with a NULL description so every link still holds (78 codes, 2,981 filings); each run lists them in the log.

**Why `calendar_day` stands alone.** The business calendar is a separate source with no SEC keys. It links to the SEC tables only through dates (a fact's `period_end`, a filing's `report_date`), which Gold will join through `dim_date`, so no foreign key is drawn. One table is enough: the file holds one row per day, and the fiscal year, holiday and business-day columns all describe that day. Its cleaning is in the data dictionary under [Calendar data problems](silver_data_dictionary.md#calendar-data-problems).

**Why Silver keeps every tag and every date.** Silver is meant to be a trustworthy copy of the source that could support any downstream use. Gold will narrow it to the tags the questions need, from 2015 onward.

## What was trimmed

**Rule:** a field is kept if it is filled for at least 80% of rows, or if a business question needs it. Fields that repeat another field are also dropped. Fill rates are measured across all 10 banks: company and address fields in `explore.ipynb` section 4; filing fields in `bronzeToSilver.ipynb` section 6, across the recent and older filings.

| Field | Filled | Plan | Reason |
|---|---|---|---|
| `lei` | 10% | Drop | Only U.S. Bancorp has one |
| `description`, `website`, `investorWebsite`, `flags` | 0% | Drop | Empty for every bank |
| `stateOfIncorporationDescription` | 100% | Drop | Repeats `stateOfIncorporation` (`DE` = `DE`) |
| `addresses.mailing.*` | 100% | Drop | Identical to the business address for all 10 banks |
| address `street2` | 30% | Drop | Below 80% |
| address `isForeignLocation` | 50% | Drop | Below 80% (every address is in the U.S.) |
| address `foreignStateTerritory`, `country`, `countryCode` | 0% | Drop | Empty for every bank |
| address `stateOrCountryDescription` | 100% | Drop | Repeats `stateOrCountry` |
| `formerNames` | Most banks | Drop | Not needed: data joins on CIK, which never changes; no question uses it |
| filing `items` | 1% | Drop | Only filled on 8-K filings |
| filing `isXBRLNumeric` | 11% | Drop | Below 80% |
| filing `reportDate` | 7% | **Keep** | Question 6 needs it, and it is filled for 100% of 10-K/10-Q filings (the only ones the question uses) |
| fact `frame` | 38% | **Keep** | Questions 1 and 2: the SEC assigns a frame to one value per company per calendar period, which helps pick one value when the same period is reported several times |
| fact `start` | 55% | **Keep** | Empty has a meaning (point-in-time value), it is part of the fact key, and question 1 needs it to find three-month periods |

Everything else is filled for 90% to 100% of rows and is kept. Four `company` columns (`entity_type`, `owner_org`, `category`, `fiscal_year_end`) have the same value for all 10 banks; they are kept because they are fully filled and would differ for other companies.

## Cleaning rules the model assumes

These are the transformations `bronzeToSilver.ipynb` applies so the data fits this model.

| Rule | Why |
|---|---|
| CIK stored as 10-digit zero-padded text everywhere | companyfacts stores it as a number (`19617`), submissions as text (`"0000019617"`); they must match to join |
| `company.name` taken from submissions, never from companyfacts | companyfacts names are inconsistent: `BofA Finance LLC` for Bank of America, `WELLS        FARGO & COMPANY/MN` with extra spaces, garbled characters in Capital One's name |
| Dates typed as `date`: `start`, `end`, `filed`, `filingDate`, `reportDate`; `acceptanceDateTime` as `datetime` | Raw values are text |
| `val` stored as `float64` in Silver, `decimal(28,6)` in SQL Server | Values go up to about 6.5 × 10^14 and have up to 6 decimal places (EPS, ratios); `float64` holds about 15 exact significant digits, enough for both. Negative values (44,467 in the 2026-12-01 pull) are losses and are valid |
| Empty strings → NULL (`reportDate`, `fp`, `label`, `description`, `act`, `primaryDocument`, `primaryDocDescription`, ...) | 529,750 of 568,878 filings have `reportDate` = `""`; 5,909 older filings have `primaryDocument` = `""` |
| `fy` = 0 → NULL | 997 facts have `fy` = 0 and `fp` = `""`: no fiscal period was given |
| `0`/`1` flags → boolean (`isXBRL`, `isInlineXBRL`, insider flags) | Readable and typed |
| Only complete pulls are read | A pull's manifest must say `complete`; older pull folders without a manifest are skipped and logged |
| Duplicates across Bronze pulls removed by primary key, keeping the newest pull | Each ingestion adds a new dated pull; the same record appears in several pulls. Lists that are replaced as a whole (a bank's tickers, the HR calendar) take the newest pull's whole list, so a delisted ticker doesn't linger |
| A filing listed under two banks keeps the filer's row | 3 Schedule 13G filings (2002–2004) appear under both JPMorgan and Capital One; `cik` is the filer, the CIK at the start of the accession number |
| Units kept exactly as reported | Units include filer-made variants (`segment`, `Segment`, `segement`); Silver stays faithful to the source, and Gold only uses `USD`, `shares`, `USD/shares` and `pure` |
| Repeated reports of the same period are kept | Same period in different filings = different `accession_number` = different fact; picking one is a Gold rule |

Every table also gets two lineage columns: `pull_id` (the Bronze folder the row came from) and `loaded_at` (when Silver wrote it).

## Business questions, data sources and open items

How each table will answer the client's questions, the additional data sources needed, a numerical summary of the data, outliers, and known gaps are all in the data dictionary:
[`silver_data_dictionary.md` → Business Questions and Open Items](silver_data_dictionary.md#business-questions-and-open-items).
