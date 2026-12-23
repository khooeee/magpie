import Magpie.Storage.Builder

namespace Magpie.Storage.Csv

def comma : UInt8 := 44
def newline : UInt8 := 10
def carriageReturn : UInt8 := 13
def quote : UInt8 := 34

/-- The first position from `i` holding a comma or newline, or the end. -/
partial def plainEnd (b : ByteArray) (i : USize) : USize :=
  if h : i.toNat < b.size then
    let c := b.uget i h
    if c == comma || c == newline then i else plainEnd b (i + 1)
  else i

partial def nextQuote (b : ByteArray) (i : USize) : USize :=
  if h : i.toNat < b.size then
    if b.uget i h == quote then i else nextQuote b (i + 1)
  else i

/-- Replace each doubled quote by one. -/
def undouble (b : ByteArray) (start stop : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (stop - start)
  let mut skip := false
  for i in [start:stop] do
    let c := b.get! i
    if skip then skip := false
    else
      out := out.push c
      skip := c == quote
  return out

/-- Where a quoted field ends, given the position after its opening quote, and
    whether it has doubled quotes. `none` when the closing quote is not here yet. -/
partial def quotedEnd (b : ByteArray) (i : Nat) (doubled : Bool := false) : Option (Nat × Bool) :=
  let q := (nextQuote b i.toUSize).toNat
  if q ≥ b.size then none
  else if q + 1 < b.size && b.get! (q + 1) == quote then quotedEnd b (q + 2) true
  else some (q, doubled)

/-- What reading one field gave. -/
inductive Field where
  /-- The field was added; the separator after it is at `next`. -/
  | added (c : Builder) (next : Nat)
  /-- The field runs past the end of the buffer. -/
  | cut
  | bad

def readField (b : ByteArray) (i : Nat) (c : Builder) : Field :=
  if i < b.size && b.get! i == quote then
    match quotedEnd b (i + 1) with
    | none => .cut
    | some (stop, doubled) =>
      let added := if doubled then
          let s := undouble b (i + 1) stop
          c.add s 0 s.size
        else c.add b (i + 1) stop
      match added with
      | some c => .added c (stop + 1)
      | none => .bad
  else
    let stop := (plainEnd b i.toUSize).toNat
    -- A Windows line ending leaves a carriage return before the newline.
    let trimmed := if stop > i && stop < b.size && b.get! stop == newline
      && b.get! (stop - 1) == carriageReturn then stop - 1 else stop
    match c.add b i trimmed with
    | some c => .added c stop
    | none => .bad

/-- Where the last whole record in the buffer ends: after its last newline that is
    not inside quotes. Quotes pair up, so an even count means outside. -/
partial def lastRecordEnd (b : ByteArray) (i : USize := 0) (inside : Bool := false)
    (found : USize := 0) : Nat :=
  if h : i.toNat < b.size then
    let c := b.uget i h
    if c == quote then lastRecordEnd b (i + 1) (!inside) found
    else if c == newline && !inside then lastRecordEnd b (i + 1) inside (i + 1)
    else lastRecordEnd b (i + 1) inside found
  else found.toNat

/-- Read every record of a buffer that ends on a record boundary. `line` counts
    records, for error messages. -/
partial def readRecords (names : Array String) (b : ByteArray) (cols : Array Builder)
    (line : Nat) : Except String (Array Builder × Nat) :=
  go 0 0 cols line
where
  problem (line col : Nat) (what : String) : String :=
    s!"record {line + 1}, column '{names[col]!}': {what}"
  go (i col : Nat) (cols : Array Builder) (line : Nat) : Except String (Array Builder × Nat) :=
    if col == 0 && i ≥ b.size then .ok (cols, line) else
    -- Take the column out of the array so that adding to it does not copy it.
    let (c, cols) := cols.swapAt! col default
    match readField b i c with
    | .cut => .error (problem line col "missing closing quote")
    | .bad => .error (problem line col "the value does not fit the column's type")
    | .added c next =>
      let cols := cols.set! col c
      let i := if next + 1 < b.size && b.get! next == carriageReturn
        && b.get! (next + 1) == newline then next + 1 else next
      let ended := i ≥ b.size || b.get! i == newline
      if col + 1 == cols.size then
        if ended then go (i + 1) 0 cols (line + 1)
        else .error (problem line col "more fields than the table has columns")
      else if ended then .error (problem line col "the record ends too early")
      else if b.get! i == comma then go (i + 1) (col + 1) cols line
      else .error (problem line col "text after the closing quote")

end Magpie.Storage.Csv
