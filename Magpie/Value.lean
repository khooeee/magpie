namespace Magpie

instance : Hashable Rat := ⟨fun q => mixHash (hash q.num) (hash q.den)⟩

/-- One SQL value. Numbers are exact: integers never overflow, and averages are
    fractions rather than floating point. -/
inductive Value where
  | bool (b : Bool)
  | int (n : Int)
  | ratio (q : Rat)
  /-- Days since 1970-01-01. -/
  | date (days : Int)
  /-- Seconds since 1970-01-01 00:00:00. -/
  | timestamp (secs : Int)
  | text (s : String)
  | null
  deriving DecidableEq, Hashable, Inhabited, Repr

namespace Value

/-- Where each kind of value sorts. Only `null` is ever mixed with another kind,
    because the planner rejects comparisons between different types. -/
def rank : Value → Nat
  | bool _ => 0
  | int _ => 1
  | ratio _ => 2
  | date _ => 3
  | timestamp _ => 4
  | text _ => 5
  | null => 6

/-- The sort order: `a.le b` when `a` may come before `b`. Nulls come last. -/
def le : Value → Value → Bool
  | bool a, bool b => !a || b
  | int a, int b => a ≤ b
  | ratio a, ratio b => a ≤ b
  | date a, date b => a ≤ b
  | timestamp a, timestamp b => a ≤ b
  | text a, text b => a ≤ b
  | a, b => a.rank ≤ b.rank

def isNull : Value → Bool
  | null => true
  | _ => false

/-- The integer inside, or 0 for any other kind of value. -/
def toInt : Value → Int
  | int n => n
  | _ => 0

end Value
end Magpie
