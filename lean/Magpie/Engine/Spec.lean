import Magpie.Engine.Run

/-! The meaning of a query, written to be read rather than to be fast. The engine
in `Magpie.Engine.Run` is proved to give exactly these answers. -/

namespace Magpie.Engine.Spec
open Plan

/-- How many different values a list holds. -/
def distinctCount : List Value → Nat
  | [] => 0
  | v :: vs => if v ∈ vs then distinctCount vs else distinctCount vs + 1

def total (vs : List Value) : Int := (vs.map Value.toInt).sum

/-- The first value that no other value sorts before. -/
def least : List Value → Value
  | [] => .null
  | v :: vs => if vs.all v.le then v else least vs

/-- The first value that sorts before no other value. -/
def greatest : List Value → Value
  | [] => .null
  | v :: vs => if vs.all (·.le v) then v else greatest vs

/-- An aggregate over all the values of its group. -/
def aggregate (fn : AggFn) (values : List Value) : Value :=
  let vs := values.filter (!·.isNull)
  match fn with
  | .count => .int vs.length
  | .countDistinct => .int (distinctCount vs)
  | .sum => if vs = [] then .null else .int (total vs)
  | .avg => if vs = [] then .null else .ratio (mkRat (total vs) vs.length)
  | .min => least vs
  | .max => greatest vs

/-- The distinct keys, in order of first appearance. -/
def distinctKeys {κ : Type} [DecidableEq κ] : List κ → List κ
  | [] => []
  | k :: ks => k :: (distinctKeys ks).filter (· ≠ k)

/-- One group: its key, then each aggregate over just the rows given. -/
def groupRow (g : Grouping) (key : List Value) (rows : List Row) : List Value :=
  key ++ g.aggs.map fun a => aggregate a.fn (rows.map fun row => eval row a.arg)

/-- `GROUP BY`: for each distinct key, the aggregates of the rows with that key. -/
def grouping (g : Grouping) (rows : List Row) : List (List Value) :=
  let key (row : Row) := g.keys.map (eval row)
  if g.keys = [] then [groupRow g [] rows]
  else (distinctKeys (rows.map key)).map fun k => groupRow g k (rows.filter (key · = k))

/-- The answer to a query. -/
def run (q : Query) (rows : List Row) : List (List Value) :=
  let kept := keep q.filter rows
  finishQuery q <| match q.grouping with
    | none => kept
    | some g => (grouping g kept).map rowOf

end Magpie.Engine.Spec
