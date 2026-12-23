namespace Magpie.Like

/-- One piece of a `LIKE` pattern: `%`, `_`, or a character that must match itself. -/
inductive Tok where
  | any
  | one
  | char (c : Char)
  deriving DecidableEq, Repr, Inhabited

/-- Split a pattern into pieces. A backslash makes the next character literal. -/
def parse : List Char → List Tok
  | [] => []
  | '\\' :: c :: rest => .char c :: parse rest
  | '%' :: rest => .any :: parse rest
  | '_' :: rest => .one :: parse rest
  | c :: rest => .char c :: parse rest

/-- Does the pattern match the whole text? -/
def run : List Tok → List Char → Bool
  | [], [] => true
  | [], _ :: _ => false
  | .char c :: p, d :: s => c == d && run p s
  | .char _ :: _, [] => false
  | .one :: p, _ :: s => run p s
  | .one :: _, [] => false
  | .any :: p, [] => run p []
  | .any :: p, d :: s => run p (d :: s) || run (.any :: p) s
termination_by p s => (p.length, s.length)

end Magpie.Like
