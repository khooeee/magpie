import Test.Queries
import Test.Units

open Test

def main : IO UInt32 := do
  let all : TestM Unit := do units; queries; loads
  let (_, results) ← all.run {}
  IO.println s!"{results.passed} passed, {results.failed} failed"
  return if results.failed == 0 then 0 else 1
