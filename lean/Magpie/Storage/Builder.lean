import Magpie.Calendar
import Magpie.Storage.Files

namespace Magpie.Storage
open System (FilePath)

/-- A column being loaded: the values not yet written to disk. -/
structure Builder where
  type : ColType
  data : ByteArray := .empty
  ends : ByteArray := .empty
  /-- Bytes of text already on disk, so that `ends` counts from the file's start. -/
  written : Nat := 0
  deriving Inhabited

namespace Builder

/-- A whole number in the bytes from `start` to `stop`, within the type's range. -/
def parseInt (b : ByteArray) (start stop width : Nat) : Option UInt64 :=
  let negative := start < stop && b.get! start == 45
  let first := if negative then start + 1 else start
  if stop ≤ first || stop - first > 19 then none else
  let rec go (i : Nat) (fuel : Nat) (acc : UInt64) : Option UInt64 :=
    match fuel with
    | 0 => some acc
    | fuel + 1 =>
      let c := b.get! i
      if c < 48 || c > 57 then none
      else go (i + 1) fuel (acc * 10 + (c - 48).toUInt64)
  match go first (stop - first) 0 with
  | none => none
  | some n =>
    let limit : UInt64 := 1 <<< (width * 8 - 1).toUInt64
    if negative then if n ≤ limit then some (0 - n) else none
    else if n < limit then some n else none

/-- Add the field held in the bytes from `start` to `stop`. `none` when it does
    not fit the column's type. -/
def add (c : Builder) (b : ByteArray) (start stop : Nat) : Option Builder :=
  match c with
  | { type, data, ends, written } =>
    let fixed (data : ByteArray) (n : Option UInt64) : Option Builder :=
      n.map fun n => { type, data := pushBytes data n type.width, ends, written }
    match type with
    | .int16 | .int32 | .int64 => fixed data (parseInt b start stop type.width)
    | .date => fixed data <|
      if stop - start == 10 then (Calendar.parseDateAt b start).map ofInt else none
    | .timestamp => fixed data <|
      if stop - start == 19 then (Calendar.parseTimestampAt b start).map ofInt else none
    | .text =>
      let data := b.copySlice start data data.size (stop - start) false
      let ends := pushBytes ends (written + data.size).toUInt64 8
      some { type, data, ends, written }
where
  ofInt (n : Int) : UInt64 := (Int64.ofInt n).toUInt64

/-- Append what is held in memory to the column's files. -/
def flush (dir : FilePath) (i : Nat) (c : Builder) : IO Builder := do
  let append (path : FilePath) (bytes : ByteArray) : IO Unit :=
    IO.FS.withFile path .append fun h => h.write bytes
  append (dataFile dir i) c.data
  if c.type = .text then
    unless c.data.validateUTF8 do
      throw <| .userError "the file has text that is not UTF-8"
    append (endsFile dir i) c.ends
  return { type := c.type, written := c.written + c.data.size }

end Builder
end Magpie.Storage
