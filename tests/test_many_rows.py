"""Enough rows, groups and text that threads share the reading, the filtering and the grouping."""

from database import Database


class ManyRows(Database):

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

    def test_many_groups(self):
        groups = {}
        for number, kind, size, _ in self.rows:
            groups.setdefault(kind, []).append((number, size))
        counted = [(kind, len(of)) for kind, of in groups.items()]
        # Groups that tie stay in the order in which they first appear.
        most = sorted(counted, key=lambda group: -group[1])
        for skip in (0, 37, len(counted) - 3):
            self.expect(f"SELECT Kind, COUNT(*) AS n FROM events GROUP BY Kind ORDER BY n DESC LIMIT 10 OFFSET {skip}",
                        most[skip:skip + 10])
        self.expect("SELECT Kind, COUNT(*) FROM events GROUP BY Kind LIMIT 7 OFFSET 20000", counted[20000:20007])
        self.expect("SELECT Kind, COUNT(*) FROM events GROUP BY Kind LIMIT 0", [])
        self.expect("SELECT Kind, COUNT(*) FROM events GROUP BY Kind HAVING COUNT(*) > 3 ORDER BY Kind DESC LIMIT 20",
                    sorted((group for group in counted if group[1] > 3), reverse=True)[:20])
        self.expect("SELECT Kind, COUNT(*) FROM events GROUP BY Kind ORDER BY COUNT(*) * 1000 - Kind LIMIT 40",
                    sorted(counted, key=lambda group: group[1] * 1000 - group[0])[:40])
        self.expect("SELECT Kind, MIN(Id), SUM(Size) FROM events GROUP BY Kind ORDER BY MIN(Id) LIMIT 30",
                    sorted(((kind, min(n for n, _ in of), sum(size for _, size in of)) for kind, of in groups.items()),
                           key=lambda group: group[1])[:30])

    def test_numbers_as_keys(self):
        self.assertEqual(len({row[0] for row in self.rows}), len(self.rows))
        self.assertLess(min(self.rows)[0], 0)
        self.expect("SELECT Id, COUNT(*), SUM(Kind), MIN(Page) FROM events GROUP BY Id",
                    [(number, 1, kind, page) for number, kind, _, page in self.rows])
        sizes = {}
        for number, _, size, page in self.rows:
            sizes.setdefault((size, page[:7]), []).append(number)
        self.expect("SELECT Size, REGEXP_REPLACE(Page, '^(/page/.).*$', '\\1') AS k, COUNT(*), SUM(Id), MIN(Id), MAX(Id) "
                    "FROM events GROUP BY Size, k",
                    [(size, page, len(of), sum(of), min(of), max(of)) for (size, page), of in sizes.items()])
        # Keys that differ only above their lowest 64 bits.
        counts = {}
        for _, _, size, _ in self.rows:
            counts[size << 64] = counts.get(size << 64, 0) + 1
        self.expect("SELECT Size * 4294967296 * 4294967296 AS k, COUNT(*) FROM events GROUP BY k", counts.items())

    def test_keys_that_others_decide(self):
        groups = {}
        for _, kind, size, _ in self.rows:
            groups[kind, size] = groups.get((kind, size), 0) + 1
        self.expect("SELECT Kind, Kind - 1, Size, Kind * Size, COUNT(*) FROM events GROUP BY 1, 2, 3, 4 LIMIT 5000",
                    [(kind, kind - 1, size, kind * size, n) for (kind, size), n in groups.items()][:5000])
        # Here nothing decides the others, so rows that differ have to stay apart by what the keys come to.
        halves = {}
        for _, kind, size, _ in self.rows:
            key = (size > 0, kind > 20000)
            halves[key] = halves.get(key, 0) + 1
        self.expect("SELECT CASE WHEN Size > 0 THEN 1 ELSE 0 END AS a, CASE WHEN Kind > 20000 THEN 1 ELSE 0 END AS b, "
                    "COUNT(*) FROM events GROUP BY a, b", [(int(a), int(b), n) for (a, b), n in halves.items()])
        self.expect("SELECT 5, COUNT(*) FROM events GROUP BY 1", [(5, len(self.rows))])
        self.expect("SELECT 5, COUNT(*) FROM events WHERE Kind < 0 GROUP BY 1", [])

    def test_keys_from_text(self):
        pages, digits = {}, {}
        for row in self.rows:
            pages[row[3]] = pages.get(row[3], 0) + 1
            digits.setdefault(row[3][6], []).append(row[3])
        first = r"REGEXP_REPLACE(Page, '^/page/(.).*$', '\1')"
        self.expect(f"SELECT {first} AS k, COUNT(*) AS n, MIN(Page) FROM events GROUP BY k ORDER BY n DESC, k",
                    sorted(((k, len(of), min(of)) for k, of in digits.items()), key=lambda row: (-row[1], row[0])))
        self.expect(f"SELECT Page, {first}, COUNT(*) FROM events GROUP BY 1, 2 ORDER BY 1 LIMIT 9",
                    [(page, page[6], n) for page, n in sorted(pages.items())[:9]])

        # So many groups that threads group most rows only after they are shared out.
        both = {}
        for number, kind, _, page in self.rows:
            both.setdefault((page[6], kind), []).append(number)
        self.assertGreater(len(both), 20000)
        self.expect(f"SELECT {first}, Kind, COUNT(*), MAX(Id) FROM events GROUP BY 1, 2",
                    [(k, kind, len(of), max(of)) for (k, kind), of in both.items()])
        self.expect(f"SELECT Kind, {first}, COUNT(*) AS n FROM events GROUP BY 1, 2 ORDER BY n DESC LIMIT 9 OFFSET 20",
                    [(kind, k, len(of)) for (k, kind), of in sorted(both.items(), key=lambda it: -len(it[1]))[20:29]])

        # So many groups again, but most rows go in one that is known.
        parts = {}
        for number, kind, _, page in self.rows:
            parts.setdefault((page.split("/")[2], min(kind // 9000, 4)), []).append(number)
        self.assertGreater(len(parts), 4096)
        self.expect(r"SELECT REGEXP_REPLACE(Page, '^/page/(\d+)/.*$', '\1') AS k, CASE WHEN Kind < 9000 THEN 0 "
                    "WHEN Kind < 18000 THEN 1 WHEN Kind < 27000 THEN 2 WHEN Kind < 36000 THEN 3 ELSE 4 END AS part, "
                    "COUNT(*), MIN(Id), MAX(Id) FROM events GROUP BY k, part",
                    [(k, part, len(of), min(of), max(of)) for (k, part), of in parts.items()])

    def test_columns_that_are_only_shown(self):
        by_id = sorted(self.rows)
        self.assertEqual(by_id[0], self.rows[0])
        self.expect("SELECT * FROM events ORDER BY Id LIMIT 3", by_id[:3])
        self.expect("SELECT * FROM events LIMIT 2 OFFSET 69999", self.rows[69999:])
        self.expect("SELECT Page, Kind, Page FROM events WHERE Page LIKE '%/77/x%' ORDER BY Size, Id DESC LIMIT 4 OFFSET 1",
                    [(row[3], row[1], row[3]) for row in
                     sorted((row for row in self.rows if "/77/x" in row[3]), key=lambda row: (row[2], -row[0]))[1:5]])
        some = [row for row in self.rows if row[2] == 7]
        self.assertLess(len(some), 1000)
        self.expect("SELECT * FROM events WHERE Size = 7", some)
        many = [row for row in self.rows if row[1] < 3000]
        self.assertGreater(len(many), 1000)
        self.expect("SELECT Page, Id FROM events WHERE Kind < 3000", [(row[3], row[0]) for row in many])
        self.expect("SELECT * FROM events WHERE Kind < 0", [])

    def test_rows_that_numbers_rule_out(self):
        def pages(rows):
            counts = {}
            for row in rows:
                counts[row[3]] = counts.get(row[3], 0) + 1
            return list(counts.items())

        # Rows in short runs, from the first row on, and rows that are far apart.
        runs = [row for row in self.rows if row[2] < -45]
        self.assertEqual(runs[:6], self.rows[:5] + [self.rows[100]])
        apart = [row for row in self.rows if row[1] < 3000]
        for some in (runs, apart):
            self.assertLess(len(some), len(self.rows) / 8)
        by_page = "SELECT Page, COUNT(*) FROM events WHERE {} GROUP BY Page"
        self.expect(by_page.format("Size < -45"), pages(runs))
        self.expect(by_page.format("Kind < 3000"), pages(apart))
        self.expect(by_page.format("Page LIKE '/page/7%' AND Size < -45 AND Page <> '/page/7'"),
                    pages(row for row in runs if row[3].startswith("/page/7")))
        self.expect(by_page.format("Size < -45 AND (Kind < 3000 OR Page LIKE '/page/7%')"),
                    pages(row for row in runs if row[1] < 3000 or row[3].startswith("/page/7")))
        self.expect(by_page.format("Kind < 0"), [])
        self.expect("SELECT COUNT(*), SUM(Id), MIN(Page) FROM events WHERE Kind < 3000",
                    [(len(apart), sum(row[0] for row in apart), min(row[3] for row in apart))])
        self.expect("SELECT COUNT(*) FROM events WHERE Kind < 0", [(0,)])

        # Here text alone rules out rows, or numbers rule out too few.
        for op, test in (("<", str.__lt__), (">=", str.__ge__), ("=", str.__eq__)):
            page = self.rows[77][3]
            self.expect(by_page.format(f"Page {op} '{page}'"), pages(row for row in self.rows if test(row[3], page)))
        self.expect(by_page.format("Size > -45 AND Page < '/page/2'"),
                    pages(row for row in self.rows if row[2] > -45 and row[3] < "/page/2"))

    def test_damage(self):
        with (self.db / "events" / "3.blocks").open("r+b") as file:
            file.write(b"\xff" * 8)
        self.command("query", "SELECT COUNT(*) FROM events WHERE Page LIKE '%x'", error="is damaged")
        self.command("query", "SELECT Page FROM events LIMIT 1", error="is damaged")
        self.command("query", "SELECT Page, COUNT(*) FROM events WHERE Size < -45 GROUP BY Page", error="is damaged")
        self.command("query", "SELECT Page FROM events LIMIT 1 OFFSET 5", error="is damaged")
        self.expect("SELECT Id FROM events LIMIT 1 OFFSET 5", [self.rows[5][:1]])
