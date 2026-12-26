"""Runs the command on a database of its own."""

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
