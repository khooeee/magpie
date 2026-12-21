import Magpie.Sql.Ast
import Magpie.Sql.Coerce

namespace Magpie.Sql
open Plan

/-- Aggregates found so far, with their result types. -/
abbrev BindM := StateT (Array Agg) (Except String)

/-- Handles the parts whose meaning depends on the clause: columns, group keys and
    aggregates. Gives `none` for anything else. -/
abbrev Leaf := Ast → BindM (Option Typed)

def aggregateNames : List String := ["count", "sum", "avg", "min", "max"]

def number (what : String) (e : Typed) : Except String Typed :=
  match e.2 with
  | .int | .ratio | .null => .ok e
  | t => .error s!"{what} needs a number, not {t.describe}"

def bindTrunc (args : List Typed) : Except String Typed := do
  let [(.lit (.text unit), _), e] := args
    | throw "date_trunc needs a unit in quotes and a timestamp"
  let u ← match unit.toLower with
    | "second" => pure .second
    | "minute" => pure .minute
    | "hour" => pure .hour
    | "day" => pure .day
    | "month" => pure .month
    | "year" => pure .year
    | _ => throw s!"cannot truncate to '{unit}'"
  return (.call (.truncate u) (← expect .timestamp "date_trunc's second argument" e), .timestamp)

def bindCall (fn : String) (args : List Typed) : Except String Typed := do
  match fn, args with
  | "length", [e] => return (.call .length (← expect .text "length's argument" e), .int)
  | "length", _ => throw "length needs one argument"
  | "date_trunc", _ => bindTrunc args
  | _, _ => throw s!"function '{fn}' is not supported yet"

/-- Resolve and type an expression. -/
partial def bind (leaf : Leaf) (e : Ast) : BindM Typed := do
  if let some t ← leaf e then return t
  let go := bind leaf
  let condition (what : String) (e : Ast) : BindM Expr := do expect .bool what (← go e)
  match e with
  | .int n => return (.lit (.int n), .int)
  | .text s => return (.lit (.text s), .text)
  | .bool b => return (.lit (.bool b), .bool)
  | .null => return (.lit .null, .null)
  | .name n => throw s!"no column named '{n}'"
  | .star => throw "'*' is only allowed on its own or in COUNT(*)"
  | .cmp op a b =>
    let (a, b, _) ← unify "compare" (← go a) (← go b)
    return (.cmp op a b, .bool)
  | .and a b => return (.and (← condition "AND" a) (← condition "AND" b), .bool)
  | .or a b => return (.or (← condition "OR" a) (← condition "OR" b), .bool)
  | .not a => return (.not (← condition "NOT" a), .bool)
  | .arith op a b =>
    let (a, b, t) ← unify "do arithmetic on" (← number "arithmetic" (← go a))
      (← number "arithmetic" (← go b))
    return (.arith op a b, t)
  | .like a p => return (.like (← expect .text "LIKE" (← go a)) (Like.parse p.toList), .bool)
  | .isIn a es =>
    let a ← go a
    let options ← es.mapM fun e => do
      match ← expect a.2 "each IN option" (← go e) with
      | .lit .null => throw "NULL inside IN is not supported yet"
      | .lit v => return v
      | _ => throw "IN needs a list of plain values"
    return (.isIn a.1 options, .bool)
  | .isNull a => return (.call .isNull (← go a).1, .bool)
  | .extract u a =>
    return (.call (.extract u) (← expect .timestamp "extract's argument" (← go a)), .int)
  | .cond c a b =>
    let c ← condition "WHEN" c
    let (a, b, t) ← unify "mix in one CASE" (← go a) (← go b)
    return (.cond c a b, t)
  | .call fn distinct args =>
    if distinct then throw s!"DISTINCT is not allowed in '{fn}'"
    bindCall fn (← args.mapM go)

end Magpie.Sql
