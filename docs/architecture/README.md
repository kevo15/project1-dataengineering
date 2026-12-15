# Architecture

How data will move from the SEC EDGAR API (and the client's business calendar CSV) through Bronze, Silver and Gold into SQL Server, and on to views, SQL analysis and charts. All five steps exist today.

![Architecture diagram](architecture.png)

- Editable source: [`architecture.dbml`](architecture.dbml) (paste into dbdiagram.io, the same as the [Silver](../ERD/silver/silver_erd.md) and [Gold](../ERD/gold/gold_erd.md) ERDs)
- Image: [`architecture.png`](architecture.png) (exported from dbdiagram.io)

**How to read this diagram.** I wasn't sure which tool to build the architecture diagram in, so I used dbdiagram.io, the same tool as the Silver and Gold ERDs. dbdiagram is made for database diagrams, so I drew the pipeline with its database features to keep the work simple:
- Each "table" is a part of the pipeline (source, notebook, data layer, database, output, log).
- Its rows are what that part holds or does.
- The connections are drawn with foreign-key references, because that is how dbdiagram draws lines. Here they only show data flowing from one step to the next, left to right. They are not real foreign keys.
- The Third Row represents stages: Sources → Bronze → Silver → Gold → SQL Server and outputs, with the transformation log underneath.

**After a design change:** I'll edit `architecture.dbml`, paste it into dbdiagram.io, rearrange, then Export a new `architecture.png`.

## Steps

| Step | Notebook / script | Reads | Writes | Status |
|---|---|---|---|---|
| 1 | `ingestion.ipynb` | SEC EDGAR API (`companyfacts`, `submissions`, `filings.files`); business calendar CSV (copied unchanged) | `data/bronze/<source>/<endpoint>/<pull_id>/` + `data/bronze/_manifests/<pull_id>.json` | Built: logging, manifests, resume, `filings.files`, calendar copy |
| 2 | `bronzeToSilver.ipynb` | Every complete Bronze pull, `reference/form_types.csv` | `data/silver/<table>.parquet` (6 SEC tables + `calendar_day`) | Built: reads complete pulls, newest pull wins, cleans the calendar, quality checks before writing ([Silver ERD](../ERD/silver/silver_erd.md), [data dictionary](../ERD/silver/silver_data_dictionary.md)) |
| 3 | `silverToGold.ipynb` | Silver, `reference/measure_tag_map.csv` | `data/gold/<table>.parquet` (star schema, 10 tables) | Built: one value per period, Q4 calculated, ratios, quality checks before writing ([Gold ERD](../ERD/gold/gold_erd.md)) |
| 4 | `goldToSQL.ipynb` | Gold files | SQL Server `BankFinancials` (tables, lookups, views) | Built: drop-and-recreate load in one transaction, row counts compared with the files, views created from `sql/views.sql` |
| 5 | `sql/analysis.sql`, `analytics.ipynb` | SQL Server views | Answers (SQL) and charts (Python, views only) | Built: 9 queries in `sql/analysis.sql`, and a chart and written answer per question in `analytics.ipynb` |
| all | every step | | `logs/transformation_log.csv` (appended, never cleared) | Working: written by steps 1 to 4 |

## Design decisions the diagram shows

| Decision | Why |
|---|---|
| Each notebook reads one layer and writes the next | Each stage can be run, re-run and checked on its own |
| Bronze is append-only, one folder per pull | Raw data is never lost; a pull can be replayed; Silver can always be rebuilt |
| Silver and Gold are replaced on every run | Re-running gives the same result (idempotent) |
| Hand-made reference files live in Git (`reference/`) | Form descriptions and tag choices are reviewable decisions, not hidden code |
| Secrets only in `.env` | No keys, emails or server names in notebooks or GitHub |
| Analytics reads views, never Gold files | One source of truth for answers: the database the analysts use |
| One log for every step | Any number is traceable back to the API call that produced it |
| Business calendar CSV goes through Bronze like the API data | It is treated like any other source: copied unchanged to Bronze, cleaned in Silver (`calendar_day`), and joined in Gold via `dim_date` |
