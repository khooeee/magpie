import Magpie.Sql.ParseStatement
import Magpie.Storage.Column

/-! A database is a folder with one folder per table. A table holds `schema.sql`,
`rows` with the row count, and one or two files per column, named by position. -/

namespace Magpie.Storage
open System (FilePath)

def tableDir (db : FilePath) (table : String) : FilePath := db / table.toLower

def dataFile (dir : FilePath) (column : Nat) : FilePath := dir / s!"{column}.data"

def endsFile (dir : FilePath) (column : Nat) : FilePath := dir / s!"{column}.ends"

/-- Table names become folder names, so only plain ones are allowed. -/
def checkName (table : String) : IO Unit := do
  unless !table.isEmpty && table.all (fun c => c.isAlphanum || c == '_') do
    throw <| .userError s!"table name '{table}' may only use letters, digits and '_'"

/-- A table on disk whose columns are not loaded yet. -/
structure Table where
  dir : FilePath
  schema : Schema
  rows : Nat

def openTable (db : FilePath) (name : String) : IO Table := do
  checkName name
  let dir := tableDir db name
  unless ← dir.pathExists do
    throw <| .userError s!"no table named '{name}' in {db}"
  let schema ← IO.ofExcept <|
    (Sql.parseCreateTable (← IO.FS.readFile (dir / "schema.sql"))).mapError
      (s!"{dir / "schema.sql"} is damaged: {·}")
  let some rows := (← IO.FS.readFile (dir / "rows")).trimAscii.toString.toNat?
    | throw <| .userError s!"{dir / "rows"} is damaged"
  return { dir, schema, rows }

def Table.readColumn (t : Table) (i : Nat) : IO Column := do
  let type := t.schema.columns[i]!.type
  let data ← IO.FS.readBinFile (dataFile t.dir i)
  let ends ← if type = .text then IO.FS.readBinFile (endsFile t.dir i) else pure .empty
  let column : Column := { type, data, ends }
  unless column.fits t.rows do
    throw <| .userError s!"column '{t.schema.columns[i]!.name}' in {t.dir} is damaged"
  return column

end Magpie.Storage
