"""Many groups whose rows come one after another or far apart, with keys that are parts of times, numbers and text."""

from datetime import datetime, timedelta

from database import Database

START = datetime(1969, 12, 30, 22, 58, 7)


class RepeatedKeys(Database):
    def setUp(self):
        super().setUp()
        # Each user makes a few visits in a row, comes back later, and shares the ends of the number range with others.
        self.rows = []
        for i in range(70000):
            run = i // 3
            who = run * 7919 % 9001 - 4500
            who = {-4500: -2 ** 63, 4500: 2 ** 63 - 1}.get(who, who * 2 ** 40)
            at = START + timedelta(seconds=run * 37 + i % 3 * (run % 2) * 60, days=run % 700)
            self.rows.append((who, run % 7 - 3, at, "" if run % 4 else f"words {run % 97}", i % 11 - 5))
        self.load("".join("%d,%d,%s,%s,%d\n" % row for row in self.rows).encode(),
                  "CREATE TABLE visits (Who BIGINT NOT NULL, Kind SMALLINT NOT NULL, At TIMESTAMP NOT NULL, "
                  "Words TEXT NOT NULL, Size SMALLINT NOT NULL)")

    def groups(self, key, test=lambda row: True):
        groups = {}
        for row in self.rows:
            if test(row):
                groups.setdefault(key(row), []).append(row)
        return groups

    def expect(self, keys, key, where="", test=lambda row: True, least=1000):
        """Compares all groups with those of a query, then the largest and the smallest. Ties stay in order."""
        groups = [(*of, len(rows), sum(row[4] for row in rows), min(row[0] for row in rows))
                  for of, rows in self.groups(key, test).items()]
        self.assertGreaterEqual(len(groups), least)
        select = f"SELECT {keys}, COUNT(*) AS n, SUM(Size), MIN(Who) FROM visits {where} GROUP BY {keys}"
        self.expect_rows(select, groups)
        middle = len(groups) // 2
        for order, by, limit, skip in (("n DESC", lambda of: -of[-3], 10, 0), ("n DESC", lambda of: -of[-3], 5, middle),
                                       ("n", lambda of: of[-3], 10, 95),
                                       ("n DESC, SUM(Size)", lambda of: (-of[-3], of[-2]), 10, 0),
                                       ("SUM(Size) DESC, n DESC", lambda of: (-of[-2], -of[-3]), 10, 0),
                                       ("n DESC, MIN(Who) DESC", lambda of: (-of[-3], -of[-1]), 5, middle)):
            self.expect_rows(f"{select} ORDER BY {order} LIMIT {limit} OFFSET {skip}", sorted(groups, key=by)[skip:skip + limit])

    def expect_rows(self, sql, rows):
        self.query(sql, "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def test_parts_of_times(self):
        self.expect("Who, extract(minute FROM At), Words", lambda row: (row[0], row[2].minute, row[3]), least=15000)
        self.expect("Words, extract(hour FROM At), Who", lambda row: (row[3], row[2].hour, row[0]), least=9000)
        self.expect("extract(day FROM At), extract(month FROM At), Who",
                    lambda row: (row[2].day, row[2].month, row[0]), least=9000)
        self.expect("extract(year FROM At), Words, Kind", lambda row: (row[2].year, row[3], row[1]), least=100)
        self.expect("extract(second FROM At)", lambda row: (row[2].second,), least=60)

    def test_numbers_and_text(self):
        self.expect("Who", lambda row: (row[0],), least=9000)
        self.expect("Words, Who", lambda row: (row[3], row[0]), least=9000)
        self.expect("Who, Words, Kind", lambda row: (row[0], row[3], row[1]), least=9000)
        self.expect("At, Kind", lambda row: (row[2], row[1]), least=20000)
        self.expect("Who, Size", lambda row: (row[0], row[4]), least=9000)

    def test_conditions(self):
        filled = lambda row: row[3] != ""
        self.expect("Who, extract(minute FROM At), Words", lambda row: (row[0], row[2].minute, row[3]),
                    where="WHERE Words <> ''", test=filled, least=4000)
        self.expect("Words, Who", lambda row: (row[3], row[0]), where="WHERE Size > 0 AND Words <> ''",
                    test=lambda row: filled(row) and row[4] > 0)

    def test_other_aggregates(self):
        groups = self.groups(lambda row: (row[0], row[2].minute))
        rows = [(*of, len(set(row[4] for row in some)), max(row[3] for row in some)) for of, some in groups.items()]
        keys = "Who, extract(minute FROM At)"
        select = f"SELECT {keys}, COUNT(DISTINCT Size), MAX(Words) FROM visits GROUP BY {keys}"
        self.expect_rows(select, rows)
        self.expect_rows(f"{select} ORDER BY COUNT(DISTINCT Size) DESC, Who LIMIT 20",
                         sorted(rows, key=lambda row: (-row[2], row[0]))[:20])
        self.expect_rows(f"SELECT {keys} FROM visits GROUP BY {keys} HAVING COUNT(*) < 3 ORDER BY COUNT(*) DESC LIMIT 20",
                         sorted((of for of, some in groups.items() if len(some) < 3), key=lambda of: -len(groups[of]))[:20])
        # A count that is not what it goes by first, or not on its own.
        self.expect_rows(f"SELECT {keys} FROM visits GROUP BY {keys} ORDER BY 0 - COUNT(*) DESC, Who LIMIT 20",
                         sorted(groups, key=lambda of: (len(groups[of]), of[0]))[:20])
        self.expect_rows("SELECT COUNT(DISTINCT Who), COUNT(DISTINCT Words), COUNT(DISTINCT At) FROM visits",
                         [tuple(len({row[column] for row in self.rows}) for column in (0, 3, 2))])
