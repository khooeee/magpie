"""Exercise the same executable used for ClickBench, including the on-disk format."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

MAGPIE = Path(os.environ.get("MAGPIE", "build/magpie")).resolve()
SCHEMA = """CREATE TABLE visits (
    Id BIGINT NOT NULL, Site INTEGER NOT NULL, Day DATE NOT NULL,
    At TIMESTAMP NOT NULL, Page VARCHAR(255) NOT NULL, Size SMALLINT NOT NULL);"""
CSV = b'''9223372036854775807,1,2024-01-31,2024-01-31 10:20:30,"/a",10
9223372036854775807,2,2024-02-01,2024-02-01 00:00:00,"/b,""x""",-32768
-9223372036854775808,1,"2024-02-29","2024-02-29 23:59:59","",20
7,1,2024-03-01,2024-03-01 10:21:00,"two
lines",15
'''


class Database(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.db = self.root / "db"

    def command(self, action, *args, error=None):
        result = subprocess.run([MAGPIE, action, "--db", self.db, *args],
                                capture_output=True, text=True, timeout=15)
        if error:
            self.assertEqual(result.returncode, 1, result)
            self.assertIn(error, result.stderr)
            self.assertEqual(result.stdout, "")
        else:
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, "")
        return result.stdout

    def load(self, csv=CSV, schema=SCHEMA, error=None):
        ddl, source = self.root / "schema.sql", self.root / "visits.csv"
        ddl.write_text(schema)
        source.write_bytes(csv)
        return self.command("load", "--schema", ddl, source, error=error)

    def query(self, sql, expected):
        self.assertEqual(self.command("query", "--tsv", sql), expected, sql)


class Queries(Database):
    def setUp(self):
        super().setUp()
        self.assertIn("Loaded 4 rows", self.load())

    def test_aggregates(self):
        self.query("SELECT COUNT(*), SUM(Id), AVG(Size) FROM visits",
                   "4\t9223372036854775813\t-8180.75\n")
        self.query("SELECT Site, COUNT(*) AS n, MIN(Page), MAX(Day) FROM visits GROUP BY Site ORDER BY n DESC",
                   '1\t3\t\t2024-03-01\n2\t1\t/b,"x"\t2024-02-01\n')
        self.query("SELECT COUNT(DISTINCT id), COUNT(DISTINCT site) FROM visits", "3\t2\n")
        self.query("SELECT Site FROM visits GROUP BY Site HAVING AVG(length(Page)) > 3", "1\n2\n")
        self.query("SELECT AVG(Size) * 2 + 1, COUNT(NULL), AVG(NULL) FROM visits", "-16360.5\t0\tNULL\n")

    def test_empty_groups(self):
        self.query("SELECT SUM(Size), AVG(Size), MIN(Page), COUNT(*) FROM visits WHERE Site = 9",
                   "NULL\tNULL\tNULL\t0\n")
        self.query("SELECT Site FROM visits WHERE Site = 9 GROUP BY Site", "")

    def test_dates(self):
        self.query("SELECT Id FROM visits WHERE Day >= '2024-02-01' AND Size > 0 ORDER BY At DESC",
                   "7\n-9223372036854775808\n")
        self.query("SELECT extract(minute FROM At) AS m, COUNT(*) FROM visits GROUP BY m ORDER BY 1",
                   "0\t1\n20\t1\n21\t1\n59\t1\n")
        self.query("SELECT DATE_TRUNC('month', At) AS m, COUNT(*) FROM visits GROUP BY 1 ORDER BY m LIMIT 1 OFFSET 1",
                   "2024-02-01 00:00:00\t2\n")

    def test_order(self):
        self.query("SELECT Size FROM visits ORDER BY Site", "10\n20\n15\n-32768\n")
        self.query("SELECT Size FROM visits LIMIT 0", "")
        self.query("SELECT Size FROM visits OFFSET 1000", "")
        self.query("SELECT Size FROM visits ORDER BY Size DESC LIMIT 100 OFFSET 3", "-32768\n")

    def test_conditions(self):
        self.query("SELECT CASE WHEN Site = 1 AND Size < 15 THEN 'small' ELSE Page END "
                   "FROM visits ORDER BY Id, Size DESC LIMIT 3", "\ntwo\\nlines\nsmall\n")
        self.query("SELECT Size + 1, Size * -2, 1 - Size FROM visits WHERE Site NOT IN (2, 3) ORDER BY Size LIMIT 1",
                   "11\t-20\t-9\n")
        self.query("SELECT COUNT(*) FROM visits WHERE NOT (Size BETWEEN 10 AND 15) OR NULL", "2\n")
        self.query("SELECT NULL AND FALSE, NULL OR TRUE, NOT NULL, NULL IS NULL FROM visits LIMIT 1",
                   "false\ttrue\tNULL\ttrue\n")

    def test_like(self):
        self.query("SELECT Page FROM visits WHERE Page LIKE '%line%'", "two\\nlines\n")
        self.query(r"""SELECT 'a google b' LIKE '%goo%', 'google' LIKE 'goo', 'google' LIKE 'g__gle',
                    'café' LIKE 'caf_', '100%' LIKE '100\%', '1000' LIKE '100\%', 'abababac' LIKE '%ab%ac',
                    length('é') FROM visits LIMIT 1""", "true\tfalse\ttrue\ttrue\ttrue\tfalse\ttrue\t2\n")

    def test_regexp_replace(self):
        site = r"'^https?://(?:www\.)?([^/]+)/.*$'"
        for text, pattern, group, expected in [
            ("http://www.a.org/b/c", site, 1, "a.org"),
            ("https://www./b", site, 1, "www."),
            ("https://a.org", site, 1, "https://a.org"),
            ("http://ж.рф/\n", site, 1, "ж.рф"),
            ("a/b/c", "'^(.*)/(.*)$'", 1, "a/b"),
            ("a/b/c", "'^(.*)/(.*)$'", 2, "c"),
            ("b", "'^(a)?(b)$'", 1, ""),
            ("aab", "'^(a+)(a?b)$'", 2, "b"),
            ("xéy", "'^.(.)[^x]$'", 1, "é"),
            ("éé", "'^(.*).$'", 1, "é"),
            ("é", "'^é?(.*)$'", 1, ""),
            ("a-1_ ]", r"'^([\w-]*)\s[\]x]$'", 1, "a-1_"),
            ("v12.5", r"'^[a-z](\d+)\.\d$'", 1, "12"),
            ("a$b", r"'^a\$(b)$'", 1, "b"),
        ]:
            with self.subTest(text=text, pattern=pattern):
                self.query(f"SELECT regexp_replace('{text}', {pattern}, '\\{group}') FROM visits LIMIT 1",
                           expected.replace("\n", "\\n") + "\n")
        self.query(r"""SELECT REGEXP_REPLACE(Page, '^/(.).*$', '\1') AS k, COUNT(*) FROM visits
                    WHERE length(Page) < 7 GROUP BY k ORDER BY k""", "\t1\na\t1\nb\t1\n")
        self.query(r"SELECT regexp_replace(NULL, '^(a)$', '\1') FROM visits LIMIT 1", "NULL\n")

    def test_long_text(self):
        page = "a" * 200000
        self.load(f"{page}/b\n".encode(), "CREATE TABLE long (Page TEXT NOT NULL)")
        self.query(r"SELECT length(regexp_replace(Page, '^(.*)/(.*)$', '\1')) FROM long", "200000\n")

    def test_aligned(self):
        self.assertEqual(self.command("query", "SELECT COUNT(*) AS n FROM visits"), "n\n-\n4\n(1 row)\n")

    def test_errors(self):
        for sql, error in [
            ("SELECT Nope FROM visits", "no column named 'Nope'"),
            ("SELECT Id FROM missing", "no table named 'missing'"),
            ("SELECT Page, COUNT(*) FROM visits", "must be in GROUP BY"),
            ("SELECT Id FROM visits WHERE COUNT(*) > 1", "not allowed here"),
            ("SELECT Id FROM visits WHERE Page > 5", "cannot compare"),
            ("SELECT Id FROM visits WHERE Day = 'soon'", "not a date"),
            ("SELECT Id FROM visits WHERE Page LIKE 'x' extra", "expected the end"),
            ("SELECT Id FROM visits LIMIT 'x'", "expected a row count"),
            ("SELECT Id FROM visits GROUP BY 3", "GROUP BY 3"),
            ("SELECT SUM(Id * Id) FROM visits", "more than 128 bits"),
            ("SELECT 1.5 FROM visits", "decimal numbers"),
            ("SELECT regexp_replace(Page, 'x', 'y') FROM visits", "only supports one group"),
            (r"SELECT regexp_replace(Page, '(x)', '\1') FROM visits", "starts with ^ and ends with $"),
            (r"SELECT regexp_replace(Page, '^(x)$y', '\1') FROM visits", "starts with ^ and ends with $"),
            (r"SELECT regexp_replace(Page, '^(x)$', '\2') FROM visits", "no group 2"),
            (r"SELECT regexp_replace(Page, '^(x)$', Page) FROM visits", "a replacement in quotes"),
            (r"SELECT regexp_replace(Page, Page, '\1') FROM visits", "a pattern in quotes"),
            (r"SELECT regexp_replace(Size, '^(x)$', '\1') FROM visits", "first argument"),
            (r"SELECT regexp_replace(Page, '^(x)$', '\1', 'g') FROM visits", "a text, a pattern and a replacement"),
            (r"SELECT regexp_replace(Page, '^(x$', '\1') FROM visits", "missing closing )"),
            (r"SELECT regexp_replace(Page, '^(x))$', '\1') FROM visits", "unexpected )"),
            (r"SELECT regexp_replace(Page, '^([x)$', '\1') FROM visits", "missing closing ]"),
            (r"SELECT regexp_replace(Page, '^([z-a])$', '\1') FROM visits", "a first and a last character"),
            (r"SELECT regexp_replace(Page, '^([é])$', '\1') FROM visits", "outside ASCII"),
            (r"SELECT regexp_replace(Page, '^(a|b)$', '\1') FROM visits", "'|' there is not supported"),
            (r"SELECT regexp_replace(Page, '^(a*?)$', '\1') FROM visits", "'?' there is not supported"),
            (r"SELECT regexp_replace(Page, '^(ab)*$', '\1') FROM visits", "after anything but a set"),
            (r"SELECT regexp_replace(Page, '^é*(a)$', '\1') FROM visits", "after anything but a set"),
            (r"SELECT regexp_replace(Page, '^(\bx)$', '\1') FROM visits", r"'\b' is not supported"),
        ]:
            with self.subTest(sql=sql):
                self.command("query", sql, error=error)

    def test_load_twice(self):
        self.load(error="already exists")
        self.query("SELECT COUNT(*) FROM visits", "4\n")

    def test_column_selection_and_damage(self):
        with (self.db / "visits" / "4.ends").open("ab") as file:
            file.write(b"x")
        self.query("SELECT COUNT(*) FROM visits", "4\n")
        self.command("query", "SELECT Page FROM visits", error="is damaged")


class ManyRows(Database):
    """Enough rows, groups and text that threads share the reading, the filtering and the grouping."""

    def setUp(self):
        super().setUp()
        self.rows = [(i * 7919 % 1000003 - 500000, i * i % 45007, i % 100 - 50, f"/page/{i % 1000}/{'x' * 60}")
                     for i in range(70000)]
        self.load("".join("%d,%d,%d,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE events (Id BIGINT NOT NULL, Kind INT NOT NULL, Size SMALLINT NOT NULL, Page TEXT NOT NULL)")

    def expect(self, sql, rows):
        self.query(sql, "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def test_shared_work(self):
        kept = [row for row in self.rows if row[2] > -20 and row[1] < 40000]
        ids, kinds, sizes, pages = zip(*kept)
        self.expect("SELECT COUNT(*), SUM(Id), SUM(Size + 3), SUM(Size - 3), SUM(Size * 2), MIN(Page), MAX(Id), "
                    "COUNT(DISTINCT Kind) FROM events WHERE Size > -20 AND Kind < 40000",
                    [(len(kept), sum(ids), sum(sizes) + 3 * len(kept), sum(sizes) - 3 * len(kept), sum(sizes) * 2,
                      min(pages), max(ids), len(set(kinds)))])
        groups = {}
        for _, kind, size, _ in self.rows:
            groups.setdefault(kind, []).append(size)
        self.assertGreater(len(groups), 20000)
        self.expect("SELECT Kind, COUNT(*), SUM(Size), MAX(Size), COUNT(DISTINCT Size) FROM events GROUP BY Kind",
                    [(kind, len(of), sum(of), max(of), len(set(of))) for kind, of in groups.items()])
        self.expect("SELECT Id FROM events WHERE Page LIKE '/page/77%'",
                    [row[:1] for row in self.rows if row[3].startswith("/page/77")])

    def test_ties_keep_their_order(self):
        by_size = sorted(self.rows, key=lambda row: row[2])
        for skip in (0, 40, 699, 69998):
            self.expect(f"SELECT Id FROM events ORDER BY Size LIMIT 5 OFFSET {skip}",
                        [row[:1] for row in by_size[skip:skip + 5]])
        largest = sorted(self.rows, key=lambda row: (-row[2], row[1]))
        self.expect("SELECT Id FROM events ORDER BY Size DESC, Kind LIMIT 100", [row[:1] for row in largest[:100]])

    def test_damage(self):
        with (self.db / "events" / "3.ends").open("r+b") as file:
            file.write(b"\xff" * 8)
        self.command("query", "SELECT COUNT(*) FROM events WHERE Page LIKE '%x'", error="is damaged")


class Loads(Database):
    def test_invalid_rows(self):
        prefix = b"1,1,2024-01-01,2024-01-01 00:00:00,"
        for csv, error in [
            (prefix + b"x,40000\n", "record 1, column 'Size'"),
            (prefix + b"x,1\n1,1,2024-02-30", "record 2, column 'Day'"),
            (b"1,1\n", "ends too early"),
            (prefix + b"x,1,2\n", "more fields"),
            (prefix + b'"x,1\n', "missing closing quote"),
            (prefix + b'a"b,1\n', "unexpected quote"),
            (prefix + b"\xc3,1\n" + prefix + b"\xa9,2\n", "column 'Page'"),
        ]:
            with self.subTest(csv=csv):
                self.load(csv, error=error)
                self.assertEqual(list(self.db.iterdir()), [])

    def test_schema(self):
        self.load(schema="CREATE TABLE t (a INT NOT NULL, A TEXT NOT NULL)", error="duplicate column")
        self.load(schema="CREATE TABLE t (a INT)", error="must be NOT NULL")
        self.load(schema='CREATE TABLE "../t" (a INT NOT NULL)', error="may only use")

    def test_windows(self):
        self.load(CSV.replace(b"\n", b"\r\n"))
        self.query("SELECT Size FROM visits WHERE Site = 2", "-32768\n")

    def test_last_record_without_newline(self):
        self.load(CSV.rstrip())
        self.query("SELECT Page FROM visits WHERE Id = 7", "two\\nlines\n")

    def test_empty(self):
        self.assertIn("Loaded 0 rows", self.load(b""))
        self.query("SELECT COUNT(*), MAX(Page) FROM visits", "0\tNULL\n")

    def test_signed_limits(self):
        self.load(b"-32768,-2147483648,-9223372036854775808\n32767,2147483647,9223372036854775807\n",
                  "CREATE TABLE limits (a SMALLINT NOT NULL, b INT NOT NULL, c BIGINT NOT NULL)")
        self.query("SELECT * FROM limits ORDER BY 1",
                   "-32768\t-2147483648\t-9223372036854775808\n32767\t2147483647\t9223372036854775807\n")
