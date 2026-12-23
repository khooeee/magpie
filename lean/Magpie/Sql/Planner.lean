import Magpie.Sql.Bind
import Magpie.Sql.Resolve

namespace Magpie.Sql
open Plan

def isAggregate (e : Ast) : Bool :=
  match e with
  | .call fn _ _ => aggregateNames.contains fn
  | _ => false

partial def hasAggregate (e : Ast) : Bool :=
  isAggregate e || match e with
    | .cmp _ a b | .and a b | .or a b | .arith _ a b => hasAggregate a || hasAggregate b
    | .not a | .like a _ | .isNull a | .extract _ a => hasAggregate a
    | .isIn a es => hasAggregate a || es.any hasAggregate
    | .call _ _ args => args.any hasAggregate
    | .cond c a b => hasAggregate c || hasAggregate a || hasAggregate b
    | _ => false

/-- Names read table columns; aggregates are not allowed. -/
def tableLeaf (schema : Schema) (e : Ast) : BindM (Option Typed) := do
  match e with
  | .name n =>
    let some i := schema.find? n | return none
    return some (.col i, .ofColumn schema.columns[i]!.type)
  | .call fn _ _ =>
    if isAggregate e then throw s!"'{fn}' is not allowed here" else return none
  | _ => return none

/-- Type one aggregate call. -/
def bindAggregate (schema : Schema) (fn : String) (distinct : Bool) (args : List Ast) :
    BindM (Agg × Ty) := do
  match fn, args with
  | "count", [.star] =>
    if distinct then throw "COUNT(DISTINCT *) is not supported"
    return (⟨.count, .lit (.int 1)⟩, .int)
  | _, [arg] =>
    let e ← bind (tableLeaf schema) arg
    let wholeNumber := expect .int s!"{fn}'s argument" e
    match fn, distinct with
    | "count", true => return (⟨.countDistinct, e.1⟩, .int)
    | "count", false => return (⟨.count, e.1⟩, .int)
    | "min", _ => return (⟨.min, e.1⟩, e.2)
    | "max", _ => return (⟨.max, e.1⟩, e.2)
    | _, true => throw s!"DISTINCT is not supported in '{fn}' yet"
    | "sum", false => return (⟨.sum, ← wholeNumber⟩, .int)
    | _, false => return (⟨.avg, ← wholeNumber⟩, .ratio)
  | _, _ => throw s!"'{fn}' needs one argument"

/-- After grouping, a row holds the keys and then the aggregates. -/
def groupLeaf (schema : Schema) (keys : List (Ast × Ty)) (e : Ast) : BindM (Option Typed) := do
  if let some i := keys.findIdx? (·.1 == e) then
    return some (.col i, keys[i]!.2)
  match e with
  | .name n => throw s!"column '{n}' must be in GROUP BY or inside an aggregate"
  | .call fn distinct args =>
    if !isAggregate e then return none
    let (agg, type) ← bindAggregate schema fn distinct args
    let i := (← get).size
    modify (·.push agg)
    return some (.col (keys.length + i), type)
  | _ => return none

/-- Turn a parsed `SELECT` into a plan the engine can run. -/
def plan (schema : Schema) (parsed : Select) : Except String Query := do
  let s ← parsed.resolve schema
  let onTable (e : Ast) : Except String Typed := return (← (bind (tableLeaf schema) e).run #[]).1
  let filter ← s.filter.mapM fun e => do expect .bool "WHERE" (← onTable e)
  let keys ← s.groupBy.mapM onTable
  let outputs := s.items.map (·.expr) ++ s.orderBy.map (·.expr) ++ s.having.toList
  let grouped := !s.groupBy.isEmpty || s.having.isSome || outputs.any hasAggregate
  let leaf := if grouped then groupLeaf schema (s.groupBy.zip (keys.map (·.2)))
    else tableLeaf schema
  let bindOutputs : BindM (List Expr × List OrderKey × Option Expr) := do
    let project ← s.items.mapM fun i => return (← bind leaf i.expr).1
    let order ← s.orderBy.mapM fun o => return ⟨(← bind leaf o.expr).1, o.descending⟩
    let having ← s.having.mapM fun e => do expect .bool "HAVING" (← bind leaf e)
    return (project, order, having)
  let ((project, order, having), aggs) ← bindOutputs.run #[]
  return {
    filter, having, order, project
    grouping := if grouped then some ⟨keys.map (·.1), aggs.toList⟩ else none
    offset := s.offset
    limit := s.limit
    names := s.items.map fun i => i.alias?.getD i.expr.label }

end Magpie.Sql
