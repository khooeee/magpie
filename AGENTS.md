# Magpie

Magpie is a column-store SQL database for ClickBench. Write the database in Rattle for Apple Silicon using [rattle-macos](https://github.com/punnerud/rattle-macos). Use AnTT for the proofs.

## Code map

- `magpie.crates` describes the command and its dependencies. `cli/src/` handles options, loading and query output.
- `magpie/src/` prepares a query, reads its columns and formats results.
- `sql/src/` turns SQL into a plan. Start at `parse_statement.rt` for parsing, `resolve.rt` for names and `plan.rt` for planning. `bind.rt`, `coerce.rt` and `size.rt` check types and numeric bounds.
- `storage/src/` loads CSV records in chunks and reads and writes column files.
- `engine/src/` runs a plan over an in-memory table. Start at `run.rt`. Expressions, aggregates, grouping and sorting each have their own module.
- `engine/specs/Answer.antt` defines a correct answer. `engine/lemmas/` contains supporting facts. `engine/proofs/` connects them to the code.
- `tests/src/` covers dates and exact fractions. `tests/test_cli.py` exercises the built command.
- `bench/` downloads the ClickBench sample and compares results and timings with ClickHouse. Keep the data, queries and schema out of Git.

## Rules

- Keep the `IsAnswer` contract on `run`. Change the specification only when the intended behavior changes. Document changes to proof coverage in the README.
- Keep the engine in plain Rattle. The surrounding crates use Rattle's Rust dialect. Do not add foreign code, unsafe operations, axioms or skipped proofs.
- Keep arithmetic exact. Reject queries whose intermediate values could overflow.

## Checks

Run `make test` while editing. It runs the unit and command-line tests in seconds, without proofs. Before pushing, run `make check`, which adds the proof build. For SQL, engine or storage changes also run `python3 bench/check.py DATA_DIR`. Prepare the data once with `bench/fetch.sh DATA_DIR` in the main checkout's ignored `data/` folder. The full comparison exits nonzero while query 29 needs regular expressions. Every other query must match.
