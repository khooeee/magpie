import Magpie.Storage.Csv

namespace Magpie.Storage
open System (FilePath)

/-- How much of the file is held in memory at once. -/
def chunkSize : Nat := 64 * 1024 * 1024

/-- Read the file in pieces, giving the row count. Each piece ends on a record
    boundary, and what is left over starts the next one. -/
partial def loadChunks (h : IO.FS.Handle) (dir : FilePath) (names : Array String)
    (cols : Array Builder) (rows : Nat) (rest : ByteArray) : IO Nat := do
  let chunk ← h.read chunkSize.toUSize
  let buffer := rest ++ chunk
  let stop := if chunk.isEmpty then buffer.size else Csv.lastRecordEnd buffer
  let (cols, rows) ← IO.ofExcept <| Csv.readRecords names (buffer.extract 0 stop) cols rows
  let cols ← cols.mapIdxM fun i c => c.flush dir i
  if chunk.isEmpty then return rows
  loadChunks h dir names cols rows (buffer.extract stop buffer.size)

/-- Load a CSV file, without a header line, as a new table. The table appears only
    once it is complete, so a failed load leaves nothing behind. -/
def loadCsv (db : FilePath) (schema : Schema) (csv : FilePath) : IO Nat := do
  checkName schema.table
  let final := tableDir db schema.table
  if ← final.pathExists then
    throw <| .userError s!"table '{schema.table}' already exists in {db}"
  IO.FS.withFile csv .read fun h => do
    IO.FS.createDirAll db
    let dir := db / s!"{schema.table.toLower}.loading-{← IO.Process.getPID}"
    IO.FS.createDir dir
    try
      let builders : Array Builder := schema.columns.map fun c => { type := c.type }
      let rows ← loadChunks h dir (schema.columns.map (·.name)) builders 0 .empty
      IO.FS.writeFile (dir / "schema.sql") schema.sql
      IO.FS.writeFile (dir / "rows") s!"{rows}\n"
      IO.FS.rename dir final
      return rows
    catch e =>
      IO.FS.removeDirAll dir
      throw e

end Magpie.Storage
