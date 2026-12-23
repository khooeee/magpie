import Std.Data.HashSet
import Magpie.Plan.Query

namespace Magpie.Engine
open Plan

/-- The running state of one aggregate over the values seen so far. -/
inductive Accumulator where
  | count (n : Nat)
  | distinct (seen : Std.HashSet Value)
  | sum (n : Nat) (total : Int)
  | avg (n : Nat) (total : Int)
  | min (best : Option Value)
  | max (best : Option Value)

namespace Accumulator

def init : AggFn → Accumulator
  | .count => .count 0
  | .countDistinct => .distinct ∅
  | .sum => .sum 0 0
  | .avg => .avg 0 0
  | .min => .min none
  | .max => .max none

/-- The smaller of two values; the earlier one when they tie. -/
def smaller (best : Option Value) (v : Value) : Value :=
  match best with
  | none => v
  | some b => if b.le v then b else v

def larger (best : Option Value) (v : Value) : Value :=
  match best with
  | none => v
  | some b => if v.le b then b else v

/-- Take in one value. Every aggregate ignores nulls. -/
def step (acc : Accumulator) (v : Value) : Accumulator :=
  if v.isNull then acc else
  match acc with
  | .count n => .count (n + 1)
  | .distinct seen => .distinct (seen.insert v)
  | .sum n total => .sum (n + 1) (total + v.toInt)
  | .avg n total => .avg (n + 1) (total + v.toInt)
  | .min best => .min (some (smaller best v))
  | .max best => .max (some (larger best v))

def finish : Accumulator → Value
  | .count n => .int n
  | .distinct seen => .int seen.size
  | .sum n total => if n = 0 then .null else .int total
  | .avg n total => if n = 0 then .null else .ratio (mkRat total n)
  | .min best | .max best => best.getD .null

end Accumulator
end Magpie.Engine
