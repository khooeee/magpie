import Magpie.Schema
import Magpie.Sql.Ast

namespace Magpie.Sql

/-- Rewrite every name in an expression. -/
partial def Ast.mapNames {m : Type → Type} [Monad m] (f : String → m Ast) (e : Ast) : m Ast := do
  let go := mapNames f
  match e with
  | .name n => f n
  | .cmp op a b => return .cmp op (← go a) (← go b)
  | .and a b => return .and (← go a) (← go b)
  | .or a b => return .or (← go a) (← go b)
  | .not a => return .not (← go a)
  | .arith op a b => return .arith op (← go a) (← go b)
  | .like a p => return .like (← go a) p
  | .isIn a es => return .isIn (← go a) (← es.mapM go)
  | .isNull a => return .isNull (← go a)
  | .extract u a => return .extract u (← go a)
  | .call fn d args => return .call fn d (← args.mapM go)
  | .cond c a b => return .cond (← go c) (← go a) (← go b)
  | .int _ | .text _ | .null | .bool _ | .star => return e

/-- Spell a column the way the table does, or fail. -/
def column (schema : Schema) (n : String) : Except String Ast :=
  match schema.find? n with
  | some i => .ok (.name schema.columns[i]!.name)
  | none => .error s!"no column named '{n}' in '{schema.table}'"

/-- Replace `*` with every column, and spell the names in the other items. -/
def expandItems (schema : Schema) (items : List SelectItem) :
    Except String (List SelectItem) := do
  let expanded ← items.mapM fun item => match item.expr with
    | .star => return schema.columns.toList.map fun c => ⟨.name c.name, none⟩
    | e => return [{ item with expr := ← e.mapNames (column schema) }]
  return expanded.flatten

def aliased? (items : List SelectItem) (n : String) : Option Ast :=
  (items.find? fun i => i.alias?.any (sameName n)).map (·.expr)

/-- In `WHERE`, `GROUP BY` and `HAVING` a column wins over an alias of the same name. -/
def columnThenAlias (schema : Schema) (items : List SelectItem) (n : String) :
    Except String Ast :=
  match schema.find? n, aliased? items n with
  | none, some e => .ok e
  | _, _ => column schema n

/-- In `ORDER BY` the alias wins. -/
def aliasThenColumn (schema : Schema) (items : List SelectItem) (n : String) :
    Except String Ast :=
  match aliased? items n with
  | some e => .ok e
  | none => column schema n

/-- In `GROUP BY` and `ORDER BY` a bare number means that item of the `SELECT` list. -/
def ordinal (clause : String) (items : List SelectItem) (e : Ast) : Except String (Option Ast) :=
  match e with
  | .int n =>
    match if n ≥ 1 then items[n.toNat - 1]? else none with
    | some item => .ok (some item.expr)
    | none => .error s!"{clause} {n} does not match a selected item"
  | _ => .ok none

/-- Replace aliases and item numbers by what they stand for, so that every name
    left is a column spelled as in the table. -/
def Select.resolve (schema : Schema) (s : Select) : Except String Select := do
  let items ← expandItems schema s.items
  let early (e : Ast) := e.mapNames (columnThenAlias schema items)
  let groupBy ← s.groupBy.mapM fun e => do
    match ← ordinal "GROUP BY" items e with
    | some e => return e
    | none => early e
  let orderBy ← s.orderBy.mapM fun o => do
    match ← ordinal "ORDER BY" items o.expr with
    | some e => return { o with expr := e }
    | none => return { o with expr := ← o.expr.mapNames (aliasThenColumn schema items) }
  return { s with
    items, groupBy, orderBy
    filter := ← s.filter.mapM (·.mapNames (columnThenAlias schema items))
    having := ← s.having.mapM early }

end Magpie.Sql
