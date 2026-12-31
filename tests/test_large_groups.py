"""More groups than a thread puts together at first, long runs of rows with the same key, and different keys with the same hash."""

from database import Database

LOW = 2 ** 64 - 1


def mix(hashed, word):
    """As in `engine/src/hashes.rt`."""
    product = (hashed ^ word & LOW) * 11400714819323198485 & LOW
    return product ^ product >> 32


def clashing(one, other, second):
    """What to put after `other`, so that the hash is that of `one` with `second` after it."""
    start = 2611923443488327891
    word = second & LOW ^ mix(start, one) ^ mix(start, other)
    return word - 2 ** 64 if word >> 63 else word


class LargeGroups(Database):
    def setUp(self):
        super().setUp()
        self.rows = []
        for part in range(8):
            for i in range(9000):
                self.add(part * 9000 + i * 7 % 9000)
            # More rows than a run can have, then a few of the groups again.
            for i in range(10000):
                self.add(-1 - part % 3)
            for i in range(6000):
                self.add((part * 7919 + i // 4 * 31) % 72000, more=i // 8 % 2)
        self.load("".join("%d,%d,%s,%d\n" % row for row in self.rows).encode(),
                  "CREATE TABLE visits (One BIGINT NOT NULL, Other BIGINT NOT NULL, Words TEXT NOT NULL, Size SMALLINT NOT NULL)")

    def add(self, number, more=0):
        """A row. Two numbers after each other have different keys, but the same hash."""
        one, second = number // 2 * 2, number // 2 % 13 + 13 * more
        one, other = (one + 1, clashing(one, one + 1, second)) if number % 2 else (one, second)
        self.rows.append((one, other, f"text {number % 40000}", len(self.rows) % 17 - 8))

    def expect(self, keys, key, least):
        groups = {}
        for row in self.rows:
            groups.setdefault(key(row), []).append(row[3])
        self.assertGreaterEqual(len(groups), least)
        self.assertGreater(max(map(len, groups.values())), 2 * 4096)
        for more, values in (("", lambda sizes: ()), (", SUM(Size), MAX(Size)", lambda sizes: (sum(sizes), max(sizes))),
                             (", COUNT(DISTINCT Size)", lambda sizes: (len(set(sizes)),))):
            rows = [(*of, len(sizes), *values(sizes)) for of, sizes in groups.items()]
            select = f"SELECT {keys}, COUNT(*) AS n{more} FROM visits GROUP BY {keys}"
            self.expect_rows(select, rows)
            at = len(key(self.rows[0]))
            rows.sort(key=lambda row: -row[at])
            for skip in (0, 5, len(rows) // 2):
                self.expect_rows(f"{select} ORDER BY n DESC LIMIT 10 OFFSET {skip}", rows[skip:skip + 10])

    def expect_rows(self, sql, rows):
        self.query(sql, "".join("\t".join(map(str, row)) + "\n" for row in rows))

    def test_the_hashes_clash(self):
        start = 2611923443488327891
        self.assertEqual(mix(mix(start, 4), 9), mix(mix(start, 5), clashing(4, 5, 9)))

    def test_numbers(self):
        self.expect("One, Other", lambda row: row[:2], least=75000)
        self.expect("One", lambda row: row[:1], least=70000)

    def test_texts(self):
        self.expect("Words", lambda row: (row[2],), least=40000)
        self.expect("Words, Other", lambda row: (row[2], row[1]), least=70000)

    def test_counts_of_all_groups(self):
        pairs, words = ({row[:2] for row in self.rows}, {row[2] for row in self.rows})
        self.expect_rows("SELECT COUNT(DISTINCT One), COUNT(DISTINCT Words) FROM visits",
                         [(len({one for one, _ in pairs}), len(words))])
        few = sum(row[3] for row in self.rows if row[0] >= 0)
        self.expect_rows("SELECT SUM(Size) FROM visits WHERE One >= 0", [(few,)])
