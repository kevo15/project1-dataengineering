# Big Bank Financials Pipeline (SEC EDGAR)

A data pipeline that pulls financial data for the ten largest U.S. banks from the SEC's public EDGAR API, moves it through a medallion architecture (Bronze → Silver → Gold), and loads it into SQL Server so analysts can compare the banks.

**Client:** a stock research team that compares the ten largest U.S. banks and today copies numbers out of PDF reports by hand.

**Banks:** JPMorgan Chase, Bank of America, Wells Fargo, Citigroup, Goldman Sachs, Morgan Stanley, U.S. Bancorp, PNC Financial, Truist Financial, Capital One.

## Design documents

| Document | What's in it |
|---|---|
| **[Silver layer design (ERD checkpoint)](docs/ERD/)** | Start here. ERD, data model, data dictionary, business questions, additional data sources, cleaning rules, outliers, open items |
| [Project brief](docs/08_sec_edgar_bank_financials.md) | The client, the API, suggested scope and the nine business questions |

## Data source

| | |
|---|---|
| API | SEC EDGAR, `https://data.sec.gov` ([docs](https://www.sec.gov/search-filings/edgar-application-programming-interfaces)) |
| Endpoints | **companyfacts:** every tagged number a company has reported · **submissions:** company profile and list of filings |
| Sign-in | No key; every request must send a `User-Agent` header identifying the requester |
| Limit | 10 requests per second (the pipeline uses 5) |
| Additional sources | Client business calendar API (not yet released), older SEC filing files, SEC forms list. See [Additional data sources](docs/ERD/silver_data_dictionary.md#additional-data-sources) |

## Pipeline

| Step | Notebook | Reads | Writes | Status |
|---|---|---|---|---|
| 1 | `ingestion.ipynb` | SEC EDGAR API | `data/bronze/` | Done: three pulls saved |
| 2 | `bronzeToSilver.ipynb` | Bronze | `data/silver/` | Designed ([ERD](docs/ERD/)); not built yet |
| 3 | `silverToGold.ipynb` | Silver | `data/gold/` | Not started |
| 4 | `goldToSQL` | Gold | SQL Server | Not started |
| 5 | SQL analysis + analytics notebook | SQL Server views | Answers and charts | Not started |

`explore.ipynb` is a scratch notebook used to explore the raw data and test the Silver design (keys, fill rates, links between endpoints). It is not part of the pipeline.

## Project layout

```
Project1/
├── ingestion.ipynb          # Step 1: API -> Bronze
├── explore.ipynb            # Exploration of the Bronze data
├── docs/
│   ├── ERD/                 # Silver layer design (checkpoint deliverables)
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
