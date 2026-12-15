# Big Bank Financials Pipeline (SEC EDGAR)

A data pipeline that pulls financial data for the ten largest U.S. banks from the SEC's public EDGAR API, moves it through a medallion architecture (Bronze → Silver → Gold), and loads it into SQL Server so analysts can compare the banks.

**Client:** a stock research team that compares the ten largest U.S. banks and today copies numbers out of PDF reports by hand.

**Banks:** JPMorgan Chase, Bank of America, Wells Fargo, Citigroup, Goldman Sachs, Morgan Stanley, U.S. Bancorp, PNC Financial, Truist Financial, Capital One.

## Design documents

| Document | What's in it |
|---|---|
| **[Solution Design Document](docs/SDD.md)** | Start here. Data summary, cleaning methodology, architecture, Silver and Gold models, folder layout, and which client questions are answered and how |
| [Architecture](docs/architecture/) | Diagram of the whole pipeline: sources → Bronze → Silver → Gold → SQL Server → views, analysis, charts; which notebook does each step |
| [Silver layer design](docs/ERD/silver/) | ERD, data model, data dictionary, business questions, additional data sources, cleaning rules, outliers, open items |
| [Gold layer design](docs/ERD/gold/) | Star schema ERD, data dictionary, Gold rules, data-check findings, question → table → view map |
| [Tag mapping](reference/measure_tag_map.csv) | Which SEC tag feeds each measure, per bank (draft) |
| [Project brief](docs/08_sec_edgar_bank_financials.md) | The client, the API, suggested scope and the nine business questions |

## Final submission

| Deliverable | Where | Status |
|---|---|---|
| Solution Design Document (with architecture diagram and Silver and Gold ERDs) | [`docs/SDD.md`](docs/SDD.md) | Version 1 written; updated for the built Silver and Gold layers (see its "Changes since approval") |
| ETL notebooks | `ingestion.ipynb`, `bronzeToSilver.ipynb`, `silverToGold.ipynb`, `goldToSQL.ipynb` | All four working |
| SQL scripts | `sql/views.sql` (views), `sql/analysis.sql` (answers) | Both written: 6 views, 9 queries |
| Analytics notebook (charts + written interpretation, reads views only) | `analytics.ipynb` | Built: a chart and a written answer per question |
| Presentation (client and API, architecture decisions, pipeline demo, key answers) | To be added | To build |

## Data source

| | |
|---|---|
| API | SEC EDGAR, `https://data.sec.gov` ([docs](https://www.sec.gov/search-filings/edgar-application-programming-interfaces)) |
| Endpoints | **companyfacts:** every tagged number a company has reported · **submissions:** company profile and list of filings |
| Sign-in | No key; every request must send a `User-Agent` header identifying the requester |
| Limit | 10 requests per second (the pipeline uses 5) |
| Additional sources | Client business calendar (`docs/business_calendar_from_hr.csv`), older SEC filing files, SEC forms list. See [Additional data sources](docs/ERD/silver/silver_data_dictionary.md#additional-data-sources) |

## Pipeline

| Step | Notebook | Reads | Writes | Status |
|---|---|---|---|---|
| 1 | `ingestion.ipynb` | SEC EDGAR API | `data/bronze/` | Built: logging, manifest per pull, resume, older filings, calendar copy |
| 2 | `bronzeToSilver.ipynb` | Bronze | `data/silver/` | Built: 7 tables, quality-checked before writing ([ERD](docs/ERD/silver/)) |
| 3 | `silverToGold.ipynb` | Silver | `data/gold/` | Built: 10 tables, quality-checked before writing ([ERD](docs/ERD/gold/)) |
| 4 | `goldToSQL.ipynb` | Gold | SQL Server | Built: 10 tables and 6 views, row counts checked against the files |
| 5 | SQL analysis + analytics notebook | SQL Server views | Answers and charts | Built |

`explore.ipynb` explores the raw Bronze data and the business calendar: keys, fill rates, a numerical summary, outliers, filing timing, Gold design checks, calendar problems and pull sizes. It is not part of the pipeline.

## Project layout

```
Project1/
├── ingestion.ipynb          # Step 1: API -> Bronze
├── explore.ipynb            # Exploration of the Bronze data
├── docs/
│   ├── architecture/        # Pipeline architecture diagram
│   ├── ERD/
│   │   ├── silver/          # Silver ERD, data dictionary, API samples
│   │   └── gold/            # Gold ERD, data dictionary
│   └── 08_sec_edgar_bank_financials.md   # Project brief
├── data/                    # Not in Git
│   └── bronze/sec_edgar/
│       ├── companyfacts/<pull_id>/CIK##########.json
│       └── submissions/<pull_id>/CIK##########.json
├── logs/                    # Transformation log
├── sql/                     # SQL scripts (later)
├── requirements.txt
└── .env.example             # Template for settings kept out of Git
```

Each run of `ingestion.ipynb` writes a new `<pull_id>` folder named after the time it started (e.g. `2026-12-01T093846`), so earlier pulls are never overwritten.

## How to run

Requires Python 3.14 on Windows (`pandas` is pinned to 3.1.1).

1. **Create the environment and install packages:**
   ```
   python -m venv .venv
   .venv\Scripts\activate
   pip install -r requirements.txt
   ```
2. **Add your settings:** copy `.env.example` to `.env` and fill in:
   - `SEC_USER_AGENT`: your name and email, which the SEC requires on every request
   - `PERFORMED_BY`: your name, recorded in the transformation log

   `.env` is in `.gitignore` and is never committed.
3. **Pull the data:** open `ingestion.ipynb` and run all cells. It saves one companyfacts and one submissions file per bank into a new dated folder under `data/bronze/sec_edgar/`.
4. **Explore (optional):** run `explore.ipynb` top to bottom.

Later steps will be added here as they are built.
