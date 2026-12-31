# Magpie

Magpie is a single-machine column-store SQL database for Apple Silicon Macs. It loads CSV files and answers queries from the terminal. The query engine is written in [Rattle](https://github.com/punnerud/rattle-macos) and proved against a definition of what each query should return.

## Build and test

Install Xcode Command Line Tools and Homebrew. These commands build the database, check the proofs and run the tests. The first build also checks Rattle's standard library and can take several minutes.

```sh
brew install punnerud/rattle/rattle-macos
make check
alias magpie="$PWD/build/magpie"
```

Use `make` to rebuild just the database and its proofs. The tested Homebrew version is `2026.12.23.3`.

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

The result has two visits to `/a` and one to `/b`. CSV files have no header. Use `--db DIR` on both commands to change the default database folder, `./magpie-data`. Queries read only the columns they need, and a column only in the blocks where the conditions on others leave any rows. Where the length of a text is enough, as for `length(url)` or `url <> ''`, they don't unpack the text.

Each column has a file with its values and a small one that says where each block of 8,192 rows ends. A block is packed in whichever way takes the fewest bytes: the numbers as they are, in as few bits as they need, a list of the different ones, or runs of the same one. For text, the different values are listed once, and what they share is stored once. Ten million ClickBench rows take 1.1 GB instead of the 8.1 GB of their CSV file. A table that an earlier version stored has to be loaded again.

Use `query --tsv` for tab-separated output and `query --time` for elapsed milliseconds on standard error.

## SQL

- One table per query with `SELECT`, `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT` and `OFFSET`.
- `COUNT`, `COUNT(DISTINCT x)`, `SUM`, `AVG`, `MIN` and `MAX`.
- `LIKE`, `IN`, `BETWEEN`, `IS NULL`, `CASE`, `+ - *`, `length`, `extract` and `date_trunc`.
- `REGEXP_REPLACE` to keep one part of a text, as in `REGEXP_REPLACE(url, '^https?://([^/]+)/.*$', '\1')`.
- Stored types include `SMALLINT`, `INTEGER`, `BIGINT`, `DATE`, `TIMESTAMP`, `TEXT`, `VARCHAR` and `CHAR`. Columns must be `NOT NULL`.

Magpie uses checked 128-bit integers and exact fractions. The planner rejects queries that might exceed the numeric bounds, even if the particular data would fit. Averages are rounded to ten decimal places only when printed. `length` counts UTF-8 bytes. The `_` wildcard in `LIKE` consumes one character.

A `REGEXP_REPLACE` pattern has to start with `^` and end with `$`, and the replacement has to be one group, from `\1` to `\9`. A text that doesn't fit the pattern stays as it is. Patterns may use `.`, `[a-z]`, `[^/]`, `\d`, `\w`, `\s`, groups with `(...)` and `(?:...)`, `?` after anything, and `*` and `+` after a single character or set. Sets list ASCII characters only. Other replacements, `|`, `{2,3}` and lazy matching such as `*?` are unsupported.

Joins, subqueries, decimal literals, other regular expression functions and appending to existing tables are unsupported.

## What is proved

The build runs `rattle-mac --prove` on all six crates. The engine's [contract](engine/src/run.rt) says that for a given plan and in-memory table, any returned rows satisfy [IsAnswer](engine/specs/Answer.antt). The specification defines a group by selecting all rows with the same key. The implementation uses hash tables. Several threads each filter a share of the rows and group them a batch at a time: they hash the keys a column at a time, find each row's group and then update one aggregate after another. A thread that finds many groups only hashes the rest of its rows. With a `REGEXP_REPLACE` key it groups them all unless most rows make a new group, so that it works out each key only once, and not again for the next rows with the same stored text. The threads then spread their groups and those rows over 1,024 buckets by hash and put together a bucket at a time. If a query only counts rows, one with the same key as the one before it in its bucket joins it in a run, whose group is looked for once. At first the hashes alone find the groups of a bucket. Then each row's keys are compared with those of its group, many rows at once. If any of them differ, two keys have the same hash, and the bucket is done again, comparing keys for each row. Each thread keeps only as many of the first rows as the answer needs. Without `GROUP BY`, `COUNT(DISTINCT x)` counts the groups that the values make, bucket by bucket in the same way. With `GROUP BY` and enough rows, a first pass groups by the key and the value of a column together and marks one row of each such pair. The marks become an additional column, and the query adds them up instead of counting values. So a group with many values is shared out too. The contract is about the query and table as they were before that, and holds for any number of shares.

The proof covers reading values from columns in memory, evaluating expressions, `LIKE` and `REGEXP_REPLACE`, filtering, grouping, all six aggregates, sharing and merging that work, stable ordering, paging and projection. It includes the shortcuts for comparing a column with a number, testing a condition or comparing keys once for rows that share a stored text, totaling a column, looking for four bytes of a `LIKE` pattern at once, not going back in a `REGEXP_REPLACE` pattern where that can't help, leaving out keys that other keys decide, not comparing a number or a part of a time when the hashes and the other keys already show that it is the same, storing keys that are slow to work out, remembering them for the last 1,024 stored texts, going by the length of a text where that is enough, finding groups by their hashes and comparing keys later, taking in runs of rows with the same key, skipping a value that the row before also has in a distinct count, adding up marks instead of counting the values of each group and dropping rows that come too late for `LIMIT`, which goes by the counts alone for `ORDER BY COUNT(*) DESC`. It also checks that equal values hash alike. Calendar calculations are checked against the formulas in the specification.

Packing is proved too: whatever is packed comes back exactly, for every block of numbers or texts and whichever way it was packed. The [round trips](packing/src/round_trip.rt) say so in their contracts, and one says that the lengths of texts come back without the texts. That a table's blocks end up in the right files and rows is only tested. So is what happens to a damaged file, which gives an error or wrong values.

The proof of a query starts after parsing, planning and reading. Magpie first changes the query to go by the lengths of texts where it can, as if the table had a column with the lengths for each column of texts. Then it tests `WHERE` a block at a time. It splits the filter into the conditions that all have to be true and takes those on numbers first, then those on lengths, so that it reads a column of texts only where any rows are left. It reads the other columns at the rows that are left and runs the query on just those. Without `GROUP BY`, it first finds which rows to show and then reads the columns that are only shown, for a short answer only at those rows. A `GROUP BY` with a `LIMIT` but no `WHERE`, `ORDER BY` or `HAVING` asks only for the groups that appear first. If the first 4,096 rows have all of those, the keys in columns of numbers tell which rows may belong to them, and only those are read.

Each of these steps has a proved contract: changing the query, which [has the same answers](engine/src/measure.rt) on a table with the lengths, splitting the filter, testing a condition, finding the first groups and their rows, choosing rows and showing them. Another one covers [answering from the rows that are left](engine/src/left.rt): if a table has just the rows that the filter leaves, in the columns that the rest of the query needs, the answer is the one for the whole table. That the right blocks are tested and that the right rows and lengths are read is only tested. Rattle checks the surrounding crates for safety. Tests check SQL translation, including how a pattern is read, CSV loading, files and output formatting. The proofs allow a computation to stop without returning an answer. They rely on the specification, Rattle's toolchain, the runtime and the native compiler. They do not establish SQL standard compliance or verify the final machine code.

## ClickBench

The scripts need Python 3 and `clickhouse local`. [ClickBench](https://github.com/ClickHouse/ClickBench) supplies the schema, queries and data. The first million CSV lines contain 999,977 records because some fields span lines.

```sh
bench/fetch.sh
python3 bench/check.py
python3 bench/time.py
```

The comparison checks each query with and without paging, adding sort keys to resolve ties. **All 43 queries match ClickHouse** on this sample. The comparison reports any that differ and exits with status 1.

For a larger sample, name a folder and the number of lines. Ten million lines need about 11 GB of disk, most of it for the CSV file, and contain 9,999,505 records. All 43 queries match on these too.

```sh
bench/fetch.sh data/10m 10000000
python3 bench/check.py data/10m
python3 bench/time.py data/10m
```

The full benchmark has 99,997,497 records. The download stays compressed, so 50 GB of disk are enough: 17 GB for the file, 10 GB for Magpie's table and up to 23 GB for ClickHouse's, which shrinks to 9 GB later. Magpie loads it in under five minutes. All 43 queries match on it as written. Comparing every row would take about 90 GB of memory, so `--as-written` leaves that out.

```sh
bench/fetch.sh data/100m all
python3 bench/check.py data/100m --as-written
python3 bench/time.py data/100m
```

The query that needs the most memory there takes 6.5 GB, because it groups by a long column of texts and has no `WHERE`. With a `WHERE` that few rows pass, most take less than 0.4 GB.

### Optimized build

For timing, point `RATTLE_SRC` at an unpacked [rattle-macos source tree](https://github.com/punnerud/rattle-macos/tree/f6ec9c20317d82505750f3f04adf27eb33adcc8c). Its experimental LLVM backend compiles the exact intermediate program checked by the prover. Homebrew supplies the compiler and prover but omits this backend.

```sh
make optimized RATTLE_SRC=/path/to/rattle-macos
export MAGPIE="$PWD/build/magpie-o3"
bench/fetch.sh
python3 bench/check.py
python3 bench/time.py
```

Total time for the 43 queries on an Apple M5:

| Rows | Magpie, optimized | ClickHouse |
| --- | --- | --- |
| 1 million | **0.24 s** | **0.23 s** |
| 10 million | **1.6 s** | **1.1 s** |
| 100 million | **15.1 s** | **9.5 s** |

These are local sample measurements. Each total adds the faster of the second and third runs of each query. The totals for one and ten million rows are the middle ones of three such passes. Magpie times planning, column reads and execution before formatting. Both use all the cores.
