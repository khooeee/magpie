import Magpie.Value
import Magpie.Like

namespace Magpie.Plan

inductive CmpOp where
  | eq | ne | lt | le | gt | ge
  deriving DecidableEq, Repr

inductive ArithOp where
  | add | sub | mul
  deriving DecidableEq, Repr

/-- Calendar units, from finest to coarsest. -/
inductive TimeUnit where
  | second | minute | hour | day | month | year
  deriving DecidableEq, Repr

inductive Func where
  /-- Length of a text in UTF-8 bytes. -/
  | length
  | extract (unit : TimeUnit)
  | truncate (unit : TimeUnit)
  | isNull
  | intToRatio
  | dateToTimestamp
  deriving DecidableEq, Repr

/-- An expression whose names and types have been resolved. `col i` is slot `i`
    of the row it is evaluated against. -/
inductive Expr where
  | col (i : Nat)
  | lit (v : Value)
  | cmp (op : CmpOp) (a b : Expr)
  | and (a b : Expr)
  | or (a b : Expr)
  | not (a : Expr)
  | arith (op : ArithOp) (a b : Expr)
  | like (a : Expr) (pattern : List Like.Tok)
  | isIn (a : Expr) (options : List Value)
  | call (f : Func) (a : Expr)
  | cond (test yes no : Expr)
  deriving Repr, Inhabited

/-- The slots an expression reads. -/
def Expr.slots : Expr → List Nat
  | col i => [i]
  | lit _ => []
  | cmp _ a b | and a b | or a b | arith _ a b => a.slots ++ b.slots
  | not a | like a _ | isIn a _ | call _ a => a.slots
  | cond c a b => c.slots ++ a.slots ++ b.slots

end Magpie.Plan
