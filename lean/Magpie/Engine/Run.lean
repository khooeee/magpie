import Magpie.Engine.Eval
import Magpie.Engine.Accumulator
import Magpie.Engine.HashGroup
import Magpie.Engine.Sort

namespace Magpie.Engine
open Plan

/-- Read a list of values as a row. -/
def rowOf (vs : List Value) : Row := fun i => vs.getD i .null

/-- Feed one row to every aggregate. -/
def stepAll (aggs : List Agg) (accs : List Accumulator) (row : Row) : List Accumulator :=
  List.zipWith (fun agg acc => acc.step (eval row agg.arg)) aggs accs

/-- Group rows in one pass, giving the keys and then the aggregates of each group. -/
def runGrouping (g : Grouping) (rows : List Row) : List (List Value) :=
  let init := g.aggs.map fun a => Accumulator.init a.fn
  if g.keys.isEmpty then
    [(rows.foldl (stepAll g.aggs) init).map (·.finish)]
  else
    (HashGroup.run init (stepAll g.aggs) (fun row => g.keys.map (eval row)) rows).map
      fun (key, accs) => key ++ accs.map (·.finish)

def keep (cond : Option Expr) (rows : List Row) : List Row :=
  match cond with
  | none => rows
  | some e => rows.filter (holds · e)

/-- Everything after grouping: `HAVING`, `ORDER BY`, `OFFSET`, `LIMIT`, then the
    selected expressions, so only the rows that are returned get built. -/
def finishQuery (q : Query) (rows : List Row) : List (List Value) :=
  let sorted := sortRows (q.order.map (·.descending))
    (fun row => q.order.map fun k => eval row k.expr) (keep q.having rows)
  let skipped := sorted.drop q.offset
  let page := match q.limit with
    | none => skipped
    | some n => skipped.take n
  page.map fun row => q.project.map (eval row)

/-- Answer a query over the rows of a table. -/
def run (q : Query) (rows : List Row) : List (List Value) :=
  let kept := keep q.filter rows
  finishQuery q <| match q.grouping with
    | none => kept
    | some g => (runGrouping g kept).map rowOf

end Magpie.Engine
