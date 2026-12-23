import Std.Data.HashMap

namespace Magpie.Engine

/-- Groups built in one pass: a state per key, and the keys in the order they
    first appeared. -/
structure HashGroup (κ σ : Type) [BEq κ] [Hashable κ] where
  order : Array κ
  states : Std.HashMap κ σ

namespace HashGroup
variable {κ σ ρ : Type} [BEq κ] [Hashable κ]

def empty : HashGroup κ σ := ⟨#[], ∅⟩

/-- Add one row to the group with this key, creating the group if it is new. -/
def add (init : σ) (step : σ → ρ → σ) (key : ρ → κ) (g : HashGroup κ σ) (row : ρ) :
    HashGroup κ σ :=
  let k := key row
  let ⟨order, states⟩ := g
  let order := if states.contains k then order else order.push k
  ⟨order, states.alter k fun s => some (step (s.getD init) row)⟩

/-- Every group's key and final state. -/
def run (init : σ) (step : σ → ρ → σ) (key : ρ → κ) (rows : List ρ) : List (κ × σ) :=
  let g := rows.foldl (add init step key) empty
  g.order.toList.map fun k => (k, g.states[k]?.getD init)

end HashGroup
end Magpie.Engine
