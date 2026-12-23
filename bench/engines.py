"""Run SQL on Magpie and on ClickHouse over the same data."""

import os
import pathlib
import subprocess
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAGPIE = pathlib.Path(os.environ.get("MAGPIE", ROOT / "build/magpie")).resolve()

# Only one ClickHouse process may use a data folder at a time.
CLICKHOUSE_LOCK = threading.Lock()


def queries(data):
    """The ClickBench queries, in order, without their semicolons."""
    lines = (data / "queries.sql").read_text().splitlines()
    return [line.strip().rstrip(";") for line in lines if line.strip()]


def magpie(data, sql, *options):
    return subprocess.run(
        [MAGPIE, "query", "--db", data / "db", "--tsv", *options, sql],
        capture_output=True, text=True)


def clickhouse(data, sql, *options):
    with CLICKHOUSE_LOCK:
        return subprocess.run(
            ["clickhouse", "local", "--path", data / "clickhouse",
             "--session_timezone", "UTC", *options, "--query", sql],
            capture_output=True, text=True)


def load_clickhouse(data):
    """Load the same CSV into ClickHouse, once."""
    if (data / "clickhouse").exists():
        return
    create = (data / "create.sql").read_text().strip().rstrip(";")
    done = clickhouse(data, f"{create} ENGINE = MergeTree ORDER BY tuple(); "
                            f"INSERT INTO hits FROM INFILE '{data / 'hits.csv'}' FORMAT CSV")
    if done.returncode != 0:
        raise SystemExit(done.stderr)
