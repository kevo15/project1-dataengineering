"""Shared helpers for every pipeline notebook: settings from .env and the transformation log.

Every notebook does the same three things with the log:

    from pipeline_utils import get_setting, start_run, log_event, finish_run

    start_run("ingestion")                       # logs "Run started", returns the run ID
    log_event("companyfacts.CIK0000019617", "GET ... -> 200, 8.6 MB",
              output="data/bronze/...json", rows_out=1)
    finish_run()                                 # logs "Run finished" with the final status

The log is one CSV, logs/transformation_log.csv. Rows are only ever appended; it is never cleared.
"""

import csv
import getpass
import os
from datetime import datetime
from pathlib import Path

from dotenv import load_dotenv

PROJECT_ROOT = Path(__file__).resolve().parent
LOG_PATH = PROJECT_ROOT / "logs" / "transformation_log.csv"

LOG_COLUMNS = ["timestamp", "run_id", "stage", "step", "input", "output", "action",
               "rows_in", "rows_out", "status", "performed_by"]

# Statuses a step can have. "error" means the step failed; the run then finishes as "failed".
STATUSES = {"ok", "retry", "skipped", "warning", "error"}

load_dotenv(PROJECT_ROOT / ".env")

# The run currently being logged. Set by start_run(), cleared by finish_run().
_run = {"run_id": None, "stage": None, "errors": 0, "warnings": 0}


# ---------------------------------------------------------------- settings

def get_setting(name, default=None):
    """Read a setting from .env (or the environment). With no default, a missing setting is an error."""
    value = os.getenv(name)
    if value is None or value.strip() == "":
        if default is None:
            raise ValueError(f"{name} is missing from .env (see .env.example)")
        return default
    return value.strip()


def performed_by():
    """Who ran the pipeline: PERFORMED_BY from .env, else the Windows/OS user name. Never typed into code."""
    return get_setting("PERFORMED_BY", default=getpass.getuser())


# ---------------------------------------------------------------- run log

def new_run_id():
    """A run ID from the start time, e.g. 2026-12-11T093000. Sorts as text in time order."""
    return datetime.now().strftime("%Y-%m-%dT%H%M%S")


def _write_row(row):
    LOG_PATH.parent.mkdir(parents=True, exist_ok=True)
    is_new = not LOG_PATH.exists() or LOG_PATH.stat().st_size == 0
    with open(LOG_PATH, "a", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=LOG_COLUMNS)
        if is_new:
            writer.writeheader()
        writer.writerow(row)


def log_event(step, action, input="", output="", rows_in=None, rows_out=None, status="ok"):
    """Append one row to the log for the current run.

    step     what part of the stage this is, e.g. "companyfacts.CIK0000019617" or "fact"
    action   what happened, in words, e.g. "Removed 3,246 repeated reports"
    input    what was read (file, folder or URL)
    output   what was written
    rows_in, rows_out   counts, when they apply
    status   one of: ok, retry, skipped, warning, error
    """
    if _run["run_id"] is None:
        raise RuntimeError("Call start_run(stage) before log_event()")
    if status not in STATUSES:
        raise ValueError(f"status must be one of {sorted(STATUSES)}, not {status!r}")
    if status == "error":
        _run["errors"] += 1
    elif status == "warning":
        _run["warnings"] += 1

    _write_row({
        "timestamp": datetime.now().isoformat(timespec="seconds"),
        "run_id": _run["run_id"],
        "stage": _run["stage"],
        "step": step,
        "input": str(input),
        "output": str(output),
        "action": action,
        "rows_in": "" if rows_in is None else int(rows_in),
        "rows_out": "" if rows_out is None else int(rows_out),
        "status": status,
        "performed_by": performed_by(),
    })


def start_run(stage, run_id=None, input=""):
    """Start logging a run of one stage (ingestion, silver, gold, sql). Returns the run ID.

    Pass run_id to reuse an existing one, e.g. when ingestion resumes an incomplete pull.
    """
    _run.update(run_id=run_id or new_run_id(), stage=stage, errors=0, warnings=0)
    log_event("run", "Run started", input=input)
    return _run["run_id"]


def finish_run(status=None, action=""):
    """Log the end of the run with its final status, then close it. Returns that status.

    With no status given: "failed" if any step logged an error, "ok" otherwise.
    """
    if _run["run_id"] is None:
        raise RuntimeError("No run in progress: call start_run(stage) first")
    final = status or ("failed" if _run["errors"] else "ok")
    summary = f"Run finished: {final} ({_run['errors']} errors, {_run['warnings']} warnings)"
    _write_row({
        "timestamp": datetime.now().isoformat(timespec="seconds"),
        "run_id": _run["run_id"],
        "stage": _run["stage"],
        "step": "run",
        "input": "",
        "output": "",
        "action": f"{summary}. {action}" if action else summary,
        "rows_in": "",
        "rows_out": "",
        "status": "ok" if final == "ok" else "error",
        "performed_by": performed_by(),
    })
    _run.update(run_id=None, stage=None, errors=0, warnings=0)
    return final
