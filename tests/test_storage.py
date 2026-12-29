"""Columns come back exactly as they were loaded, however their blocks of 8,192 rows are packed."""

import csv
import io
import random
import shutil
import subprocess

from database import MAGPIE, Database

BLOCK = 8192
LOW, HIGH = -(1 << 63), (1 << 63) - 1


class Storage(Database):
    def load_columns(self, kinds, columns):
        """Loads columns named c0, c1 and so on, and gives their rows as they should be printed."""
        shutil.rmtree(self.db, ignore_errors=True)
        rows = list(zip(*columns))
        text = io.StringIO()
        csv.writer(text, lineterminator="\n").writerows(rows)
        names = ", ".join(f"c{i} {kind} NOT NULL" for i, kind in enumerate(kinds))
        self.load(text.getvalue().encode(), f"CREATE TABLE visits ({names});")
        return ["\t".join(map(str, row)) for row in rows]

    def check(self, kinds, *columns):
        rows = self.load_columns(kinds, columns)
        self.query("SELECT * FROM visits", "".join(row + "\n" for row in rows))
        for start in (0, BLOCK - 1, len(rows) - 2):
            self.query(f"SELECT * FROM visits LIMIT 2 OFFSET {max(start, 0)}",
                       "".join(row + "\n" for row in rows[max(start, 0):max(start, 0) + 2]))

    def test_numbers(self):
        pick = random.Random(1)
        ids = [pick.randint(LOW, HIGH) for _ in range(5)]
        for count in (1, 2, BLOCK - 1, BLOCK, BLOCK + 1, 3 * BLOCK + 10):
            rows = range(count)
            self.check(["BIGINT"] * 8 + ["INTEGER"] * 3 + ["SMALLINT"] * 3,
                       [pick.randint(LOW, HIGH) for _ in rows],  # every bit
                       [(LOW, HIGH, 0, -1)[row % 4] for row in rows],  # few, and as far apart as can be
                       [ids[row // 1000 % 5] for row in rows],  # runs
                       [ids[pick.randrange(5)] for _ in rows],  # few in any order
                       [7] * count,
                       [LOW + row for row in rows],
                       [10**15 + row * 3 + pick.randrange(9) for row in rows],  # close together
                       [pick.getrandbits(58) for _ in rows],  # wider than one read can shift
                       [pick.randint(-(1 << 31), (1 << 31) - 1) for _ in rows],
                       [(-(1 << 31), (1 << 31) - 1)[row // 700 % 2] for row in rows],
                       [pick.choice((-5, 1 << 30, 12)) for _ in rows],
                       [pick.randint(-(1 << 15), (1 << 15) - 1) for _ in rows],
                       [(-(1 << 15), (1 << 15) - 1)[row // 900 % 2] for row in rows],
                       [pick.randrange(-3, 3) for _ in rows])

    def test_widths(self):
        # The largest number needs one bit more in each block.
        self.check(["BIGINT"], [(1 << block) - 1 - row % 2 for block in range(1, 64) for row in range(BLOCK)])

    def test_texts(self):
        pick = random.Random(2)
        words = ["", "a", "é", "site", "https://example.org/", "?q=", "ж" * 40, "x" * 200, "0123456789" * 30]

        def letters(count):
            return "".join(pick.choice("abcdefghijklmnopqrstuvwxyz0123456789") for _ in range(count))

        for count in (1, 2, BLOCK, BLOCK + 1, 2 * BLOCK + 10):
            rows = range(count)
            self.check(["TEXT"] * 7,
                       [""] * count,
                       ["same"] * count,
                       [letters(pick.randrange(12)) for _ in rows],  # nothing to copy
                       ["".join(pick.choices(words, k=pick.randrange(6))) for _ in rows],
                       [f"https://example.org/page/{row}?from={row // 7}" for row in rows],
                       [("a", "b" * 63, "b" * 64, "c" * 65)[pick.randrange(4)] for _ in rows],  # few
                       ["a" * (row % 150) for row in rows])

    def test_long_texts(self):
        pick = random.Random(3)
        noise = "".join(pick.choice("abcdefgh") for _ in range(300_000))
        self.check(["TEXT"], [noise, "", noise[5:], "z" * 500_000, noise[:-1] + "z", "ab" * 100_000])

    def test_no_rows(self):
        self.load_columns(["BIGINT", "TEXT"], [[], []])
        self.query("SELECT * FROM visits", "")
        self.query("SELECT COUNT(*), MIN(c1) FROM visits", "0\tNULL\n")

    def test_packed(self):
        count = 4 * BLOCK
        self.load_columns(["BIGINT", "BIGINT", "TEXT"],
                          [[HIGH] * count, [HIGH - row % 4 for row in range(count)],
                           [f"https://example.org/a/long/address/{row // 9}" for row in range(count)]])
        sizes = [(self.db / "visits" / f"{i}.data").stat().st_size for i in range(3)]
        self.assertLess(sizes[0], 200)
        self.assertLess(sizes[1], count // 4 + 100)
        self.assertLess(sizes[2], count * 2)

    def test_other_version(self):
        self.load()
        (self.db / "visits" / "format").write_text("1\n")
        self.command("query", "SELECT COUNT(*) FROM visits", error="stored by another version of Magpie")
        (self.db / "visits" / "format").unlink()
        self.command("query", "SELECT COUNT(*) FROM visits", error="stored by another version of Magpie")

    def test_damaged(self):
        """Damage gives an error or wrong values, but the command always ends by itself."""
        pick = random.Random(4)
        count = BLOCK + 100
        columns = [[pick.randint(LOW, HIGH) for _ in range(count)], [row // 50 for row in range(count)],
                   [pick.choice((1, 1 << 40)) for _ in range(count)],
                   [f"https://example.org/{row % 3000}/{pick.randrange(99)}" for row in range(count)]]
        self.load_columns(["BIGINT"] * 3 + ["TEXT"], columns)
        for column, part in [(column, part) for column in range(4) for part in ("data", "blocks")]:
            path = self.db / "visits" / f"{column}.{part}"
            good = path.read_bytes()
            path.write_bytes(good[:-1])
            self.command("query", f"SELECT c{column} FROM visits", error="is damaged")
            for _ in range(12):
                bad = bytearray(good)
                # The start of a block says how the rest is packed.
                at = pick.randrange(min(60, len(bad)) if pick.random() < 0.6 else len(bad))
                bad[at] ^= 1 << pick.randrange(8)
                path.write_bytes(bad)
                result = subprocess.run([MAGPIE, "query", "--db", self.db, "--tsv", f"SELECT c{column} FROM visits"],
                                        capture_output=True, timeout=15)
                self.assertIn(result.returncode, (0, 1), (column, at, result.stderr))
                if result.returncode:
                    self.assertIn(b"is damaged", result.stderr)
            path.write_bytes(good)
        self.query("SELECT COUNT(*) FROM visits", f"{count}\n")
