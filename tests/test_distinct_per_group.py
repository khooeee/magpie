"""How many different values each group has, with enough rows for several threads."""

from database import Database


class DistinctPerGroup(Database):
    def setUp(self):
        super().setUp()
        # Half of the rows are in one place, and most of the places have only a few. Users come back, often in another place.
        self.rows = [(0 if i % 2 else i * i % 60013 % 3001, i * 7919 % 12007 * 1000003 - 6000000000, i % 977 - 400, i % 5 - 2,
                      "" if i % 3 == 0 else f"words {i * 31 % 4001}") for i in range(60000)]
        self.load("".join("%d,%d,%d,%d,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE visits (Place INT NOT NULL, Who BIGINT NOT NULL, Page INT NOT NULL, Kind SMALLINT NOT NULL, "
                  "Words TEXT NOT NULL)")

    def groups(self, key, test=lambda row: True):
        groups = {}
        for row in filter(test, self.rows):
            groups.setdefault(key(row), []).append(row)
        return groups

    def expect(self, keys, key, what, aggregate, where="", test=lambda row: True):
        """Compares what `aggregate` makes of the rows of each group with what a query does."""
        shown = [(*of, *aggregate(rows)) for of, rows in self.groups(key, test).items()]
        # Without an order, groups are in the order in which they appear.
        for order, rows in [("", shown), (f"ORDER BY {keys}", sorted(shown))]:
            self.query(f"SELECT {keys}, {what} FROM visits {where} GROUP BY {keys} {order}",
                       "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def test_alone(self):
        place, users = (lambda row: (row[0],)), (lambda rows: (len({row[1] for row in rows}),))
        self.assertGreater(len(self.groups(place)[0,]), 30000 - 1)
        self.expect("Place", place, "COUNT(DISTINCT Who)", users)
        self.expect("Kind", lambda row: (row[3],), "COUNT(DISTINCT Who)", users)
        self.expect("Place", place, "COUNT(DISTINCT Kind)", lambda rows: (len({row[3] for row in rows}),))
        self.expect("Place", place, "COUNT(DISTINCT Words)", lambda rows: (len({row[4] for row in rows}),))
        self.expect("Words", lambda row: (row[4],), "COUNT(DISTINCT Place)", lambda rows: (len({row[0] for row in rows}),))
        # The key is the value.
        self.expect("Page", lambda row: (row[2],), "COUNT(DISTINCT Page)", lambda rows: (1,))

    def test_several_keys(self):
        users = lambda rows: (len({row[1] for row in rows}),)
        self.expect("Place, Kind", lambda row: (row[0], row[3]), "COUNT(DISTINCT Who)", users)
        self.expect("Kind, Words", lambda row: (row[3], row[4]), "COUNT(DISTINCT Who)", users)
        self.expect("Page, Page + 1", lambda row: (row[2], row[2] + 1), "COUNT(DISTINCT Who)", users)
        self.expect("Page * 2 + Kind", lambda row: (row[2] * 2 + row[3],), "COUNT(DISTINCT Who)", users)

    def test_with_others(self):
        place = lambda row: (row[0],)
        self.expect("Place", place, "SUM(Page), COUNT(*), AVG(Kind) * 0, COUNT(DISTINCT Who), MIN(Words)",
                    lambda rows: (sum(row[2] for row in rows), len(rows), 0, len({row[1] for row in rows}), min(row[4] for row in rows)))
        self.expect("Place", place, "COUNT(DISTINCT Who), COUNT(DISTINCT Page), MAX(Page), COUNT(DISTINCT Words)",
                    lambda rows: (len({row[1] for row in rows}), len({row[2] for row in rows}), max(row[2] for row in rows),
                                  len({row[4] for row in rows})))
        # Values that aren't a column, or could be null, are counted in sets.
        self.expect("Kind", lambda row: (row[3],), "COUNT(DISTINCT Page * 10 + Kind), COUNT(DISTINCT CASE WHEN Page > 0 THEN Who END)",
                    lambda rows: (len({row[2] for row in rows}), len({row[1] for row in rows if row[2] > 0})))

    def test_conditions(self):
        place, users = (lambda row: (row[0],)), (lambda rows: (len({row[1] for row in rows}),))
        both = lambda rows: (len(rows), *users(rows))
        for where, test in [("Page > -100", lambda row: row[2] > -100), ("Words <> '' AND Kind < 2", lambda row: row[4] != "" and row[3] < 2),
                            ("Page = 7", lambda row: row[2] == 7), ("Words LIKE '%s 1%'", lambda row: "s 1" in row[4]),
                            ("Page < -5000", lambda row: False)]:
            self.expect("Place", place, "COUNT(DISTINCT Who)", users, where=f"WHERE {where}", test=test)
            self.expect("Place", place, "COUNT(*), COUNT(DISTINCT Who)", both, where=f"WHERE {where}", test=test)

    def test_best_groups(self):
        counted = [(place, len({row[1] for row in rows}), len(rows)) for (place,), rows in self.groups(lambda row: (row[0],)).items()]
        show = lambda rows: "".join("\t".join(map(str, row)) + "\n" for row in rows)
        alone = [(place, users) for place, users, _ in counted]
        most = lambda group: -group[1]
        ask = "SELECT Place, COUNT(DISTINCT Who) AS u FROM visits GROUP BY Place"
        # Groups with as many users stay in the order in which they appear.
        self.query(f"{ask} ORDER BY u DESC LIMIT 10", show(sorted(alone, key=most)[:10]))
        self.query(f"{ask} ORDER BY u DESC LIMIT 20 OFFSET 500", show(sorted(alone, key=most)[500:520]))
        self.query(f"{ask} ORDER BY u, Place DESC LIMIT 5", show(sorted(alone, key=lambda group: (group[1], -group[0]))[:5]))
        self.query(f"{ask} HAVING u > 20 ORDER BY Place", show(sorted(group for group in alone if group[1] > 20)))
        self.query(f"{ask} LIMIT 7", show(alone[:7]))
        self.query("SELECT Place, COUNT(DISTINCT Who) AS u, COUNT(*) AS c FROM visits GROUP BY Place HAVING c > 30 ORDER BY c DESC, u LIMIT 10",
                   show(sorted((group for group in counted if group[2] > 30), key=lambda group: (-group[2], group[1]))[:10]))
