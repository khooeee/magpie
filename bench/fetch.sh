#!/usr/bin/env bash
# Download the first million lines of ClickBench and load them once.
# Usage: bench/fetch.sh [DATA_DIR]
set -euo pipefail

data=${1:-data}
repo=https://raw.githubusercontent.com/ClickHouse/ClickBench/main/postgresql
root=$(cd "$(dirname "$0")/.." && pwd)
magpie=${MAGPIE:-"$root/build/magpie"}

mkdir -p "$data"
for name in create.sql queries.sql; do
  if [ ! -s "$data/$name" ]; then
    curl -fsS "$repo/$name" -o "$data/$name.part"
    mv "$data/$name.part" "$data/$name"
  fi
done

if [ ! -f "$data/hits.csv" ]; then
  # head closes the pipe early. Check the length before publishing the sample.
  { curl -fs https://datasets.clickhouse.com/hits_compatible/hits.csv.gz || true; } |
    { gunzip 2>/dev/null || true; } | head -n 1000000 > "$data/hits.csv.part"
  if [ "$(wc -l < "$data/hits.csv.part")" -ne 1000000 ]; then
    echo "Incomplete ClickBench download. Run bench/fetch.sh again." >&2
    exit 1
  fi
  mv "$data/hits.csv.part" "$data/hits.csv"
fi

if [ ! -f "$data/db/hits/rows" ]; then
  "$magpie" load --db "$data/db" --schema "$data/create.sql" "$data/hits.csv"
fi
