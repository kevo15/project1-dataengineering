# Silver Layer Design (ERD Checkpoint)

Design of the Silver layer for the SEC EDGAR bank financials pipeline (10 banks, company facts + submissions endpoints).

| File | What's in it |
|---|---|
| [`silver_erd.md`](silver_erd.md) | **The data model.** ERD diagram, tables, relationships, why the model looks this way, what was trimmed, cleaning rules |
| [`silver_data_dictionary.md`](silver_data_dictionary.md) | **Every column** (type, key, nulls, source, example), then **[Business Questions and Open Items](silver_data_dictionary.md#business-questions-and-open-items)**: how each table answers the client's questions, additional data sources, numerical summary, outliers and errors, open items |
| [`silver_erd.png`](silver_erd.png) | ERD image (exported from dbdiagram.io) |
| [`silver_erd.dbml`](silver_erd.dbml) | Editable ERD source (paste into dbdiagram.io) |
| [`api_samples/`](api_samples/) | Small excerpts of the raw API responses, for comparing the raw shape with the Silver tables |
