# Magpie

A column-store SQL database written in pure Lean, with a query engine that is proven correct. It aims to be a small, single-machine take on ClickHouse.

This is the first version. It loads CSV files and answers queries from the terminal. It is written to be clearly right, not fast: see [Speed](#speed).

## Use it

Install Lean with [elan](https://github.com/leanprover/elan), then:

```sh
lake build
alias magpie="$PWD/.lake/build/bin/magpie"
```

Describe the table in a file, for example `visits.sql`. Every column must be `NOT NULL`:

```sql
CREATE TABLE visits (
  id BIGINT NOT NULL,
  day DATE NOT NULL,
  page TEXT NOT NULL
);
```

Load a CSV file without a header line, and ask questions:

```sh
magpie load --schema visits.sql visits.csv
magpie query "SELECT page, COUNT(*) AS n FROM visits GROUP BY page ORDER BY n DESC LIMIT 10"
```

Data goes in `./magpie-data` unless you pass `--db DIR`.

## SQL

- One table per query: `SELECT`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT`, `OFFSET`.
- `COUNT`, `COUNT(DISTINCT x)`, `SUM`, `AVG`, `MIN`, `MAX`.
- `LIKE`, `IN`, `BETWEEN`, `IS NULL`, `CASE`, `+ - *`, `length`, `extract`, `date_trunc`.
- Column types: `SMALLINT`, `INTEGER`, `BIGINT`, `DATE`, `TIMESTAMP`, `TEXT`, `VARCHAR`, `CHAR`.

Numbers are exact. Sums never overflow, and averages are kept as fractions and rounded only when printed. `length` counts bytes, as in ClickHouse.

Not there yet: joins, subqueries, stored nulls, decimals, regular expressions, and adding rows to a table that exists.

## What is proven

Lean checks these on every build, for every query and every table:

- The engine's answer equals the answer defined in [`Magpie/Engine/Spec.lean`](Magpie/Engine/Spec.lean), a short definition of grouping and aggregates meant to be read.
- `ORDER BY` returns the same rows it was given, in the order asked for.
- `LIKE` matches exactly the texts its pattern describes.

The definition shares filtering, expressions, `OFFSET` and `LIMIT` with the engine, so those are only as right as they read. The SQL parser, the planner, CSV loading, files on disk and date arithmetic are tested, not proven.

## ClickBench

[ClickBench](https://github.com/ClickHouse/ClickBench) is ClickHouse's public database benchmark. These scripts use the first million lines of its data and need Python and ClickHouse:

```sh
bench/fetch.sh   # download the sample and load it
bench/check.py   # compare every answer with ClickHouse's
bench/time.py    # time both
```

Magpie answers 42 of the 43 queries, and all 42 match ClickHouse. Query 29 needs regular expressions.

### Speed

On an Apple M5 with that sample, the 42 queries take 17.6 seconds in total, against 0.2 seconds for ClickHouse on all ten cores. Magpie uses one core and builds every value it looks at. Making it fast, while proving the answers stay the same, comes next.
