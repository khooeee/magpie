import Magpie.Sql.Ast
import Magpie.Sql.Parser

namespace Magpie.Sql
open Parser Plan

def timeUnit? (s : String) : Option TimeUnit :=
  match s.toLower with
  | "second" => some .second
  | "minute" => some .minute
  | "hour" => some .hour
  | "day" => some .day
  | "month" => some .month
  | "year" => some .year
  | _ => none

def cmpOp? : Token → Option CmpOp
  | .symbol "=" => some .eq
  | .symbol "<>" => some .ne
  | .symbol "<" => some .lt
  | .symbol "<=" => some .le
  | .symbol ">" => some .gt
  | .symbol ">=" => some .ge
  | _ => none

mutual

/-- `OR`, the loosest operator. -/
partial def expr : Parser Ast := do
  let a ← conjunction
  if ← keyword? "OR" then return .or a (← expr) else return a

partial def conjunction : Parser Ast := do
  let a ← negation
  if ← keyword? "AND" then return .and a (← conjunction) else return a

partial def negation : Parser Ast := do
  if ← keyword? "NOT" then return .not (← negation) else predicate

/-- Comparisons, `LIKE`, `IN`, `BETWEEN` and `IS NULL`. -/
partial def predicate : Parser Ast := do
  let a ← sum
  if let some op := (← peek).bind cmpOp? then
    advance
    return .cmp op a (← sum)
  if ← keyword? "IS" then
    let negated ← keyword? "NOT"
    keyword "NULL"
    return if negated then .not (.isNull a) else .isNull a
  let negated ← keyword? "NOT"
  let wrap (e : Ast) := if negated then Ast.not e else e
  if ← keyword? "LIKE" then
    match ← peek with
    | some (.text p) => advance; return wrap (.like a p)
    | _ => fail "a pattern in quotes"
  if ← keyword? "IN" then
    symbol "("
    let options ← commaList sum
    symbol ")"
    return wrap (.isIn a options)
  if ← keyword? "BETWEEN" then
    let low ← sum
    keyword "AND"
    let high ← sum
    return wrap (.and (.cmp .ge a low) (.cmp .le a high))
  if negated then fail "LIKE, IN or BETWEEN" else return a

partial def sum : Parser Ast := do sumRest (← product)

partial def sumRest (a : Ast) : Parser Ast := do
  if ← symbol? "+" then sumRest (.arith .add a (← product))
  else if ← symbol? "-" then sumRest (.arith .sub a (← product))
  else return a

partial def product : Parser Ast := do productRest (← factor)

partial def productRest (a : Ast) : Parser Ast := do
  if ← symbol? "*" then productRest (.arith .mul a (← factor)) else return a

partial def factor : Parser Ast := do
  if ← symbol? "-" then
    match ← factor with
    | .int n => return .int (-n)
    | a => return .arith .sub (.int 0) a
  else if ← symbol? "(" then
    let e ← expr
    symbol ")"
    return e
  else if ← keyword? "CASE" then caseRest
  else if ← keyword? "NULL" then return .null
  else if ← keyword? "TRUE" then return .bool true
  else if ← keyword? "FALSE" then return .bool false
  else match ← peek with
    | some (.number n) => advance; return .int n
    | some (.text s) => advance; return .text s
    | _ =>
      let n ← name "an expression"
      if ← symbol? "(" then callRest n else return .name n

/-- After `CASE`: turn the branches into nested conditions. -/
partial def caseRest : Parser Ast := do
  if ← keyword? "WHEN" then
    let test ← expr
    keyword "THEN"
    let yes ← expr
    return .cond test yes (← caseRest)
  let no ← if ← keyword? "ELSE" then expr else pure .null
  keyword "END"
  return no

/-- After `name(`. -/
partial def callRest (fn : String) : Parser Ast := do
  if fn.toLower == "extract" then
    let unit ← name "a unit such as minute"
    let some u := timeUnit? unit | throw s!"cannot extract '{unit}'"
    keyword "FROM"
    let a ← expr
    symbol ")"
    return .extract u a
  if ← symbol? ")" then return .call fn.toLower false []
  if ← symbol? "*" then
    symbol ")"
    return .call fn.toLower false [.star]
  let distinct ← keyword? "DISTINCT"
  let args ← commaList expr
  symbol ")"
  return .call fn.toLower distinct args

end

end Magpie.Sql
