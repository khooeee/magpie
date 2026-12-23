#!/usr/bin/env python3
"""Time the ClickBench queries on Magpie and ClickHouse, one at a time.

Usage: bench/time.py [DATA_DIR]. Shows the better of the second and third of three
runs, which ClickBench calls the hot run.
"""

import pathlib
import sys

import engines


def magpie_ms(data, sql):
    times = []
    for _ in range(3):
        done = engines.magpie(data, sql, "--time")
        if done.returncode != 0:
            if "function 'regexp_replace' is not supported yet" in done.stderr:
                return None
            raise SystemExit(done.stderr or f"Magpie exited with status {done.returncode}")
        times.append(float(done.stderr.split()[0]))
    return min(times[1:])


def clickhouse_ms(data, sql):
    done = engines.clickhouse(data, ";".join([sql] * 3), "--time", "--format", "Null")
    done.check_returncode()
    return min(float(t) for t in done.stderr.split()[1:]) * 1000


def main():
    data = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "data").resolve()
    engines.load_clickhouse(data)
    totals = [0.0, 0.0]
    print("query  Magpie ms  ClickHouse ms")
    for i, sql in enumerate(engines.queries(data)):
        ours, theirs = magpie_ms(data, sql), clickhouse_ms(data, sql)
        if ours is None:
            print(f"{i + 1:5}  {'-':>9}  {theirs:13.0f}")
            continue
        totals[0] += ours
        totals[1] += theirs
        print(f"{i + 1:5}  {ours:9.0f}  {theirs:13.0f}", flush=True)
    print(f"total  {totals[0]:9.0f}  {totals[1]:13.0f}")


if __name__ == "__main__":
    main()
