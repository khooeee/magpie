# Magpie

A column-store SQL database in pure Lean, with a query engine proven correct. The goal is a good place on ClickBench without giving up the proofs. No C code: everything stays in Lean.

## Code map

- `Magpie/Value.lean`, `Schema.lean`, `Calendar.lean`, `Format.lean`, `Like.lean`: values and their sort order, column types, dates, printing, `LIKE` matching.
- `Magpie/Sql/`: SQL text to a plan. `Token` → `Parser`, `ParseExpr`, `ParseStatement` (text to `Ast`) → `Resolve` (aliases and item numbers) → `Coerce`, `Bind` (types) → `Planner`.
- `Magpie/Plan/`: the plan the engine runs. `Expr` is a typed expression, `Query` a whole `SELECT`.
- `Magpie/Engine/`: runs a plan. `Eval` expressions, `Accumulator` aggregates, `HashGroup` grouping, `Sort` ordering, `Run` all together. `Spec` is the readable definition of the right answer.
- `Magpie/Proofs/`: `Query.lean` ends in `run_eq_spec`, that `Run` equals `Spec`. `Magpie/Proofs.lean` lists what is proved and fails the build if a proof is skipped.
- `Magpie/Storage/`: files on disk. `Column` reads, `Builder` writes, `Files` is the folder layout, `Csv` and `Load` import a file.
- `Magpie/Database.lean`: `query`, from SQL text to rows. `Cli/`: the `magpie` command.
- `Test/`: `Units` for small pieces, `Queries` for SQL and CSV loading end to end.
- `bench/`: ClickBench. Its queries and schema have a non-commercial licence, so they are downloaded, never committed.

## Rules

- A change to `Engine/Run.lean` or anything it uses must keep `run_eq_spec` true. Change `Spec.lean` only when the meaning of SQL here changes.
- Never use `sorry`, `axiom`, `native_decide`, `implemented_by`, `extern` or `unsafe`.
- When something moves between proven and tested, update "What is proven" in the README.

## Checks

```sh
lake build && ./.lake/build/bin/magpie-test
```

For a change to SQL, the engine or storage, also run `bench/check.py DATA_DIR`, about 30 seconds. `DATA_DIR` is made by `bench/fetch.sh DATA_DIR`; keep it in the main checkout's `data/`, which Git ignores.
