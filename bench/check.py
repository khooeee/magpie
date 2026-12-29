#!/usr/bin/env python3
"""Check Magpie's answers to the ClickBench queries against ClickHouse's.

Usage: bench/check.py [DATA_DIR] [--as-written]. Each query runs twice: as written, and
without LIMIT and OFFSET so that every row is compared, unless --as-written leaves that out.
Both get extra sort keys, because ClickBench leaves the order of tied rows open.
"""

import itertools
import math
import pathlib
import re
import sys

import engines

ESCAPES = {"b": "\b", "f": "\f", "r": "\r", "n": "\n", "t": "\t", "0": "\0"}


def unescape(cell):
    return re.sub(r"\\(.)", lambda m: ESCAPES.get(m[1], m[1]), cell)


def cells(line):
    return [unescape(cell) for cell in line.decode().rstrip("\n").split("\t")]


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
    """None when the answers agree, otherwise what went wrong. Answers may be too long to hold in memory."""
    # ClickHouse adds up averages in 64 bits, which overflows for large IDs.
    exact = re.sub(r"\bAVG\((\w+)\)", r"AVG(toInt128(\1))", sql)
    command = engines.clickhouse_command(data, exact, "--format", "TabSeparatedWithNamesAndTypes")
    with (engines.Running("Magpie", engines.magpie_command(data, sql)) as ours,
          engines.Running("ClickHouse", command) as theirs):
        _, kinds = theirs.lines.readline(), cells(theirs.lines.readline())
        for i, (a, b) in enumerate(itertools.zip_longest(ours.lines, theirs.lines)):
            if a == b:
                continue
            if a is None or b is None:
                short = ours if a is None else theirs
                return short.error() or f"{short.name} has only {i} rows"
            mine, expected = cells(a), cells(b)
            if len(mine) != len(expected) or not all(map(same, mine, expected, kinds)):
                return f"row {i + 1} differs:\n  Magpie     {mine}\n  ClickHouse {expected}"
        return ours.error() or theirs.error()


def main():
    folders = [arg for arg in sys.argv[1:] if arg != "--as-written"]
    ways = (False, True) if folders == sys.argv[1:] else (False,)
    data = pathlib.Path(folders[0] if folders else "data").resolve()
    engines.load_clickhouse(data)
    sqls = engines.queries(data)
    good = 0
    for i, sql in enumerate(sqls):
        problems = list(filter(None, (compare(data, with_ties_broken(sql, every)) for every in ways)))
        good += not problems
        if problems:
            print(f"query {i + 1}: {sql[:100]}\n  {problems[0][:600]}", flush=True)
    print(f"{good} of {len(sqls)} queries match ClickHouse")
    return 0 if good == len(sqls) else 1


if __name__ == "__main__":
    sys.exit(main())
