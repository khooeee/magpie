import Magpie.Plan.Expr
import Magpie.Calendar

namespace Magpie.Engine
open Plan

/-- A row, as a function from slot to value. Table rows stay in their columns and
    only the slots an expression reads are ever built. -/
abbrev Row := Nat → Value

/-- Comparing with null gives null. -/
def compare (op : CmpOp) (a b : Value) : Value :=
  if a.isNull || b.isNull then .null else
  .bool <| match op with
    | .eq => a == b
    | .ne => a != b
    | .le => a.le b
    | .ge => b.le a
    | .lt => !b.le a
    | .gt => !a.le b

/-- Three-valued `AND`: false wins over null. -/
def and3 : Value → Value → Value
  | .bool false, _ | _, .bool false => .bool false
  | .bool true, .bool true => .bool true
  | _, _ => .null

/-- Three-valued `OR`: true wins over null. -/
def or3 : Value → Value → Value
  | .bool true, _ | _, .bool true => .bool true
  | .bool false, .bool false => .bool false
  | _, _ => .null

def not3 : Value → Value
  | .bool b => .bool !b
  | _ => .null

def arith (op : ArithOp) : Value → Value → Value
  | .int a, .int b => .int (match op with | .add => a + b | .sub => a - b | .mul => a * b)
  | .ratio a, .ratio b => .ratio (match op with | .add => a + b | .sub => a - b | .mul => a * b)
  | _, _ => .null

def extract (unit : TimeUnit) (secs : Int) : Int :=
  let date := Calendar.civilFromDays (secs.fdiv 86400)
  match unit with
  | .second => secs.fmod 60
  | .minute => (secs.fdiv 60).fmod 60
  | .hour => (secs.fdiv 3600).fmod 24
  | .day => date.2.2
  | .month => date.2.1
  | .year => date.1

def truncate (unit : TimeUnit) (secs : Int) : Int :=
  let (y, m, _) := Calendar.civilFromDays (secs.fdiv 86400)
  match unit with
  | .second => secs
  | .minute => secs - secs.fmod 60
  | .hour => secs - secs.fmod 3600
  | .day => secs - secs.fmod 86400
  | .month => Calendar.daysFromCivil y m 1 * 86400
  | .year => Calendar.daysFromCivil y 1 1 * 86400

def call : Func → Value → Value
  | .isNull, v => .bool v.isNull
  | .length, .text s => .int s.utf8ByteSize
  | .extract u, .timestamp s => .int (extract u s)
  | .truncate u, .timestamp s => .timestamp (truncate u s)
  | .intToRatio, .int n => .ratio n
  | .dateToTimestamp, .date d => .timestamp (d * 86400)
  | _, _ => .null

def eval (row : Row) : Expr → Value
  | .col i => row i
  | .lit v => v
  | .cmp op a b => compare op (eval row a) (eval row b)
  | .and a b => match eval row a with
    | .bool false => .bool false
    | v => and3 v (eval row b)
  | .or a b => match eval row a with
    | .bool true => .bool true
    | v => or3 v (eval row b)
  | .not a => not3 (eval row a)
  | .arith op a b => arith op (eval row a) (eval row b)
  | .like a p => match eval row a with
    | .text s => .bool (Like.run p s.toList)
    | _ => .null
  | .isIn a vs => match eval row a with
    | .null => .null
    | v => .bool (vs.contains v)
  | .call f a => call f (eval row a)
  | .cond c a b => if eval row c == .bool true then eval row a else eval row b

/-- `WHERE` and `HAVING` keep a row only when the condition is true, not null. -/
def holds (row : Row) (e : Expr) : Bool := eval row e == .bool true

end Magpie.Engine
