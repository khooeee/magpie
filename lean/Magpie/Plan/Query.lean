import Magpie.Plan.Expr

namespace Magpie.Plan

inductive AggFn where
  /-- Counts the values that are not null. -/
  | count
  | countDistinct
  | sum
  | avg
  | min
  | max
  deriving DecidableEq, Repr, Inhabited

structure Agg where
  fn : AggFn
  arg : Expr
  deriving Repr, Inhabited

/-- `GROUP BY`: one output row per distinct key, holding the keys and then the
    aggregates. With no keys the whole input is one group, even when empty. -/
structure Grouping where
  keys : List Expr
  aggs : List Agg
  deriving Repr, Inhabited

structure OrderKey where
  expr : Expr
  descending : Bool
  deriving Repr, Inhabited

/-- A planned `SELECT`. `having`, `project` and `order` read the grouped row when
    there is a grouping, and the table row otherwise. -/
structure Query where
  filter : Option Expr
  grouping : Option Grouping
  having : Option Expr
  order : List OrderKey
  offset : Nat
  limit : Option Nat
  project : List Expr
  names : List String
  deriving Repr, Inhabited

/-- The table columns a query reads. -/
def Query.columns (q : Query) : List Nat :=
  let late := q.project ++ q.order.map (·.expr) ++ q.having.toList
  let scanned := match q.grouping with
    | some g => g.keys ++ g.aggs.map (·.arg)
    | none => late
  (q.filter.toList ++ scanned).flatMap (·.slots)

end Magpie.Plan
