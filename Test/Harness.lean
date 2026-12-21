import Magpie

namespace Test
open Magpie

/-- Counts what passed and prints what failed. -/
structure Results where
  passed : Nat := 0
  failed : Nat := 0

abbrev TestM := StateT Results IO

def check (name : String) (ok : Bool) (detail : String := "") : TestM Unit := do
  if ok then modify fun r => { r with passed := r.passed + 1 }
  else
    modify fun r => { r with failed := r.failed + 1 }
    IO.eprintln s!"FAILED {name}{if detail.isEmpty then "" else ": " ++ detail}"

def equal {α : Type} [BEq α] [ToString α] (name : String) (got want : α) : TestM Unit :=
  check name (got == want) s!"got {got}, wanted {want}"

/-- The action must fail with a message containing `text`. -/
def fails {α : Type} (name text : String) (act : IO α) : TestM Unit := do
  match ← act.toBaseIO with
  | .ok _ => check name false "it succeeded"
  | .error e => check name ((toString e).contains text) s!"the error was: {e}"

/-- Run with an empty folder that is removed afterwards. -/
def withFolder {α : Type} (act : System.FilePath → TestM α) : TestM α := do
  let results ← get
  let (a, results) ← IO.FS.withTempDir fun dir => (act dir).run results
  set results
  return a

end Test
