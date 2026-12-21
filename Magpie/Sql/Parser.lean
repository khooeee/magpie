import Magpie.Sql.Token

namespace Magpie.Sql

/-- Reads tokens left to right, keeping the position of the next one. -/
abbrev Parser := ReaderT (Array Token) (StateT Nat (Except String))

namespace Parser

def peek : Parser (Option Token) := return (← read)[← get]?

def advance : Parser Unit := modify (· + 1)

def fail {α : Type} (expected : String) : Parser α := do
  let found := match ← peek with
    | some t => s!"'{t.describe}'"
    | none => "the end"
  throw s!"expected {expected} but found {found}"

/-- Is the token `ahead` places on this keyword? -/
def atKeyword (kw : String) (ahead : Nat := 0) : Parser Bool := do
  match (← read)[(← get) + ahead]? with
  | some (.word w) => return w.toUpper == kw
  | _ => return false

/-- Skip a keyword if it is next. -/
def keyword? (kw : String) : Parser Bool := do
  if ← atKeyword kw then advance; return true else return false

def keyword (kw : String) : Parser Unit := do
  unless ← keyword? kw do fail kw

def symbol? (s : String) : Parser Bool := do
  if (← peek) == some (.symbol s) then advance; return true else return false

def symbol (s : String) : Parser Unit := do
  unless ← symbol? s do fail s!"'{s}'"

/-- Words that end an expression, so they cannot be names unless quoted. -/
def reserved : List String :=
  ["SELECT", "FROM", "WHERE", "GROUP", "BY", "HAVING", "ORDER", "LIMIT", "OFFSET", "AS",
   "AND", "OR", "NOT", "IN", "IS", "LIKE", "BETWEEN", "CASE", "WHEN", "THEN", "ELSE", "END",
   "ASC", "DESC", "DISTINCT", "NULL", "TRUE", "FALSE", "JOIN", "ON", "UNION"]

def name? : Parser (Option String) := do
  match ← peek with
  | some (.quoted s) => advance; return some s
  | some (.word w) =>
    if reserved.contains w.toUpper then return none
    advance; return some w
  | _ => return none

def name (what : String) : Parser String := do
  match ← name? with
  | some n => return n
  | none => fail what

def number (what : String) : Parser Nat := do
  match ← peek with
  | some (.number n) => advance; return n
  | _ => fail what

/-- One or more, separated by commas. -/
partial def commaList {α : Type} (p : Parser α) : Parser (List α) := do
  let x ← p
  if ← symbol? "," then return x :: (← commaList p) else return [x]

/-- Run a parser over a whole statement, allowing a final semicolon. -/
def parseAll {α : Type} (p : Parser α) (sql : String) : Except String α := do
  let tokens ← tokenize sql.toList
  let whole : Parser α := do
    let x ← p
    discard <| symbol? ";"
    if (← peek).isSome then fail "the end"
    return x
  return (← (whole.run tokens).run 0).1

end Parser
end Magpie.Sql
