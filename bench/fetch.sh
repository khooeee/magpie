#!/usr/bin/env bash
# Download ClickBench's table definition, queries and first million lines, then
# load them into Magpie. Usage: bench/fetch.sh [DATA_DIR]
set -euo pipefail

data=${1:-data}
repo=https://raw.githubusercontent.com/ClickHouse/ClickBench/main/postgresql
root=$(cd "$(dirname "$0")/.." && pwd)

mkdir -p "$data"
curl -fsS "$repo/create.sql" -o "$data/create.sql"
curl -fsS "$repo/queries.sql" -o "$data/queries.sql"

if [ ! -f "$data/hits.csv" ]; then
  # Stopping the download early makes curl and gunzip complain, which is expected.
  { curl -fsS https://datasets.clickhouse.com/hits_compatible/hits.csv.gz 2>/dev/null || true; } |
    { gunzip 2>/dev/null || true; } | head -n 1000000 > "$data/hits.csv.part"
  mv "$data/hits.csv.part" "$data/hits.csv"
fi

"$root/.lake/build/bin/magpie" load --db "$data/db" --schema "$data/create.sql" "$data/hits.csv"
