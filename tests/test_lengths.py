"""Lengths of texts, which are read without the texts, and keys that are kept for the next rows with the same text."""

import random
import re
import subprocess

from database import MAGPIE, Database

BLOCK = 8192
ROWS = 9 * BLOCK + 11


def size(text):
    return len(text.encode())


class Lengths(Database):
    def setUp(self):
        super().setUp()
        pick = random.Random(6)
        few = ["", "é", "/a", "/shop?q=1"]
        # Texts from a few, from more than are remembered, and one for each row, where a third are empty.
        self.rows = [(row, row % 3 - 1, pick.choice(few), f"/{pick.randrange(3000)}/{'x' * pick.randrange(3)}",
                      f"{row * 7919 % 1000003}{'ш' * (row % 5)}" if pick.randrange(3) else "") for row in range(ROWS)]
        self.load("".join("%d,%d,%s,%s,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE hits (Id BIGINT NOT NULL, Kind SMALLINT NOT NULL, Few TEXT NOT NULL, "
                  "Many TEXT NOT NULL, Own TEXT NOT NULL)")

    def expect(self, sql, rows):
        self.query(sql, "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def groups(self, key, test=lambda row: True):
        groups = {}
        for row in self.rows:
            if test(row):
                groups.setdefault(key(row), []).append(row)
        return groups

    def test_compared_with_nothing(self):
        for where, test in (
            ("Own = ''", lambda row: not row[4]),
            ("Own <> ''", lambda row: row[4]),
            ("Own > ''", lambda row: row[4]),
            ("Own >= ''", lambda row: True),
            ("Own < ''", lambda row: False),
            ("Own <= ''", lambda row: not row[4]),
            ("'' = Own", lambda row: not row[4]),
            ("'' < Own", lambda row: row[4]),
            ("'' >= Own", lambda row: not row[4]),
            ("NOT (Own = '' OR '' <> Few)", lambda row: row[4] and not row[2]),
            ("LENGTH(Own) > 6 AND Few <> ''", lambda row: size(row[4]) > 6 and row[2]),
            ("Own <> '' AND Own LIKE '%7%ш%' AND LENGTH(Own) = LENGTH(Few)",
             lambda row: "ш" in row[4] and "7" in row[4] and size(row[4]) == size(row[2])),
        ):
            with self.subTest(where):
                left = [row for row in self.rows if test(row)]
                longest = max((size(row[4]) for row in left), default="NULL")
                self.expect(f"SELECT COUNT(*), MAX(LENGTH(Own)) FROM hits WHERE {where}", [(len(left), longest)])
                self.expect(f"SELECT Own, Id FROM hits WHERE {where} ORDER BY LENGTH(Own) DESC, Id LIMIT 9 OFFSET 2",
                            [(row[4], row[0]) for row in sorted(left, key=lambda row: -size(row[4]))[2:11]])

    def test_everywhere(self):
        groups = self.groups(lambda row: (size(row[4]), row[2]), lambda row: row[2])
        found = [(length, few, len(rows), sum(size(row[3]) for row in rows), max(row[4] for row in rows))
                 for (length, few), rows in groups.items()]
        self.expect("SELECT LENGTH(Own) AS l, Few, COUNT(*), SUM(LENGTH(Many)), MAX(Own) FROM hits WHERE Few <> '' "
                    "GROUP BY LENGTH(Own), Few ORDER BY l, Few", sorted(found))
        some = self.groups(lambda row: "-" if row[4] else row[2])
        self.expect("SELECT CASE WHEN Own = '' THEN Few ELSE '-' END AS k, COUNT(*) FROM hits GROUP BY k ORDER BY k",
                    [(key, len(rows)) for key, rows in sorted(some.items())])
        self.expect("SELECT COUNT(DISTINCT LENGTH(Own)), SUM(CASE WHEN Own <> '' THEN LENGTH(Few) ELSE 0 END) FROM hits",
                    [(len({size(row[4]) for row in self.rows}),
                      sum(size(row[2]) for row in self.rows if row[4]))])
        self.expect("SELECT LENGTH(Few), Few = '', LENGTH(Own) + Kind, Own FROM hits WHERE Id > 70000 LIMIT 40",
                    [(size(row[2]), "false" if row[2] else "true", size(row[4]) + row[1], row[4])
                     for row in self.rows[70001:70041]])

    def test_kept_parts(self):
        part = r"REGEXP_REPLACE(Many, '^/(\d)(\d*)/x*$', '\2')"
        by_part = self.groups(lambda row: (re.fullmatch(r"/(\d)(\d*)/x*", row[3])[2], row[1]))
        self.expect(f"SELECT {part} AS k, Kind, COUNT(*), SUM(Id), MIN(Many) FROM hits "
                    "GROUP BY k, Kind ORDER BY k, Kind",
                    sorted(key + (len(rows), sum(row[0] for row in rows), min(row[3] for row in rows))
                           for key, rows in by_part.items()))
        # The same texts give two keys, and one of the keys reads two columns.
        both = self.groups(lambda row: (row[3][1], row[3][2:] if row[1] > 0 and row[3][2] != "/" else row[2]))
        self.expect(r"SELECT REGEXP_REPLACE(Many, '^/(\d).*$', '\1') AS a, CASE WHEN Kind > 0 AND Many NOT LIKE '/_/%' "
                    r"THEN REGEXP_REPLACE(Many, '^/\d(.*)$', '\1') ELSE Few END AS b, COUNT(*) FROM hits "
                    "GROUP BY a, b ORDER BY COUNT(*) DESC, a, b LIMIT 50",
                    sorted((key + (len(rows),) for key, rows in both.items()),
                           key=lambda row: (-row[2], row[0].encode(), row[1].encode()))[:50])

    def test_many_long_ones(self):
        # The lengths of a block then take more bytes than are read at first.
        pick = random.Random(7)
        lengths = [1 << 20] + [pick.randrange(5000) for _ in range(BLOCK)]
        self.load("".join(f"{row:05}{'a' * length}\n" for row, length in enumerate(lengths)).encode(),
                  "CREATE TABLE long (Page TEXT NOT NULL)")
        left = [length + 5 for length in lengths if length > 995]
        self.expect("SELECT COUNT(*), SUM(LENGTH(Page)), MIN(LENGTH(Page)) FROM long WHERE LENGTH(Page) > 1000",
                    [(len(left), sum(left), min(left))])

    def test_damaged(self):
        """Damage gives an error or wrong lengths, but the command always ends by itself."""
        pick = random.Random(8)
        path = self.db / "hits" / "4.data"
        good = path.read_bytes()
        for asked in ("SELECT SUM(LENGTH(Own)) FROM hits", "SELECT COUNT(*) FROM hits WHERE Own <> ''"):
            path.write_bytes(good[:-1])
            self.command("query", asked, error="column 'Own'")
            for _ in range(20):
                bad = bytearray(good)
                bad[pick.randrange(60)] ^= 1 << pick.randrange(8)
                path.write_bytes(bad)
                result = subprocess.run([MAGPIE, "query", "--db", self.db, "--tsv", asked],
                                        capture_output=True, timeout=15)
                self.assertIn(result.returncode, (0, 1), result.stderr)
                if result.returncode:
                    self.assertIn(b"is damaged", result.stderr)
