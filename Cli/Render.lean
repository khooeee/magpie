import Magpie.Database

namespace Cli
open Magpie

/-- One line per row with tabs between values. Tabs, line breaks and backslashes
    inside a value are escaped. -/
def renderTsv (a : Answer) : String :=
  let escape (s : String) := s.replace "\\" "\\\\" |>.replace "\t" "\\t"
    |>.replace "\n" "\\n" |>.replace "\r" "\\r"
  String.join <| a.rows.map fun row =>
    String.intercalate "\t" (row.map fun v => escape v.format) ++ "\n"

/-- Longest text shown in one cell of the aligned view. -/
def maxCell : Nat := 60

def cell (v : Value) : String :=
  let s := (v.format.replace "\n" " ").replace "\r" " "
  if s.length ≤ maxCell then s else (s.take (maxCell - 1)).toString ++ "…"

/-- Columns lined up for reading, with numbers on the right. -/
def renderAligned (a : Answer) : String :=
  let cells := a.rows.map (·.map cell)
  let widths := (a.names :: cells).foldl (init := a.names.map fun _ => 0) fun ws row =>
    List.zipWith (fun w (s : String) => max w s.length) ws row
  let isNumber : Value → Bool
    | .int _ | .ratio _ => true
    | _ => false
  let right := (List.range a.names.length).map fun i =>
    !a.rows.isEmpty && a.rows.all fun r => (r[i]?.map isNumber).getD false
  let line (row : List String) : String :=
    let padded := (row.zip (widths.zip right)).map fun (s, w, r) =>
      let gap := "".pushn ' ' (w - s.length)
      if r then gap ++ s else s ++ gap
    (String.intercalate "  " padded).trimAsciiEnd.toString ++ "\n"
  let rule := widths.map fun w => "".pushn '-' w
  let count := if a.rows.length == 1 then "1 row" else s!"{a.rows.length} rows"
  line a.names ++ line rule ++ String.join (cells.map line) ++ s!"({count})\n"

end Cli
