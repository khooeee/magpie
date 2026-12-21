namespace Magpie.Sql

inductive Token where
  /-- A bare word, which may be a keyword or a name. -/
  | word (s : String)
  /-- A name in double quotes, never a keyword. -/
  | quoted (s : String)
  | number (n : Nat)
  | text (s : String)
  | symbol (s : String)
  deriving Repr, Inhabited, BEq

def Token.describe : Token → String
  | word s | symbol s => s
  | quoted s => s!"\"{s}\""
  | number n => toString n
  | text s => s!"'{s}'"

def isWordChar (c : Char) : Bool := c.isAlphanum || c == '_'

/-- Read up to the closing quote, where a doubled quote stands for one. -/
def readQuoted (quote : Char) : List Char → List Char → Except String (String × List Char)
  | acc, c :: rest =>
    if c != quote then readQuoted quote (c :: acc) rest
    else match rest with
      | d :: rest' =>
        if d == quote then readQuoted quote (quote :: acc) rest'
        else .ok (String.ofList acc.reverse, rest)
      | [] => .ok (String.ofList acc.reverse, [])
  | _, [] => .error s!"missing closing {quote}"

partial def tokenize (cs : List Char) (acc : Array Token := #[]) : Except String (Array Token) :=
  match cs with
  | [] => .ok acc
  | '-' :: '-' :: rest => tokenize (rest.dropWhile (· != '\n')) acc
  | '\'' :: rest => do
    let (s, rest) ← readQuoted '\'' [] rest
    tokenize rest (acc.push (.text s))
  | '"' :: rest => do
    let (s, rest) ← readQuoted '"' [] rest
    tokenize rest (acc.push (.quoted s))
  | '<' :: '>' :: rest | '!' :: '=' :: rest => tokenize rest (acc.push (.symbol "<>"))
  | '<' :: '=' :: rest => tokenize rest (acc.push (.symbol "<="))
  | '>' :: '=' :: rest => tokenize rest (acc.push (.symbol ">="))
  | c :: rest =>
    if c.isWhitespace then tokenize rest acc
    else if c.isDigit then
      let (ds, rest) := cs.span isWordChar
      match (String.ofList ds).toNat?, rest with
      | some _, '.' :: d :: _ =>
        if d.isDigit then .error "decimal numbers are not supported yet"
        else .error "unexpected '.'"
      | some n, _ => tokenize rest (acc.push (.number n))
      | none, _ => .error s!"'{String.ofList ds}' is not a number"
    else if isWordChar c then
      let (ws, rest) := cs.span isWordChar
      tokenize rest (acc.push (.word (String.ofList ws)))
    else if "()*,;=<>+-".contains c then tokenize rest (acc.push (.symbol c.toString))
    else .error s!"unexpected character '{c}'"

end Magpie.Sql
