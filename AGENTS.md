# Magpie

Magpie is a column-store SQL database for ClickBench. Write the database in Rattle for Apple Silicon using [rattle-macos](https://github.com/punnerud/rattle-macos). Use AnTT for the proofs.

## Code map

- `magpie.crates` describes the command and its dependencies. `cli/src/` handles options, loading and query output.
- `magpie/src/` prepares a query, reads its columns and formats results. `filter.rt` tests `WHERE` a block at a time and `prepare.rt` reads the other columns where any rows are left.
- `sql/src/` turns SQL into a plan. Start at `parse_statement.rt` for parsing, `resolve.rt` for names and `plan.rt` for planning. `bind.rt`, `coerce.rt` and `size.rt` check types and numeric bounds. `regex.rt` reads `REGEXP_REPLACE` patterns.
- `storage/src/` loads CSV records in chunks and reads and writes column files. `builder.rt` packs a column's blocks as they fill up. `blocks.rt` opens a column's file and knows where its blocks are, and `piece.rt` says which rows of some blocks are wanted. `numbers.rt` and `texts.rt` read those rows of a column, and `lengths.rt` only the lengths of its texts, shared out among threads by `share.rt`. `window.rt` is a table that holds one block at a time. Change `FORMAT` in `files.rt` whenever tables are stored in another way.
- `packing/src/` packs a block of a column and unpacks it. `numbers.rt` picks one of three ways to pack numbers: `frame.rt` stores them in as few bits as they need, `listing.rt` lists the different ones and `runs.rt` finds runs. `texts.rt` packs texts, and `squeeze.rt` stores what they share once, with the steps that `steps.rt` finds. `round_trip.rt` states that everything comes back.
- `engine/src/` runs a plan over an in-memory table. Start at `left.rt`, which answers a query from the rows that its filter leaves, and `run.rt`. Expressions, aggregates and sorting each have their own module.
  - Text: `listed.rt` is a column of texts, where those that repeat are stored once. `like.rt` matches `LIKE` patterns and `regex.rt` finds the part that `REGEXP_REPLACE` keeps.
  - Lengths: before a query runs, `measure.rt` has it go by the lengths of texts where that is enough, and `lengths.rt` does so for an expression. With `n` columns, slot `n + i` holds the lengths of the texts in slot `i`.
  - Filtering: `scan.rt` finds the rows, `conditions.rt` splits a filter into its conditions, `select.rt` applies one of them and `once.rt` does so once for each stored text. `reads.rt` checks which columns an expression reads.
  - First rows of an answer: `best.rt` keeps as many as `LIMIT` needs. `choose.rt` finds them without `GROUP BY`, shared out among threads. With `GROUP BY` and a `LIMIT` but no `WHERE` or `ORDER BY`, `first.rt` finds the rows of the groups that appear first, and `magpie/src/prepare.rt` reads the other columns only there.
  - Grouping: `split.rt` shares out the work among threads and `share.rt` spreads rows and groups over buckets by hash, where `runs.rt` joins rows that have the same key if they are only counted. `fill.rt` puts together what the threads have for a bucket. `gather.rt` takes in a batch of rows, a bucket's runs or the groups of another thread. `repeats.rt` leaves out rows with the same key as the one before them where one of each is enough. `offer.rt` offers finished groups for the answer and `counts.rt` passes over those with low counts.
    - Finding groups: `hashes.rt` hashes keys a column at a time, `place.rt` finds the groups of many rows and `groups.rt` that of one. For a bucket they go by the hashes at first, and `alike.rt` then compares the keys of many rows at once. `keys.rt` compares keys and leaves out those that others decide. `told.rt` skips comparing a key that the hash tells. `slow.rt` works out a `REGEXP_REPLACE` key once per row, to be stored with its group, and `memo.rt` remembers it for the next rows with the same stored text.
    - Aggregates: `tally.rt` keeps one aggregate of many groups, `feed.rt` feeds it rows, `feed_runs.rt` runs of them, and `absorb.rt` takes in that of later groups. Without keys, `group.rt` handles the only group, `sum.rt` totals a whole column and `distinct.rt` counts different values by the groups that they make.
    - `COUNT(DISTINCT ..)` with keys: before a query runs, `recount.rt` turns it into a sum of marks if that pays, and `marks.rt` makes the marks.
  - `slots.rt` lists the columns to read once the filter was tested. Without `GROUP BY`, `magpie/src/prepare.rt` reads the columns that are only shown after it knows the rows.
- `engine/specs/Answer.antt` defines a correct answer. `engine/lemmas/` contains supporting facts. `engine/proofs/` connects them to the code. `packing/` has the same folders, and its specifications define what a packed block holds.
- `tests/src/` covers dates and exact fractions. `tests/test_cli.py` exercises the built command, `tests/test_storage.py` loads columns of every kind and damages their files, `tests/test_lengths.py` covers the lengths of texts, and `tests/test_many_rows.py`, `tests/test_distinct.py`, `tests/test_distinct_per_group.py`, `tests/test_first_groups.py`, `tests/test_repeated_keys.py`, `tests/test_large_groups.py` and `tests/test_pieces.py` do so with enough rows for several threads.
- `bench/` downloads a ClickBench sample, or all of it, and compares results and timings with ClickHouse. Keep the data, queries and schema out of Git.

## Rules

- Keep the `IsAnswer` contract on `run`. Change the specification only when the intended behavior changes. Document changes to proof coverage in the README.
- Keep the engine and packing in plain Rattle. The surrounding crates use Rattle's Rust dialect. Do not add foreign code, unsafe operations, axioms or skipped proofs.
- Keep arithmetic exact. Reject queries whose intermediate values could overflow.

## Checks

Run `make check` for the proof build, unit tests and command-line tests. For SQL, engine or storage changes also run `python3 bench/check.py DATA_DIR`. Prepare the data once with `bench/fetch.sh DATA_DIR` in the main checkout's ignored `data/` folder. Every query must match.
