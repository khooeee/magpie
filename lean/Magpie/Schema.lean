namespace Magpie

/-- The type of a stored column. -/
inductive ColType where
  | int16 | int32 | int64 | date | timestamp | text
  deriving DecidableEq, Repr, Inhabited

namespace ColType

/-- Bytes per value on disk; text has no fixed width. -/
def width : ColType → Nat
  | int16 => 2
  | int32 => 4
  | int64 => 8
  | date => 4
  | timestamp => 8
  | text => 0

def sql : ColType → String
  | int16 => "SMALLINT"
  | int32 => "INTEGER"
  | int64 => "BIGINT"
  | date => "DATE"
  | timestamp => "TIMESTAMP"
  | text => "TEXT"

end ColType

structure ColumnDef where
  name : String
  type : ColType
  deriving Repr, Inhabited, BEq

structure Schema where
  table : String
  columns : Array ColumnDef
  deriving Repr, Inhabited, BEq

/-- SQL names match in any letter case. -/
def sameName (a b : String) : Bool := a.toLower == b.toLower

namespace Schema

def find? (s : Schema) (name : String) : Option Nat :=
  s.columns.findIdx? (sameName ·.name name)

/-- The `CREATE TABLE` statement that defines this schema. -/
def sql (s : Schema) : String :=
  let quote (n : String) := "\"" ++ n ++ "\""
  let cols := s.columns.toList.map fun c => s!"  {quote c.name} {c.type.sql} NOT NULL"
  s!"CREATE TABLE {quote s.table} (\n{String.intercalate ",\n" cols}\n);\n"

end Schema
end Magpie
