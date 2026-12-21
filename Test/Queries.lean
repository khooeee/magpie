import Test.Harness

namespace Test
open Magpie

def visitsSchema : String := "CREATE TABLE visits (
  Id BIGINT NOT NULL, Site INTEGER NOT NULL, Day DATE NOT NULL,
  At TIMESTAMP NOT NULL, Page VARCHAR(255) NOT NULL, Size SMALLINT NOT NULL);"

/-- Covers quotes, doubled quotes, commas, line breaks, empty text and the largest
    and smallest numbers. -/
def visitsCsv : String :=
  "9223372036854775807,1,2024-01-31,2024-01-31 10:20:30,\"/a\",10\n" ++
  "9223372036854775807,2,2024-02-01,2024-02-01 00:00:00,\"/b,\"\"x\"\"\",-32768\n" ++
  "-9223372036854775808,1,\"2024-02-29\",\"2024-02-29 23:59:59\",\"\",20\n" ++
  "7,1,2024-03-01,2024-03-01 10:21:00,\"two\nlines\",15\n"

def loadVisits (db : System.FilePath) (csv : String) : IO Nat := do
  let file := db / "visits.csv"
  IO.FS.writeFile file csv
  Storage.loadCsv db (← IO.ofExcept (Sql.parseCreateTable visitsSchema)) file

def answers : List (String × List (List String)) := [
  ("SELECT COUNT(*), SUM(Id), AVG(Size) FROM visits",
    [["4", "9223372036854775813", "-8180.75"]]),
  ("SELECT Site, COUNT(*) AS n, MIN(Page), MAX(Day) FROM visits GROUP BY Site ORDER BY n DESC",
    [["1", "3", "", "2024-03-01"], ["2", "1", "/b,\"x\"", "2024-02-01"]]),
  ("SELECT COUNT(DISTINCT id), COUNT(DISTINCT site) FROM visits", [["3", "2"]]),
  ("SELECT Page FROM visits WHERE Page LIKE '%line%'", [["two\nlines"]]),
  ("SELECT Id FROM visits WHERE Day >= '2024-02-01' AND Size > 0 ORDER BY At DESC",
    [["7"], ["-9223372036854775808"]]),
  ("SELECT extract(minute FROM At) AS m, COUNT(*) FROM visits GROUP BY m ORDER BY 1",
    [["0", "1"], ["20", "1"], ["21", "1"], ["59", "1"]]),
  ("SELECT DATE_TRUNC('month', At) AS m, COUNT(*) FROM visits GROUP BY 1 ORDER BY m LIMIT 1 OFFSET 1",
    [["2024-02-01 00:00:00", "2"]]),
  ("SELECT CASE WHEN Site = 1 AND Size < 15 THEN 'small' ELSE Page END FROM visits ORDER BY Id, Size DESC LIMIT 3",
    [[""], ["two\nlines"], ["small"]]),
  ("SELECT Size + 1, Size * -2, 1 - Size FROM visits WHERE Site NOT IN (2, 3) ORDER BY Size LIMIT 1",
    [["11", "-20", "-9"]]),
  ("SELECT Site FROM visits GROUP BY Site HAVING AVG(length(Page)) > 3", [["1"], ["2"]]),
  ("SELECT SUM(Size), AVG(Size), MIN(Page), COUNT(*) FROM visits WHERE Site = 9",
    [["NULL", "NULL", "NULL", "0"]]),
  ("SELECT COUNT(*) FROM visits WHERE NOT (Size BETWEEN 10 AND 15) OR NULL", [["2"]]),
  ("SELECT Site FROM visits WHERE Site = 9 GROUP BY Site", []) ]

def rejected : List (String × String) := [
  ("SELECT Nope FROM visits", "no column named 'Nope'"),
  ("SELECT Id FROM missing", "no table named 'missing'"),
  ("SELECT Page, COUNT(*) FROM visits", "must be in GROUP BY"),
  ("SELECT Id FROM visits WHERE COUNT(*) > 1", "not allowed here"),
  ("SELECT Id FROM visits WHERE Page > 5", "cannot compare"),
  ("SELECT Id FROM visits WHERE Day = 'soon'", "not a date"),
  ("SELECT Id FROM visits WHERE Page LIKE 'x' extra", "expected the end"),
  ("SELECT Id FROM visits LIMIT 'x'", "expected a row count"),
  ("SELECT Id FROM visits GROUP BY 3", "GROUP BY 3") ]

/-- Damaged input, and the part of the error that says what is wrong. -/
def badFiles : List (String × String) := [
  ("1,1,2024-01-01,2024-01-01 00:00:00,x,40000\n", "record 1, column 'Size'"),
  ("1,1,2024-01-01,2024-01-01 00:00:00,x,1\n1,1,2024-02-30", "record 2, column 'Day'"),
  ("1,1\n", "ends too early"),
  ("1,1,2024-01-01,2024-01-01 00:00:00,x,1,2\n", "more fields"),
  ("1,1,2024-01-01,2024-01-01 00:00:00,\"x,1\n", "missing closing quote") ]

def queries : TestM Unit := withFolder fun db => do
  equal "rows loaded" (← loadVisits db visitsCsv) 4
  for (sql, want) in answers do
    let got ← query db sql
    equal sql (got.rows.map (·.map Value.format)) want
  for (sql, error) in rejected do
    fails sql error (query db sql)
  fails "loading twice" "already exists" (loadVisits db visitsCsv)

def loads : TestM Unit := do
  for (csv, error) in badFiles do
    withFolder fun db => do
      fails error error (loadVisits db csv)
      let left ← db.readDir
      equal "a failed load leaves nothing" (left.toList.map (·.fileName)) ["visits.csv"]
  withFolder fun db => do
    equal "windows line endings" (← loadVisits db (visitsCsv.replace "\n" "\r\n")) 4
    let got ← query db "SELECT Size FROM visits WHERE Site = 2"
    equal "last field" (got.rows.map (·.map Value.format)) [["-32768"]]
  withFolder fun db => do
    equal "empty file" (← loadVisits db "") 0
    let got ← query db "SELECT COUNT(*) FROM visits"
    equal "empty table" (got.rows.map (·.map Value.format)) [["0"]]

end Test
