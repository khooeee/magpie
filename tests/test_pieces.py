"""Tables are read a few blocks at a time, and a column only where the conditions on others leave any rows."""

import random

from database import Database

BLOCK = 8192
ROWS = 37 * BLOCK + 5


class Pieces(Database):
    def setUp(self):
        super().setUp()
        pick = random.Random(5)
        words = ["", "/a", "/a/b", "/shop?q=1", "/ш"]
        # Which block a row is in, a few texts in any order, texts that are all different, and texts in long runs.
        self.rows = [(row, row // BLOCK, pick.randrange(-50, 50), pick.choice(words), f"/{row * 7919 % 1000003}/x",
                      f"day {row // 3000}") for row in range(ROWS)]
        self.load("".join("%d,%d,%d,%s,%s,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE hits (Id BIGINT NOT NULL, Block SMALLINT NOT NULL, Size INT NOT NULL, Few TEXT NOT NULL, "
                  "Many TEXT NOT NULL, Runs TEXT NOT NULL)")

    def expect(self, sql, rows):
        self.query(sql, "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def test_filters(self):
        for where, test in (
            ("Block = 20", lambda row: row[1] == 20),
            ("Block <> 0", lambda row: row[1] != 0),
            ("Block >= 0", lambda row: True),
            ("Block > 90", lambda row: False),
            ("Block > 90 AND Many LIKE '%7%'", lambda row: False),
            ("Id = 303108", lambda row: row[0] == 303108),
            ("Size = 7", lambda row: row[2] == 7),
            ("Few <> ''", lambda row: row[3] != ""),
            ("Few = '/a'", lambda row: row[3] == "/a"),
            ("Few LIKE '%a%' AND Size > 0", lambda row: "a" in row[3] and row[2] > 0),
            ("Few NOT LIKE '%a%' AND Few <> ''", lambda row: "a" not in row[3] and row[3]),
            ("(Few LIKE '%ш%' OR Few = '')", lambda row: "ш" in row[3] or not row[3]),
            ("LENGTH(Few) > 4", lambda row: len(row[3].encode()) > 4),
            ("Many LIKE '%99%'", lambda row: "99" in row[4]),
            ("Runs LIKE '%77'", lambda row: row[5].endswith("77")),
            ("Runs = 'day 7' AND Few LIKE '/%' AND Block = 2",
             lambda row: row[5] == "day 7" and row[3].startswith("/") and row[1] == 2),
            ("(Many LIKE '/7%' OR Few LIKE '%q%') AND Size < 0",
             lambda row: (row[4].startswith("/7") or "q" in row[3]) and row[2] < 0),
            ("Many LIKE '/7%' AND (Size = 1 OR Size = 2) AND Runs <> 'day 1'",
             lambda row: row[4].startswith("/7") and row[2] in (1, 2) and row[5] != "day 1"),
        ):
            with self.subTest(where):
                left = [row for row in self.rows if test(row)]
                counts = {}
                for row in left:
                    group = counts.setdefault((row[3], row[5]), [0, 0, row[4]])
                    counts[row[3], row[5]] = [group[0] + 1, group[1] + row[0], max(group[2], row[4])]
                self.expect(f"SELECT Few, Runs, COUNT(*), SUM(Id), MAX(Many) FROM hits WHERE {where} GROUP BY Few, Runs",
                            [key + tuple(group) for key, group in counts.items()])
                self.expect(f"SELECT COUNT(*), COUNT(DISTINCT Runs) FROM hits WHERE {where}",
                            [(len(left), len({row[5] for row in left}))])
                last = sorted(left, key=lambda row: (row[2], row[4]), reverse=True)
                self.expect(f"SELECT * FROM hits WHERE {where} ORDER BY Size DESC, Many DESC LIMIT 12 OFFSET 3", last[3:15])

    def test_ties_keep_their_order(self):
        left = [row for row in self.rows if row[1] % 2 and row[3] == "/ш"]
        odd = " OR ".join(f"Block = {block}" for block in range(1, 38, 2))
        by_size = sorted(left, key=lambda row: row[2])
        for skip in (0, 290, len(left) - 4):
            self.expect(f"SELECT Id, Many FROM hits WHERE Few = '/ш' AND ({odd}) ORDER BY Size LIMIT 9 OFFSET {skip}",
                        [(row[0], row[4]) for row in by_size[skip:skip + 9]])
        # So many rows are read from whole blocks.
        self.expect(f"SELECT Many, Id FROM hits WHERE Few = '/ш' AND ({odd}) ORDER BY Size", [(row[4], row[0]) for row in by_size])

    def test_first_groups(self):
        firsts = {}
        for row in self.rows:
            if row[3] == "/shop?q=1" and row[1] > 30:
                firsts[row[5]] = firsts.get(row[5], 0) + 1
        self.expect("SELECT Runs, COUNT(*) FROM hits WHERE Block > 30 AND Few LIKE '%q%' GROUP BY Runs LIMIT 6",
                    list(firsts.items())[:6])

    def test_damaged_counts(self):
        # The index says how many different texts there are, and how many bytes those have.
        path = self.db / "hits" / "3.blocks"
        good = path.read_bytes()
        self.assertEqual(len(good), 38 * 24)
        for block in (0, 17, 37):
            for word in (1, 2):
                for change in (1, 1 << 30, 1 << 62):
                    at = (block * 3 + word) * 8
                    count = int.from_bytes(good[at:at + 8], "little")
                    path.write_bytes(good[:at] + (count ^ change).to_bytes(8, "little") + good[at + 8:])
                    self.command("query", "SELECT Few, COUNT(*) FROM hits GROUP BY Few", error="column 'Few'")
        path.write_bytes(good)
        self.expect("SELECT COUNT(*) FROM hits WHERE Few = ''", [(sum(row[3] == "" for row in self.rows),)])
