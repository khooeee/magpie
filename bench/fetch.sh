#!/usr/bin/env bash
# Download the first lines of ClickBench, a million unless you say how many, and load them once.
# With "all" the file stays compressed and is unpacked while it loads.
# Usage: bench/fetch.sh [DATA_DIR] [LINES|all]
set -euo pipefail

data=${1:-data}
lines=${2:-1000000}
hits=https://datasets.clickhouse.com/hits_compatible/hits.csv.gz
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

# Download the whole file. A connection that stalls is replaced by one that goes on from there.
fetch_all() {
  local part=$1.part size tries=0
  size=$(curl -fsSI "$hits" | tr -d '\r' | awk 'tolower($1) == "content-length:" { print $2 }')
  touch "$part"
  until [ "$(wc -c < "$part")" -eq "$size" ]; do
    if [ $((tries += 1)) -gt 50 ]; then
      echo "Incomplete ClickBench download. Run bench/fetch.sh again." >&2
      exit 1
    fi
    curl -fsS -C - --speed-limit 100000 --speed-time 20 "$hits" -o "$part" || sleep 2
  done
  mv "$part" "$1"
}

fetch_lines() {
  # head closes the pipe early. Check the length before publishing the sample.
  { curl -fs "$hits" || true; } | { gunzip 2>/dev/null || true; } | head -n "$lines" > "$1.part"
  if [ "$(wc -l < "$1.part")" -ne "$lines" ]; then
    echo "Incomplete ClickBench download. Run bench/fetch.sh again." >&2
    exit 1
  fi
  mv "$1.part" "$1"
}

if [ "$lines" = all ]; then
  [ -f "$data/hits.csv.gz" ] || fetch_all "$data/hits.csv.gz"
else
  [ -f "$data/hits.csv" ] || fetch_lines "$data/hits.csv"
fi

# Tables from before Magpie packed its columns have to be loaded again.
if [ -f "$data/db/hits/rows" ] && [ ! -f "$data/db/hits/format" ]; then
  rm -r "$data/db/hits"
fi

load() {
  "$magpie" load --db "$data/db" --schema "$data/create.sql" "$1"
}

if [ ! -f "$data/db/hits/rows" ]; then
  if [ "$lines" = all ]; then
    # If unpacking stops early, Magpie can't tell that there should be more rows.
    gunzip -c "$data/hits.csv.gz" | load /dev/stdin || { rm -rf "$data/db/hits"; exit 1; }
  else
    load "$data/hits.csv"
  fi
fi
