import Test.Harness

namespace Test
open Magpie

def calendar : TestM Unit := do
  equal "epoch" (Calendar.parseDate "1970-01-01") (some 0)
  equal "leap day" (Calendar.parseDate "2024-02-29") (some 19782)
  equal "no such day" (Calendar.parseDate "2023-02-29") none
  equal "no such month" (Calendar.parseDate "2023-13-01") none
  equal "timestamp" (Calendar.parseTimestamp "2013-07-15 10:47:34") (some 1373885254)
  equal "before 1970" (Calendar.formatTimestamp (-1)) "1969-12-31 23:59:59"
  let days := (List.range 300000).map fun n : Nat => (n : Int) - 150000
  check "dates round trip" <| days.all fun d =>
    let (y, m, day) := Calendar.civilFromDays d
    Calendar.daysFromCivil y m day == d

def ratios : TestM Unit := do
  equal "third" (formatRatio (mkRat 1 3)) "0.3333333333"
  equal "two thirds rounds up" (formatRatio (mkRat 2 3)) "0.6666666667"
  equal "negative half" (formatRatio (mkRat (-5) 2)) "-2.5"
  equal "whole" (formatRatio (mkRat 40 4)) "10"
  equal "tiny negative" (formatRatio (mkRat (-1) (10 ^ 12))) "0"
  equal "carries over" (formatRatio (mkRat (10 ^ 12 - 1) (10 ^ 12))) "1"

def likes : TestM Unit := do
  let like (p s : String) := Like.run (Like.parse p.toList) s.toList
  check "contains" (like "%goo%" "a google b")
  check "whole text only" (!like "goo" "google")
  check "single character" (like "g__gle" "google")
  check "accents are one character" (like "caf_" "café")
  check "escaped percent" (like "100\\%" "100%" && !like "100\\%" "1000")
  check "backtracks" (like "%ab%ac" "abababac")

def bytes : TestM Unit := do
  for n in [0, 1, -1, 32767, -32768] do
    let b := Storage.pushBytes .empty (Int64.ofInt n).toUInt64 2
    equal s!"16-bit {n}" (Storage.readSigned b 0 2) n
  for n in [0, -1, 9223372036854775807, -9223372036854775808] do
    let b := Storage.pushBytes .empty (Int64.ofInt n).toUInt64 8
    equal s!"64-bit {n}" (Storage.readSigned b 0 8) n

def units : TestM Unit := do
  calendar
  ratios
  likes
  bytes

end Test
