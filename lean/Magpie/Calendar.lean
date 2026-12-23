namespace Magpie.Calendar

/-- Days since 1970-01-01 of a Gregorian date. Years start in March here, so the
    leap day is the last day of the year. -/
def daysFromCivil (year month day : Int) : Int :=
  let y := if month ≤ 2 then year - 1 else year
  let era := y.fdiv 400
  let yoe := y - era * 400
  let doy := (153 * (if month > 2 then month - 3 else month + 9) + 2) / 5 + day - 1
  let doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468

/-- Year, month and day of a day count; the inverse of `daysFromCivil`. -/
def civilFromDays (days : Int) : Int × Int × Int :=
  let z := days + 719468
  let era := z.fdiv 146097
  let doe := z - era * 146097
  let yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp := (5 * doy + 2) / 153
  let day := doy - (153 * mp + 2) / 5 + 1
  let month := if mp < 10 then mp + 3 else mp - 9
  (yoe + era * 400 + (if month ≤ 2 then 1 else 0), month, day)

def pad (width : Nat) (n : Int) : String :=
  let s := toString n.toNat
  "".pushn '0' (width - s.length) ++ s

def formatDate (days : Int) : String :=
  let (y, m, d) := civilFromDays days
  s!"{pad 4 y}-{pad 2 m}-{pad 2 d}"

def formatTimestamp (secs : Int) : String :=
  let days := secs.fdiv 86400
  let rest := secs - days * 86400
  s!"{formatDate days} {pad 2 (rest / 3600)}:{pad 2 (rest / 60 % 60)}:{pad 2 (rest % 60)}"

/-- Read `count` ASCII digits starting at `start`. -/
def digits (b : ByteArray) (start count : Nat) : Option Int := Id.run do
  let mut n := 0
  for i in [start:start + count] do
    if h : i < b.size then
      let c := b[i]
      if c < 48 || c > 57 then return none
      n := n * 10 + (c.toNat - 48)
    else return none
  return some n

def byteAt (b : ByteArray) (i : Nat) (c : Char) : Bool :=
  if h : i < b.size then b[i].toNat == c.toNat else false

/-- `YYYY-MM-DD` in the ten bytes from `start`. Rejects dates that do not exist. -/
def parseDateAt (b : ByteArray) (start : Nat) : Option Int := do
  let y ← digits b start 4
  let m ← digits b (start + 5) 2
  let d ← digits b (start + 8) 2
  guard (byteAt b (start + 4) '-' && byteAt b (start + 7) '-')
  let days := daysFromCivil y m d
  guard (1 ≤ m && m ≤ 12 && civilFromDays days == (y, m, d))
  return days

/-- `YYYY-MM-DD HH:MM:SS` in the nineteen bytes from `start`. -/
def parseTimestampAt (b : ByteArray) (start : Nat) : Option Int := do
  let days ← parseDateAt b start
  let h ← digits b (start + 11) 2
  let m ← digits b (start + 14) 2
  let s ← digits b (start + 17) 2
  guard ((byteAt b (start + 10) ' ' || byteAt b (start + 10) 'T')
    && byteAt b (start + 13) ':' && byteAt b (start + 16) ':')
  guard (h < 24 && m < 60 && s < 60)
  return days * 86400 + h * 3600 + m * 60 + s

def parseDate (s : String) : Option Int :=
  let b := s.toUTF8
  if b.size == 10 then parseDateAt b 0 else none

/-- A timestamp, or a bare date meaning its midnight. -/
def parseTimestamp (s : String) : Option Int :=
  let b := s.toUTF8
  if b.size == 19 then parseTimestampAt b 0 else (parseDate s).map (· * 86400)

end Magpie.Calendar
