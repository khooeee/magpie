"""Run SQL on Magpie and on ClickHouse over the same data."""

import os
import pathlib
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAGPIE = pathlib.Path(os.environ.get("MAGPIE", ROOT / "build/magpie")).resolve()


def queries(data):
    """The ClickBench queries, in order, without their semicolons."""
    lines = (data / "queries.sql").read_text().splitlines()
    return [line.strip().rstrip(";") for line in lines if line.strip()]


def magpie_command(data, sql, *options):
    return [MAGPIE, "query", "--db", data / "db", "--tsv", *options, sql]


def clickhouse_command(data, sql, *options):
    """Only one ClickHouse process may use a data folder at a time."""
    return ["clickhouse", "local", "--path", data / "clickhouse",
            "--session_timezone", "UTC", *options, "--query", sql]


def magpie(data, sql, *options):
    return subprocess.run(magpie_command(data, sql, *options), capture_output=True, text=True)


def clickhouse(data, sql, *options):
    return subprocess.run(clickhouse_command(data, sql, *options), capture_output=True, text=True)


class Running:
    """A command whose lines can be read while it runs."""

    def __init__(self, name, command):
        self.name = name
        self.errors = tempfile.TemporaryFile()
        self.process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=self.errors)
        self.lines = self.process.stdout

    def error(self):
        """Once all its lines are read: None if it went well, otherwise what it said."""
        if self.process.wait() == 0:
            return None
        self.errors.seek(0)
        return f"{self.name}: {self.errors.read().decode().strip() or f'exit status {self.process.returncode}'}"

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.process.kill()
        self.process.wait()
        self.lines.close()
        self.errors.close()


def load_clickhouse(data):
    """Load the same CSV into ClickHouse, once."""
    if (data / "clickhouse").exists():
        return
    create = (data / "create.sql").read_text().strip().rstrip(";")
    csv = next(file for file in (data / "hits.csv", data / "hits.csv.gz") if file.exists())
    done = clickhouse(data, f"{create} ENGINE = MergeTree ORDER BY tuple(); "
                            f"INSERT INTO hits FROM INFILE '{csv}' FORMAT CSV")
    if done.returncode != 0:
        raise SystemExit(done.stderr)
