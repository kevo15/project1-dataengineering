# 08. Big Bank Financial Statements (SEC EDGAR)

| | |
|---|---|
| Domain | Capital markets, company reporting |
| APIs | 1 provider, 2 endpoints (SEC EDGAR: company facts and company submissions) |
| Key needed | No key, but every request must carry a `User-Agent` header that says who you are |
| Checked live | 2026-11-30 |

## Your client

A stock research team that compares the ten largest U.S. banks. Today an analyst copies numbers out of PDF reports by hand. They want a database instead.

## Background

Every company whose shares trade publicly in the U.S. must file reports with the Securities and Exchange Commission (SEC): a 10-Q each quarter and a 10-K each year. EDGAR is the SEC's filing system. Inside each report, every number (profit, total assets, deposits) is tagged with a standard name, and the SEC serves all those tagged numbers through an API.

## The API

| | |
|---|---|
| Base URL | `https://data.sec.gov` |
| Docs | <https://www.sec.gov/search-filings/edgar-application-programming-interfaces> |
| Access rules | <https://www.sec.gov/os/accessing-edgar-data> |
| Sign-in | No key. Send a `User-Agent` header with your name and email, for example `Jane Doe jane.doe@example.com`. A request with no User-Agent gets `403 Forbidden`. |
| Limit | 10 requests per second at most |
| Format | JSON, deeply nested |
| Paging | None. One request returns one whole company. |

Companies are identified by a CIK number, padded with zeros to 10 digits.

| Bank | CIK | Bank | CIK |
|---|---|---|---|
| JPMorgan Chase | 0000019617 | Morgan Stanley | 0000895421 |
| Bank of America | 0000070858 | U.S. Bancorp | 0000036104 |
| Wells Fargo | 0000072971 | PNC Financial | 0000713676 |
| Citigroup | 0000831001 | Truist Financial | 0000092230 |
| Goldman Sachs | 0000886982 | Capital One | 0000927628 |

Endpoint 1: every tagged number a company has ever reported

```
https://data.sec.gov/api/xbrl/companyfacts/CIK0000019617.json
```

Endpoint 2: the company's profile and its list of filings

```
https://data.sec.gov/submissions/CIK0000019617.json
```

What the raw data looks like. A number sits five levels down, at `facts` → `us-gaap` → tag name → `units` → `USD`:

```json
{"start": "2023-04-01", "end": "2023-06-30", "val": 14472000000,
 "accn": "0000019617-23-000432", "fy": 2023, "fp": "Q2", "form": "10-Q", "filed": "2023-08-03"}
```

The filing list is stored as columns, not rows:

```json
{"filings": {"recent": {"accessionNumber": ["0001213900-26-124635", "..."],
                        "filingDate": ["2026-11-30", "..."],
                        "form": ["424B2", "..."],
                        "reportDate": ["", "..."]}}}
```

## Suggested scope

The ten banks above, 10 to 15 tags each (for example `NetIncomeLoss`, `Assets`, `Deposits`, `Revenues`, `InterestExpense`, `EarningsPerShareDiluted`, `StockholdersEquity`), from 2015 onward. Each company's facts file is 6 to 9 MB and holds 650 to 1,040 different tags.

## Business questions

| # | Question | What has to happen first |
|---|---|---|
| 1 | What was each bank's profit in every quarter of the last 5 years? | Find the right profit tag for each bank, keep three-month periods only, remove repeated reports of the same period, calculate the fourth quarter. |
| 2 | Which banks grew total assets and deposits fastest? | Flatten the point-in-time items, keep one value per bank per quarter-end, compute growth. |
| 3 | How do the banks rank on return on assets and return on equity each year? | Line up annual profit with assets and equity for the same year-end, then divide. |
| 4 | How does revenue compare across banks? | Build a lookup that maps each bank's revenue tag to one common measure. |
| 5 | How have earnings per share changed year over year? | Annual values only, one per year, percent change. |
| 6 | How quickly does each bank file after a quarter ends? | Turn the filing columns into rows, keep 10-Q and 10-K forms, subtract period end from filing date. |
| 7 | How many of each important filing type does each bank submit per year? | Rows from the filing list, a lookup of form types, the bond paperwork excluded. |
| 8 | How did interest costs change as a share of revenue while interest rates rose in 2022 and 2023? | Clean quarterly values of two tags, lined up by bank and quarter. |
| 9 | What did each bank earn in your client's fiscal year 2025 (July 2024 to June 2025) and fiscal year 2026 (July 2025 to June 2026)? | Use the quarterly profit from question 1, including the fourth quarters you calculated. Look up each quarter's end date in the business calendar API to find its fiscal year, then add up four quarters. |
