# Magpie

Magpie is a single-machine column-store SQL database for Apple Silicon Macs. It loads CSV files and answers queries from the terminal. The query engine is written in [Rattle](https://github.com/punnerud/rattle-macos) and proved against a definition of what each query should return.

## Build and test

Install Xcode Command Line Tools and Homebrew. These commands build the database, check the proofs and run the tests. The first build also checks Rattle's standard library and can take several minutes.

```sh
brew install punnerud/rattle/rattle-macos
make check
alias magpie="$PWD/build/magpie"
```

Use `make` to rebuild just the database and its proofs. The tested Homebrew version is `2026.12.22.1`.

## Load a table and query it

```sh
cat > visits.sql <<'SQL'
CREATE TABLE visits (
  id BIGINT NOT NULL,
  day DATE NOT NULL,
  page TEXT NOT NULL
);
SQL
printf '1,2024-01-31,/a\n2,2024-02-01,/b\n3,2024-02-01,/a\n' > visits.csv
magpie load --schema visits.sql visits.csv
magpie query "SELECT page, COUNT(*) AS n FROM visits GROUP BY page ORDER BY n DESC LIMIT 10"
```

The result has two visits to `/a` and one to `/b`. CSV files have no header. Use `--db DIR` on both commands to change the default database folder, `./magpie-data`. Each column has its own file, with a second file of offsets for text. Queries read only the columns they need.

Use `query --tsv` for tab-separated output and `query --time` for elapsed milliseconds on standard error.

## SQL

- One table per query with `SELECT`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT` and `OFFSET`.
- `COUNT`, `COUNT(DISTINCT x)`, `SUM`, `AVG`, `MIN` and `MAX`.
- `LIKE`, `IN`, `BETWEEN`, `IS NULL`, `CASE`, `+ - *`, `length`, `extract` and `date_trunc`.
- Stored types include `SMALLINT`, `INTEGER`, `BIGINT`, `DATE`, `TIMESTAMP`, `TEXT`, `VARCHAR` and `CHAR`. Columns must be `NOT NULL`.

Magpie uses checked 128-bit integers and exact fractions. The planner rejects queries that might exceed the numeric bounds, even if the particular data would fit. Averages are rounded to ten decimal places only when printed. `length` counts UTF-8 bytes. The `_` wildcard in `LIKE` consumes one character.

Joins, subqueries, decimal literals, regular expressions and appending to existing tables are unsupported.

## What is proved

The build runs `rattle-mac --prove` on all five crates. The engine's [contract](engine/src/run.rt) says that for a given plan and in-memory table, any returned rows satisfy [IsAnswer](engine/specs/Answer.antt). The specification defines a group by selecting all rows with the same key. The implementation uses a hash table and updates each group's aggregates in one pass.

The proof covers reading values from columns in memory, evaluating expressions and `LIKE`, filtering, grouping, all six aggregates, stable ordering, paging and projection. It also checks that equal values hash alike. Calendar calculations are checked against the formulas in the specification.

The proof starts after parsing, planning and reading the required columns. Rattle checks the surrounding crates for safety. Tests check SQL translation, CSV loading, files and output formatting. The proofs allow a computation to stop without returning an answer. They rely on the specification, Rattle's toolchain, the runtime and the native compiler. They do not establish SQL standard compliance or verify the final machine code.

## ClickBench

The scripts need Python 3 and `clickhouse local`. [ClickBench](https://github.com/ClickHouse/ClickBench) supplies the schema, queries and data. The first million CSV lines contain 999,977 records because some fields span lines.

```sh
bench/fetch.sh
python3 bench/check.py
python3 bench/time.py
```

The comparison checks each query with and without paging, adding sort keys to resolve ties. **42 of 43 queries match ClickHouse** on this sample. Query 29 needs `REGEXP_REPLACE`. The comparison reports it and exits with status 1 until all queries match.

### Optimized build

For timing, point `RATTLE_SRC` at an unpacked [rattle-macos source tree](https://github.com/punnerud/rattle-macos/tree/f6ec9c20317d82505750f3f04adf27eb33adcc8c). Its experimental LLVM backend compiles the exact intermediate program checked by the prover. Homebrew supplies the compiler and prover but omits this backend.

```sh
make optimized RATTLE_SRC=/path/to/rattle-macos
export MAGPIE="$PWD/build/magpie-o3"
bench/fetch.sh
python3 bench/check.py
python3 bench/time.py
```

On an Apple M5, the 42 supported queries took **7.75 seconds** in optimized Rattle, **28.04 seconds** in the [Lean reference](lean/) and **0.37 seconds** in ClickHouse. These are local sample measurements. Each total adds the faster of the second and third runs of each query. Magpie uses one core and times planning, column reads and execution before formatting. ClickHouse uses its default parallelism.

To reproduce the reference run with Lean installed, build it with `(cd lean && lake build && .lake/build/bin/magpie-test)` and run `MAGPIE=lean/.lake/build/bin/magpie python3 bench/time.py` over the same data.
