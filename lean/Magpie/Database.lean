import Magpie.Engine.Run
import Magpie.Format
import Magpie.Sql.Planner
import Magpie.Storage.Load

namespace Magpie
open System (FilePath)

/-- The answer to a query: column headings and rows. -/
structure Answer where
  names : List String
  rows : List (List Value)

/-- Plan a query, read the columns it needs, and run it. -/
def query (db : FilePath) (sql : String) : IO Answer := do
  let parsed ← IO.ofExcept (Sql.parseSelect sql)
  let table ← Storage.openTable db parsed.table
  let plan ← IO.ofExcept (Sql.plan table.schema parsed)
  let mut columns : Array (Option Storage.Column) := .replicate table.schema.columns.size none
  for i in plan.columns.eraseDups do
    columns := columns.set! i (some (← table.readColumn i))
  let loaded := columns
  let row (r : Nat) : Engine.Row := fun i =>
    match loaded[i]? with
    | some (some c) => c.get r
    | _ => .null
  return { names := plan.names, rows := Engine.run plan ((List.range table.rows).map row) }

end Magpie
