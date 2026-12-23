import Magpie.Schema
import Magpie.Value

namespace Magpie.Storage

/-- The `width` bytes at `start` as an unsigned number, lowest byte first. -/
def readBytes (b : ByteArray) (start width : Nat) : UInt64 :=
  go width 0
where
  go : Nat → UInt64 → UInt64
    | 0, acc => acc
    | n + 1, acc => go n ((acc <<< 8) ||| (b.get! (start + n)).toUInt64)

def pushBytes (b : ByteArray) (n : UInt64) : (width : Nat) → ByteArray
  | 0 => b
  | w + 1 => pushBytes (b.push n.toUInt8) (n >>> 8) w

/-- Read a signed number stored in `width` bytes. -/
def readSigned (b : ByteArray) (start width : Nat) : Int :=
  let n := readBytes b start width
  match width with
  | 2 => n.toUInt16.toInt16.toInt
  | 4 => n.toUInt32.toInt32.toInt
  | _ => n.toInt64.toInt

/-- One column in memory. Fixed-width values sit side by side in `data`. Text is
    joined in `data`, and `ends` holds where each one stops. -/
structure Column where
  type : ColType
  data : ByteArray
  ends : ByteArray
  deriving Inhabited

namespace Column

def get (c : Column) (row : Nat) : Value :=
  match c.type with
  | .int16 => .int (readSigned c.data (row * 2) 2)
  | .int32 => .int (readSigned c.data (row * 4) 4)
  | .int64 => .int (readSigned c.data (row * 8) 8)
  | .date => .date (readSigned c.data (row * 4) 4)
  | .timestamp => .timestamp (readSigned c.data (row * 8) 8)
  | .text =>
    let start := if row = 0 then 0 else (readBytes c.ends ((row - 1) * 8) 8).toNat
    let stop := (readBytes c.ends (row * 8) 8).toNat
    .text ((String.fromUTF8? (c.data.extract start stop)).getD "")

/-- Do the files have the size this many rows need? -/
def fits (c : Column) (rows : Nat) : Bool :=
  if c.type = .text then
    c.ends.size == rows * 8 &&
      (rows == 0 || (readBytes c.ends ((rows - 1) * 8) 8).toNat == c.data.size)
  else c.data.size == rows * c.type.width

end Column
end Magpie.Storage
