import Cli.Render

open Magpie Cli

def usage : String := "Magpie, a column-store SQL database.

  magpie load [--db DIR] --schema FILE CSV   load a CSV file as a new table
  magpie query [--db DIR] [--tsv] [--time] SQL

  --db DIR       the database folder (default: magpie-data)
  --schema FILE  a CREATE TABLE statement naming the table and its columns
  --tsv          print plain tab-separated values
  --time         also print how long the query took, in milliseconds"

structure Options where
  db : System.FilePath := "magpie-data"
  schema? : Option System.FilePath := none
  tsv : Bool := false
  time : Bool := false
  rest : List String := []

def parseOptions (o : Options) : List String → Except String Options
  | "--db" :: dir :: args => parseOptions { o with db := dir } args
  | "--schema" :: file :: args => parseOptions { o with schema? := some file } args
  | "--tsv" :: args => parseOptions { o with tsv := true } args
  | "--time" :: args => parseOptions { o with time := true } args
  | a :: args =>
    if a.startsWith "--" then .error s!"unknown or incomplete option '{a}'"
    else parseOptions { o with rest := o.rest ++ [a] } args
  | [] => .ok o

def load (o : Options) : IO Unit := do
  let (some schemaFile, [csv]) := (o.schema?, o.rest)
    | throw <| .userError "load needs --schema FILE and one CSV file"
  let schema ← IO.ofExcept (Sql.parseCreateTable (← IO.FS.readFile schemaFile))
  let start ← IO.monoMsNow
  let rows ← Storage.loadCsv o.db schema csv
  IO.println s!"Loaded {rows} rows into '{schema.table}' in {(← IO.monoMsNow) - start} ms."

def runQuery (o : Options) : IO Unit := do
  let [sql] := o.rest | throw <| .userError "query needs one SQL statement in quotes"
  let start ← IO.monoMsNow
  let answer ← query o.db sql
  let out := if o.tsv then renderTsv answer else renderAligned answer
  (← IO.getStdout).putStr out
  if o.time then IO.eprintln s!"{(← IO.monoMsNow) - start} ms"

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | "load" :: args => load (← IO.ofExcept (parseOptions {} args))
    | "query" :: args => runQuery (← IO.ofExcept (parseOptions {} args))
    | [] | ["--help"] | ["help"] => IO.println usage
    | cmd :: _ => throw <| .userError s!"unknown command '{cmd}'; try 'magpie help'"
    return 0
  catch e =>
    IO.eprintln s!"magpie: {e}"
    return 1
