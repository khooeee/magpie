import Magpie.Plan.Query

namespace Magpie.Sql
open Plan (CmpOp ArithOp TimeUnit)

/-- An expression as written, before names and types are resolved. -/
inductive Ast where
  | int (n : Int)
  | text (s : String)
  | null
  | bool (b : Bool)
  | name (n : String)
  | star
  | cmp (op : CmpOp) (a b : Ast)
  | and (a b : Ast)
  | or (a b : Ast)
  | not (a : Ast)
  | arith (op : ArithOp) (a b : Ast)
  | like (a : Ast) (pattern : String)
  | isIn (a : Ast) (options : List Ast)
  | isNull (a : Ast)
  | extract (unit : TimeUnit) (a : Ast)
  | call (fn : String) (distinct : Bool) (args : List Ast)
  | cond (test yes no : Ast)
  deriving Repr, Inhabited, BEq

structure SelectItem where
  expr : Ast
  alias? : Option String
  deriving Repr, Inhabited

structure OrderItem where
  expr : Ast
  descending : Bool
  deriving Repr, Inhabited

structure Select where
  items : List SelectItem
  table : String
  filter : Option Ast
  groupBy : List Ast
  having : Option Ast
  orderBy : List OrderItem
  limit : Option Nat
  offset : Nat
  deriving Repr, Inhabited

/-- The column heading for an expression without an alias. -/
def Ast.label : Ast → String
  | .name n => n
  | .call fn _ _ => fn
  | .extract .. => "extract"
  | .cond .. => "case"
  | _ => "?column?"

end Magpie.Sql
