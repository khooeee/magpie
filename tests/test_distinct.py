"""How many different values there are, with enough rows for several threads and with values that come in runs."""

from database import Database


class DistinctValues(Database):
    def setUp(self):
        super().setUp()
        # Each user stays for 1 to 7 rows and may come back much later.
        self.rows, visit = [], 0
        while len(self.rows) < 60000:
            user = visit * 7919 % 12007 * 1000003 - 6000000000
            self.rows += [(user, (visit + i // 2) % 5003, i % 3 - 1, "" if visit % 3 else f"words {visit % 4001}")
                          for i in range(visit % 7 + 1)]
            visit += 1
        self.load("".join("%d,%d,%d,%s\n" % row for row in self.rows).encode(),
                  "CREATE TABLE visits (Who BIGINT NOT NULL, Page INT NOT NULL, Kind SMALLINT NOT NULL, Words TEXT NOT NULL)")

    def expect(self, what, *values, where=None):
        for rest in [f" WHERE {where}"] if where else ["", " WHERE Kind > -5"]:
            self.query(f"SELECT {what} FROM visits{rest}", "\t".join(map(str, values)) + "\n")

    def test_columns(self):
        users, pages, kinds, words = (len(set(column)) for column in zip(*self.rows))
        self.assertGreater(users, 10000)
        self.assertEqual(kinds, 3)
        self.expect("COUNT(DISTINCT Who)", users)
        self.expect("COUNT(DISTINCT Page)", pages)
        self.expect("COUNT(DISTINCT Kind)", kinds)
        self.expect("COUNT(DISTINCT Words)", words)

    def test_with_others(self):
        users, pages, kinds, words = zip(*self.rows)
        self.expect("COUNT(*), COUNT(DISTINCT Who), SUM(Page), COUNT(DISTINCT Words), MAX(Words), AVG(Kind) * 0, SUM(Page + 1)",
                    len(users), len(set(users)), sum(pages), len(set(words)), max(words), 0, sum(pages) + len(pages))
        self.expect("COUNT(DISTINCT Who) - COUNT(DISTINCT Page), COUNT(DISTINCT Who)",
                    len(set(users)) - len(set(pages)), len(set(users)))
        self.query("SELECT COUNT(DISTINCT Who) AS n FROM visits HAVING n > 1000000", "")

    def test_some_rows(self):
        some = [row for row in self.rows if row[1] < 700 and row[2] == 1]
        self.assertGreater(len(some), 1000)
        self.expect("COUNT(DISTINCT Who), COUNT(DISTINCT Words), COUNT(*)", len({row[0] for row in some}),
                    len({row[3] for row in some}), len(some), where="Page < 700 AND Kind = 1")
        self.expect("COUNT(DISTINCT Who), COUNT(DISTINCT Words), COUNT(*)", 0, 0, 0, where="Page < 0")

    def test_expressions(self):
        self.expect("COUNT(DISTINCT Page * 10 + Kind)", len({row[1] * 10 + row[2] for row in self.rows}))
        # Values that differ only above their lowest 64 bits.
        self.expect("COUNT(DISTINCT Kind * 4294967296 * 4294967296)", 3)
        self.expect("COUNT(DISTINCT 5)", 1)

    def test_nulls(self):
        some = {row[0] for row in self.rows if row[2] == 1}
        self.expect("COUNT(DISTINCT CASE WHEN Kind = 1 THEN Who END)", len(some))
        self.expect("COUNT(DISTINCT CASE WHEN Kind > 1 THEN Who END)", 0)
        self.expect("COUNT(DISTINCT CASE WHEN Kind = 1 THEN 0 END), COUNT(CASE WHEN Kind = 1 THEN 0 END)",
                    1, sum(row[2] == 1 for row in self.rows))
