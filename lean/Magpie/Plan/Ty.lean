import Magpie.Schema

namespace Magpie.Plan

/-- The type of an expression. -/
inductive Ty where
  | bool | int | ratio | date | timestamp | text
  /-- The type of a bare `NULL`, which fits anywhere. -/
  | null
  deriving DecidableEq, Repr, Inhabited

def Ty.describe : Ty → String
  | bool => "a condition"
  | int => "a whole number"
  | ratio => "a fraction"
  | date => "a date"
  | timestamp => "a timestamp"
  | text => "text"
  | null => "null"

def Ty.ofColumn : ColType → Ty
  | .int16 | .int32 | .int64 => int
  | .date => date
  | .timestamp => timestamp
  | .text => text

end Magpie.Plan
