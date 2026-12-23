import Magpie.Schema
import Magpie.Sql.ParseExpr

namespace Magpie.Sql
open Parser

def selectItem : Parser SelectItem := do
  if ← symbol? "*" then return ⟨.star, none⟩
  let e ← expr
  if ← keyword? "AS" then return ⟨e, some (← name "a column alias")⟩
  return ⟨e, ← name?⟩

def orderItem : Parser OrderItem := do
  let e ← expr
  if ← keyword? "DESC" then return ⟨e, true⟩
  discard <| keyword? "ASC"
  return ⟨e, false⟩

/-- Parse what follows a keyword, if the keyword is there. -/
def clause? {α : Type} (kw : String) (p : Parser α) : Parser (Option α) := do
  if ← keyword? kw then return some (← p) else return none

def select : Parser Select := do
  keyword "SELECT"
  let items ← commaList selectItem
  keyword "FROM"
  let table ← name "a table name"
  let filter ← clause? "WHERE" expr
  let groupBy ← clause? "GROUP" (do keyword "BY"; commaList expr)
  let having ← clause? "HAVING" expr
  let orderBy ← clause? "ORDER" (do keyword "BY"; commaList orderItem)
  let limit ← clause? "LIMIT" (number "a row count")
  let offset ← clause? "OFFSET" (number "a row count")
  return { items, table, filter, groupBy := groupBy.getD [], having,
           orderBy := orderBy.getD [], limit, offset := offset.getD 0 }

def columnType : Parser ColType := do
  let t ← name "a column type"
  let type ← match t.toUpper with
    | "SMALLINT" => pure .int16
    | "INTEGER" | "INT" => pure .int32
    | "BIGINT" => pure .int64
    | "DATE" => pure .date
    | "TIMESTAMP" => pure .timestamp
    | "TEXT" | "VARCHAR" | "CHAR" => pure .text
    | _ => throw s!"column type '{t}' is not supported"
  if ← symbol? "(" then
    discard <| number "a length"
    symbol ")"
  return type

/-- Stored columns never hold nulls, so `NOT NULL` is required. -/
def columnDef : Parser ColumnDef := do
  let n ← name "a column name"
  let type ← columnType
  unless ← keyword? "NOT" do throw s!"column '{n}' must be NOT NULL; nulls are not stored yet"
  keyword "NULL"
  return ⟨n, type⟩

def createTable : Parser Schema := do
  keyword "CREATE"
  keyword "TABLE"
  let table ← name "a table name"
  symbol "("
  let columns ← commaList columnDef
  symbol ")"
  return ⟨table, columns.toArray⟩

def parseSelect (sql : String) : Except String Select := parseAll select sql

def parseCreateTable (sql : String) : Except String Schema := parseAll createTable sql

end Magpie.Sql
