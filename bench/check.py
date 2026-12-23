#!/usr/bin/env python3
"""Check Magpie's answers to the ClickBench queries against ClickHouse's.

Usage: bench/check.py [DATA_DIR]. Each query runs twice: as written, and without
LIMIT and OFFSET so that every row is compared. Both get extra sort keys, because
ClickBench leaves the order of tied rows open.
"""

import concurrent.futures
import math
import pathlib
import re
import sys

import engines

ESCAPES = {"b": "\b", "f": "\f", "r": "\r", "n": "\n", "t": "\t", "0": "\0"}


def unescape(cell):
    return re.sub(r"\\(.)", lambda m: ESCAPES.get(m[1], m[1]), cell)


def rows(text):
    return [[unescape(c) for c in line.split("\t")] for line in text.split("\n")[:-1]]


def with_ties_broken(sql, every_row):
    """Sort by every selected item after the query's own sort keys."""
    page = re.search(r"( LIMIT \d+)?( OFFSET \d+)?$", sql)
    body, page = sql[:page.start()], "" if every_row else page[0]
    selected = re.match(r"SELECT (.*?) FROM hits", sql)[1]
    count = 1 if selected == "*" else len(re.sub(r"\([^()]*\)", "", selected).split(","))
    if re.search(r"\([^()]*\(", selected):
        count = len(re.sub(r"\(([^()]|\([^()]*\))*\)", "", selected).split(","))
    keys = ", ".join(str(i + 1) for i in range(count))
    return f"{body}{', ' if ' ORDER BY ' in body else ' ORDER BY '}{keys}{page}"


def same(ours, theirs, kind):
    if ours == theirs:
        return True
    if "Float" not in kind:
        return False
    if ours == "NULL" or theirs == "nan":
        return ours == "NULL" and theirs == "nan"
    # Magpie prints averages to ten decimal places; ClickHouse uses doubles.
    return math.isclose(float(ours), float(theirs), rel_tol=1e-12, abs_tol=1e-10)


def compare(data, sql):
    """None when the answers agree, otherwise what went wrong."""
    ours = engines.magpie(data, sql)
    if ours.returncode != 0:
        return ours.stderr.strip() or f"Magpie exited with status {ours.returncode}"
    # ClickHouse adds up averages in 64 bits, which overflows for large IDs.
    exact = re.sub(r"\bAVG\((\w+)\)", r"AVG(toInt128(\1))", sql)
    theirs = engines.clickhouse(data, exact, "--format", "TabSeparatedWithNamesAndTypes")
    if theirs.returncode != 0:
        return "ClickHouse: " + theirs.stderr.strip()
    mine, (_, kinds, *expected) = rows(ours.stdout), rows(theirs.stdout)
    if len(mine) != len(expected):
        return f"{len(mine)} rows, but ClickHouse has {len(expected)}"
    for i, (a, b) in enumerate(zip(mine, expected)):
        if len(a) != len(b) or not all(map(same, a, b, kinds)):
            return f"row {i + 1} differs:\n  Magpie     {a}\n  ClickHouse {b}"
    return None


def main():
    data = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "data").resolve()
    engines.load_clickhouse(data)
    sqls = engines.queries(data)
    jobs = [with_ties_broken(q, every) for q in sqls for every in (False, True)]
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda sql: compare(data, sql), jobs))
    good = 0
    for i, sql in enumerate(sqls):
        problems = [p for p in results[2 * i:2 * i + 2] if p]
        good += not problems
        if problems:
            print(f"query {i + 1}: {sql[:100]}\n  {problems[0][:600]}")
    print(f"{good} of {len(sqls)} queries match ClickHouse")
    return 0 if good == len(sqls) else 1


if __name__ == "__main__":
    sys.exit(main())
