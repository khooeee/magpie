import Magpie.Value
import Magpie.Calendar

namespace Magpie

/-- A fraction rounded to ten decimal places, half away from zero, without
    trailing zeros. -/
def formatRatio (q : Rat) : String :=
  let scale := 10 ^ 10
  let scaled := (2 * q.num.natAbs * scale + q.den) / (2 * q.den)
  let whole := scaled / scale
  let digits := toString (scaled % scale)
  let frac := ("".pushn '0' (10 - digits.length) ++ digits).dropEndWhile '0' |>.toString
  let sign := if q.num < 0 && scaled != 0 then "-" else ""
  if frac.isEmpty then s!"{sign}{whole}" else s!"{sign}{whole}.{frac}"

/-- How a value looks in query output. -/
def Value.format : Value → String
  | .bool b => toString b
  | .int n => toString n
  | .ratio q => formatRatio q
  | .date d => Calendar.formatDate d
  | .timestamp s => Calendar.formatTimestamp s
  | .text s => s
  | .null => "NULL"

end Magpie
