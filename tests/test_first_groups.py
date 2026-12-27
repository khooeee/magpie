"""`LIMIT` without `ORDER BY` shows the groups that appear first, with enough rows for several threads."""

from database import Database


class FirstGroups(Database):
    def setUp(self):
        super().setUp()
        # Users come back all through the table. The first rows have some groups that are only there, and some that are large.
        self.rows = [(i * 7919 % 12007 * 1000003 - 6000000000, i % 5, i * i % 45007 - 20000, i % 100 - 50,
                      "" if i % 3 == 0 else f"words {i % 4001}") for i in range(70000)]
        self.load("".join("%d,%d,%d,%d,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE visits (Who BIGINT NOT NULL, Kind SMALLINT NOT NULL, Page INT NOT NULL, Size SMALLINT NOT NULL, "
                  "Words TEXT NOT NULL)")

    def expect(self, keys, key, what, aggregate, where="", test=lambda row: True, pages=((10, 0),)):
        """Compares the first groups that `key` makes of the rows with those of a query."""
        groups = {}
        for row in self.rows:
            if test(row):
                groups.setdefault(key(row), []).append(row)
        shown = ["\t".join(map(str, (*of, *aggregate(rows)))) + "\n" for of, rows in groups.items()]
        for limit, skip in pages:
            self.query(f"SELECT {keys}, {what} FROM visits {where} GROUP BY {keys} LIMIT {limit} OFFSET {skip}",
                       "".join(shown[skip:skip + limit]))
        return groups

    def count(self, *args, **more):
        return self.expect(*args, "COUNT(*)", lambda rows: (len(rows),), **more)

    def test_numbers(self):
        groups = self.count("Who", lambda row: (row[0],), pages=((10, 0), (1, 0), (0, 0), (5, 700), (4096, 0), (3, 4095), (9, 12000)))
        self.assertEqual(len(groups), 12007)
        self.assertGreater(min(map(len, groups.values())), 1)
        self.count("Who, Page", lambda row: (row[0], row[2]), pages=((10, 0), (3, 1000), (5000, 0)))
        self.count("Who - 1, Page * 2", lambda row: (row[0] - 1, row[2] * 2))

    def test_text(self):
        # Only the numbers tell which rows may be in a group, so some of those that are read are in none.
        self.count("Who, Words", lambda row: (row[0], row[4]), pages=((10, 0), (20, 500)))
        self.count("Words, Page", lambda row: (row[4], row[2]))
        self.count("Words", lambda row: (row[4],), pages=((10, 0), (5, 2000)))
        self.count("Size, Words", lambda row: (row[3], row[4]))

    def test_large_groups(self):
        self.count("Kind", lambda row: (row[1],), pages=((2, 0), (5, 0), (9, 0), (9, 4)))
        self.count("Kind, Words", lambda row: (row[1], row[4]))
        self.count("Size", lambda row: (row[3],), pages=((3, 0), (90, 5)))

    def test_conditions(self):
        filled, late = (lambda row: row[4] != ""), (lambda row: row[2] > 0 and row[3] == 7)
        self.count("Who, Words", lambda row: (row[0], row[4]), where="WHERE Words <> ''", test=filled)
        self.count("Who", lambda row: (row[0],), where="WHERE Words <> ''", test=filled, pages=((10, 0), (4, 2000)))
        self.count("Who", lambda row: (row[0],), where="WHERE Page > 0 AND Size = 7", test=late, pages=((10, 0), (10, 100)))
        # No group is in the first rows, or none at all.
        rare = lambda row: row[4] == "words 4000"
        self.count("Who", lambda row: (row[0],), where="WHERE Words = 'words 4000'", test=rare, pages=((3, 0), (20, 0)))
        self.count("Who", lambda row: (row[0],), where="WHERE Words = 'none'", test=lambda row: False)

    def test_aggregates(self):
        self.expect("Who", lambda row: (row[0],), "SUM(Page), MIN(Words), MAX(Size), COUNT(DISTINCT Words), AVG(Size) * 0",
                    lambda rows: (sum(row[2] for row in rows), min(row[4] for row in rows), max(row[3] for row in rows),
                                  len({row[4] for row in rows}), 0), pages=((10, 0), (10, 300)))

    def test_other_queries(self):
        groups = {}
        for row in self.rows:
            groups.setdefault(row[0], []).append(row)
        counted = [(who, len(rows)) for who, rows in groups.items()]
        show = lambda rows: "".join("%d\t%d\n" % row for row in rows)
        ask = "SELECT Who, COUNT(*) FROM visits GROUP BY Who"
        fewest = min(count for _, count in counted)
        self.assertNotEqual(counted[0][1], fewest)
        self.query(f"{ask} HAVING COUNT(*) = {fewest} LIMIT 3", show([group for group in counted if group[1] == fewest][:3]))
        self.query(f"{ask} ORDER BY Who LIMIT 10", show(sorted(counted)[:10]))
        self.query(f"{ask} ORDER BY COUNT(*) DESC, Who LIMIT 10", show(sorted(counted, key=lambda group: (-group[1], group[0]))[:10]))
        self.query(ask, show(counted))
        self.query("SELECT COUNT(*) FROM visits LIMIT 10", f"{len(self.rows)}\n")
        self.query("SELECT COUNT(*) FROM visits GROUP BY 1 + 1 LIMIT 10", f"{len(self.rows)}\n")
