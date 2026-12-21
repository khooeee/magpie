import Magpie.Value

namespace Magpie.Engine

/-- Compare two lists of sort keys left to right. `descending` says, for each key,
    whether it sorts from high to low. -/
def keysLe : (descending : List Bool) → List Value → List Value → Bool
  | [], _, _ => true
  | _ :: _, [], _ => true
  | _ :: _, _ :: _, [] => false
  | d :: ds, a :: as, b :: bs =>
    let first := if d then b.le a else a.le b
    let last := if d then a.le b else b.le a
    first && (!last || keysLe ds as bs)

/-- Sort rows by their keys. Rows with equal keys keep their order. -/
def sortRows {ρ : Type} (descending : List Bool) (keys : ρ → List Value) (rows : List ρ) :
    List ρ :=
  if descending.isEmpty then rows else
  let keyed := rows.map fun r => (keys r, r)
  (keyed.mergeSort fun a b => keysLe descending a.1 b.1).map (·.2)

end Magpie.Engine
