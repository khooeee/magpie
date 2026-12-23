import Magpie.Calendar
import Magpie.Plan.Expr
import Magpie.Plan.Ty

namespace Magpie.Sql
open Plan

/-- An expression with its type. -/
abbrev Typed := Expr × Ty

/-- Turn an expression into the wanted type when SQL allows it: quoted dates,
    whole numbers as fractions, and dates as midnight timestamps. -/
def coerce? (want : Ty) : Typed → Except String (Option Expr)
  | (.lit (.text s), .text) => match want with
    | .date => match Calendar.parseDate s with
      | some d => .ok (some (.lit (.date d)))
      | none => .error s!"'{s}' is not a date like '2013-07-31'"
    | .timestamp => match Calendar.parseTimestamp s with
      | some t => .ok (some (.lit (.timestamp t)))
      | none => .error s!"'{s}' is not a timestamp like '2013-07-31 09:30:00'"
    | .text => .ok (some (.lit (.text s)))
    | _ => .ok none
  | (.lit (.int n), .int) =>
    .ok (if want = .int then some (.lit (.int n))
      else if want = .ratio then some (.lit (.ratio n)) else none)
  | (e, have_) => .ok <|
    if have_ = want || have_ = .null || want = .null then some e
    else if have_ = .int && want = .ratio then some (.call .intToRatio e)
    else if have_ = .date && want = .timestamp then some (.call .dateToTimestamp e)
    else none

def expect (want : Ty) (what : String) (e : Typed) : Except String Expr := do
  match ← coerce? want e with
  | some e => return e
  | none => throw s!"{what} must be {want.describe}, not {e.2.describe}"

/-- Bring two expressions to one type, converting whichever side can be. -/
def unify (what : String) (a b : Typed) : Except String (Expr × Expr × Ty) := do
  if let some a' ← coerce? b.2 a then return (a', b.1, b.2)
  if let some b' ← coerce? a.2 b then return (a.1, b', a.2)
  throw s!"cannot {what} {a.2.describe} and {b.2.describe}"

end Magpie.Sql
