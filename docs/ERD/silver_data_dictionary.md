# Silver Layer Data Dictionary

Every column in the Silver ERD ([`silver_erd.md`](silver_erd.md), [`silver_erd.png`](silver_erd.png)): what it means, its Silver type, whether it can be empty, where it comes from in Bronze, and a real example.

- Only columns that pass the trimming rule are listed: filled for at least 80% of rows, or needed by a business question.
- Examples are from the 2026-12-01 pull (`2026-12-01T093846`), JPMorgan Chase (CIK `0000019617`) unless noted.
- **Key:** `PK` primary key, `FK → table.column` foreign key, `UK` part of a unique key.
- **Source** paths are written from the top of the Bronze JSON file. `[i]` means position *i* in a set of parallel lists.

## Lineage columns (on every table)

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| pull_id | varchar(20) | | No | Bronze pull the row came from | Bronze folder name | `2026-12-01T093846` |
| loaded_at | datetime | | No | When `bronzeToSilver.ipynb` wrote the row | Set at load time | `2026-12-03 10:15:00` |

---

## `company`
**Grain:** one row per bank · **PK:** `cik` · **Source:** submissions, top-level fields + `addresses.business` · **Rows:** 10

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| cik | varchar(10) | PK | No | SEC Central Index Key, zero-padded to 10 digits | `cik` | `0000019617` |
| name | varchar(150) | | No | Current legal name as registered with the SEC | `name` | `JPMORGAN CHASE & CO` |
| entity_type | varchar(20) | | No | SEC entity type | `entityType` | `operating` |
| sic | varchar(4) | | No | Standard Industrial Classification code | `sic` | `6021` |
| sic_description | varchar(100) | | No | Meaning of the SIC code | `sicDescription` | `National Commercial Banks` |
| owner_org | varchar(50) | | Yes | SEC office that reviews the company's filings | `ownerOrg` | `02 Finance` |
| category | varchar(50) | | Yes | SEC filer size category | `category` | `Large accelerated filer` |
| fiscal_year_end | varchar(4) | | No | Last day of the company's fiscal year as MMDD (all 10 banks: `1231`) | `fiscalYearEnd` | `1231` |
| state_of_incorporation | varchar(2) | | Yes | State where incorporated | `stateOfIncorporation` | `DE` |
| ein | varchar(9) | | Yes | IRS Employer Identification Number | `ein` | `132624428` |
| phone | varchar(20) | | Yes | Phone number as reported (formats vary) | `phone` | `2122706000` |
| insider_transaction_for_owner_exists | boolean | | No | Company has filed insider transactions as an owner (`1` → true) | `insiderTransactionForOwnerExists` | `true` |
| insider_transaction_for_issuer_exists | boolean | | No | Insider transactions exist for the company as issuer | `insiderTransactionForIssuerExists` | `true` |
| business_street1 | varchar(100) | | No | Street of the business address | `addresses.business.street1` | `270 PARK AVENUE` |
| business_city | varchar(50) | | No | City of the business address | `addresses.business.city` | `NEW YORK` |
| business_state_or_country | varchar(2) | | No | State (or country) code of the business address | `addresses.business.stateOrCountry` | `NY` |
| business_zip_code | varchar(10) | | No | ZIP code, kept as text to keep leading zeros | `addresses.business.zipCode` | `10017` |

**Not kept** (see "What was trimmed" in `silver_erd.md`): `lei` (10% filled), `description`, `website`, `investorWebsite`, `flags` (0%), `stateOfIncorporationDescription` (repeats the code), the mailing address (identical to the business address for all 10 banks), address `street2` (30%), `isForeignLocation` (50%), `foreignStateTerritory`/`country`/`countryCode` (0%), `stateOrCountryDescription` (repeats the code), `formerNames` (not needed: data joins on CIK), and `entityName` from companyfacts (inconsistent, e.g. `BofA Finance LLC`).

---

## `company_ticker`
**Grain:** one row per ticker listing · **PK:** `cik` + `ticker` · **Source:** submissions `tickers` + `exchanges` · **Rows:** 70

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| cik | varchar(10) | PK, FK → company.cik | No | The bank | `cik` | `0000019617` |
| ticker | varchar(15) | PK | No | Trading symbol: common stock, preferred series, or other listed security | `tickers[i]` | `JPM`, `JPM-PC` |
| exchange | varchar(20) | | No | Exchange it trades on (same position in `exchanges`) | `exchanges[i]` | `NYSE` |

---

## `form_type` (lookup)
**Grain:** one row per SEC form code · **PK:** `form` · **Source:** built by hand from the SEC forms list (sec.gov/forms) · **Rows:** 57 (55 codes in filings + `10-K/A`, `10-Q/A` from facts)

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| form | varchar(20) | PK | No | Form code exactly as it appears in the data | Distinct `filing.form` and `fact.form` | `10-Q` |
| description | varchar(200) | | No | What the form is | SEC forms list | `Quarterly report` |
| is_periodic_report | boolean | | No | True for the financial reports: `10-K`, `10-Q`, `10-K/A`, `10-Q/A` | Project rule | `true` |

---

## `filing`
**Grain:** one row per filing · **PK:** `accession_number` · **Source:** submissions `filings.recent` (later also the files listed in `filings.files`) · **Rows:** 93,316

**Not kept:** `items` (1% filled, 8-K only), `isXBRLNumeric` (62% filled). `report_date` is only 3% filled but is kept: question 6 needs it and it is filled for every 10-K/10-Q.

Example row: JPMorgan's Q3 2026 10-Q.

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| accession_number | varchar(20) | PK | No | SEC's unique ID for the filing | `filings.recent.accessionNumber[i]` | `0001628280-26-069523` |
| cik | varchar(10) | FK → company.cik | No | The bank that filed | `cik` | `0000019617` |
| form | varchar(20) | FK → form_type.form | No | Form type code | `filings.recent.form[i]` | `10-Q` |
| filing_date | date | | No | Date the SEC received the filing | `filings.recent.filingDate[i]` | `2026-11-03` |
| report_date | date | | Yes | Period end the filing reports on. `""` → NULL; empty for 90,197 filings, filled for every 10-K/10-Q | `filings.recent.reportDate[i]` | `2026-09-30` |
| acceptance_datetime | datetime | | No | Exact time the SEC accepted the filing (UTC) | `filings.recent.acceptanceDateTime[i]` | `2026-11-03 21:17:12` |
| act | varchar(5) | | Yes | Securities law the filing is made under: `33`, `34`, `40`, `IC`; `""` → NULL | `filings.recent.act[i]` | `34` |
| file_number | varchar(20) | | Yes | SEC file number for the registration | `filings.recent.fileNumber[i]` | `001-05805` |
| film_number | varchar(20) | | Yes | SEC internal document number | `filings.recent.filmNumber[i]` | `261517706` |
| core_type | varchar(20) | | Yes | SEC's core document type (usually the same as `form`) | `filings.recent.core_type[i]` | `XBRL` |
| size_bytes | int | | Yes | Size of the filing in bytes | `filings.recent.size[i]` | `50643765` |
| is_xbrl | boolean | | No | Filing includes XBRL data (`1` → true) | `filings.recent.isXBRL[i]` | `true` |
| is_inline_xbrl | boolean | | No | XBRL is embedded in the HTML document | `filings.recent.isInlineXBRL[i]` | `true` |
| primary_document | varchar(100) | | No | File name of the main document | `filings.recent.primaryDocument[i]` | `jpm-20260930.htm` |
| primary_doc_description | varchar(100) | | Yes | Short description of the main document | `filings.recent.primaryDocDescription[i]` | `10-Q` |

---

## `concept`
**Grain:** one row per taxonomy + tag · **PK:** `taxonomy` + `tag` · **Source:** companyfacts `facts.<taxonomy>.<tag>`, all banks combined · **Rows:** 2,934 (8,977 copies across the 10 banks, which agree once `""` is treated as NULL)

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| taxonomy | varchar(20) | PK | No | Rulebook the tag belongs to: `us-gaap`, `dei`, `srt`, `ffd`, `ecd`, `invest` | Key under `facts` | `us-gaap` |
| tag | varchar(255) | PK | No | XBRL tag name (longest is 169 characters) | Key under the taxonomy | `NetIncomeLoss` |
| label | varchar(255) | | Yes | Short readable name; `""` or missing → NULL (338 copies) | `<tag>.label` | `Net Income (Loss) Attributable to Parent` |
| description | text | | Yes | Full definition; `""` or missing → NULL | `<tag>.description` | `The portion of profit or loss for the period, net of income taxes, which is attributable to the parent.` |

---

## `fact`
**Grain:** one row per reported number (one value, for one period, in one filing) · **PK:** `fact_id` · **UK:** the seven columns marked UK · **Source:** companyfacts `facts.<taxonomy>.<tag>.units.<unit>[]` · **Rows:** 482,593

Example row: JPMorgan's net income for Q3 2026, from its 10-Q.

| Column | Type | Key | Null? | Description | Source | Example |
|---|---|---|---|---|---|---|
| fact_id | bigint | PK | No | Surrogate ID, numbered in key order so reruns give the same IDs | Generated | `1` |
| cik | varchar(10) | UK, FK → company.cik | No | The bank (number zero-padded to 10 digits) | `cik` | `0000019617` |
| taxonomy | varchar(20) | UK, FK → concept | No | Rulebook of the tag | Key under `facts` | `us-gaap` |
| tag | varchar(255) | UK, FK → concept | No | Metric reported | Key under the taxonomy | `NetIncomeLoss` |
| unit | varchar(30) | UK | No | Unit of `value`. Mostly `USD` (439,065), `shares`, `USD/shares`, `pure` (ratio); a few filer-made units kept as reported | Key under `units` | `USD` |
| period_start | date | UK | Yes | Start of the period covered. **NULL = point-in-time value** (balances like `Assets`): 217,082 rows | `start` | `2026-07-01` |
| period_end | date | UK | No | End of the period, or the "as of" date for point-in-time values | `end` | `2026-09-30` |
| accession_number | varchar(20) | UK, FK → filing | No | Filing that reported the number. Only 19% match a filing until `filings.files` is ingested | `accn` | `0001628280-26-069523` |
| value | decimal(28,6) | | No | The reported number, in `unit`. Can be negative (losses) | `val` | `15305000000` |
| fiscal_year | int | | Yes | Fiscal year **of the filing**, not of the period. `0` → NULL | `fy` | `2026` |
| fiscal_period | varchar(2) | | Yes | Fiscal period **of the filing**: `Q1`–`Q4`, `FY`. `""` → NULL | `fp` | `Q3` |
| form | varchar(20) | FK → form_type.form | No | Form of the filing that reported the number | `form` | `10-Q` |
| filed_date | date | | No | Date that filing was filed | `filed` | `2026-11-03` |
| frame | varchar(10) | | Yes | SEC calendar label for the period (`CY2026Q3` = calendar quarter; `I` suffix = point in time; `CY2025` = year). NULL when the SEC did not assign one (296,823 rows, usually repeats or year-to-date figures) | `frame` | `CY2026Q3` (Assets: `CY2026Q3I`) |

**Watch out:** never add `value`s with different `unit`s together, and don't use `fiscal_year`/`fiscal_period` to find the period a number covers. Use `period_start`/`period_end`: a 2010 10-K (fiscal_year 2009) also reports 2007 profit.


---

# Business Questions and Open Items

This section ties the tables above to the questions and records everything still open: data sources still needed, a numerical summary of the data, outliers, and known gaps. Numbers are from the 2026-12-01 pull across all 10 banks.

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
| 9 | What did each bank earn in the client's fiscal years 2025 and 2026? | `fact` + business calendar (not yet in Silver) | `period_end`, quarterly profit from Q1 |

Every question can be answered from the six Silver tables except question 9, which also needs the business calendar.

## Additional data sources

The two SEC endpoints are not enough on their own. Three more sources are needed:

| Source | Why it's needed | Questions | Status |
|---|---|---|---|
| **Calendar API** | The fiscal year runs July to June and has its own holidays. Only the calendar can say which client fiscal year a quarter belongs to | 9 | Not released. Will be ingested to Bronze and added to Silver when it is |
| **Older SEC filings** (`filings.files`, same SEC API) | `filings.recent` only holds the latest year or 1,000 filings, whichever is more. The other files (listed in each submissions file) hold the rest, back to 1994 | 6, 7 | Not downloaded yet. Need to make more API calls |
| **SEC forms list** (sec.gov/forms) | The data has form codes (`424B2`, `10-Q`) but no descriptions | 7 | Entered by hand into `reference/form_types.csv` |

## Numerical fields summary

**Facts:** 482,593 reported numbers; 40,397 to 64,309 per bank; 650 to 1,049 tags per bank. `period_end` ranges from 2006-11-30 to 2026-12-01; 67% of facts end in 2015 or later. `filed_date` ranges from 2009-08-05 to 2026-12-01.

`value` by unit (the four main units; 98% of facts):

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
| About 3 months | 97,132 |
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

**How outliers will be handled.** Silver will keep every value **exactly as reported**. Silver is the trustworthy copy of the source, and "fixing" a number would mean inventing one. Instead:
- The Silver quality step logs any value outside a sanity range for the tags the questions use (e.g. `Assets` ≤ 0, `EarningsPerShareDiluted` outside −100 to 100).
- Gold excludes flagged values when it builds the answer tables.

None of the errors above affect the questions as scoped: the shares and compensation tags aren't used, and the Bank of America `Assets` = 0 row is from 2008, before the 2015 scope.

## Open items

1. **Older filings not ingested.** `filings.recent` covers about one year for JPMorgan, Bank of America, Wells Fargo, Citigroup, Goldman Sachs and Morgan Stanley, and 4 to 6 years for the other four. Until the 239 extra files are downloaded, only 93,585 of 482,593 facts (19%) find their filing, and questions 6 and 7 have little history.
2. **Truist's profit tag.** `NetIncomeLoss` stops in 2009 for Truist; it now reports `ProfitLoss` and `NetIncomeLossAvailableToCommonStockholdersBasic`. Gold needs a per-bank profit tag mapping (questions 1, 3, 9).
3. **Revenue tags differ by bank.** `Revenues` is missing for Truist and Goldman Sachs and stops in 2020 (Wells Fargo) and 2015 (Morgan Stanley). `RevenuesNetOfInterestExpense` covers JPMorgan, Wells Fargo, Goldman Sachs and Morgan Stanley. Truist has no revenue tag in 2026. Gold needs a revenue mapping (questions 4, 8).
4. **Interest expense tag.** `InterestExpense` stops in 2024 for 9 banks; `InterestExpenseOperating` covers all 10 through 2026. Both cover 2022–2023, the window question 8 asks about; pick one and use it for every bank.
5. **Citigroup's 2026 quarterly numbers are missing.** Citigroup filed 10-Qs on 2026-05-07, 2026-08-06 and 2026-11-05, but companyfacts holds no numbers from them in any of the three pulls (its latest 10-K, filed 2026-02-20, is there). Question 1 will be missing Citigroup's 2026 Q1–Q3 unless a later pull includes them.
6. **Form descriptions.** 57 form codes need descriptions entered by hand from sec.gov/forms.
7. **Business calendar.** Question 9 waits on the calendar API (see Additional data sources).
