import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

import click
from click.testing import CliRunner


class Hidden(unittest.TestCase):
    def test_units(self):
        size = click.ByteSize()
        for text, want in {"0": 0, "007": 7, "10b": 10, "3 B": 3, "1k": 1000, "1K": 1000, "2m": 2 * 10**6, "2G": 2 * 10**9, "1t": 10**12,
                           "1kb": 1000, "1KB": 1000, "1MB": 10**6, "1gB": 10**9, "1TB": 10**12, "1kib": 1024, "1MiB": 2**20, "1GIB": 2**30, "1TiB": 2**40,
                           "  4  kB  ": 4000, "0.5KiB": 512, "10.0": 10, "0.001kB": 1}.items():
            with self.subTest(text):
                got = size.convert(text, None, None)
                self.assertEqual(got, want)
                self.assertIs(type(got), int)

    def test_exact(self):
        size = click.ByteSize()
        self.assertEqual(size.convert("1.1GB", None, None), 1100000000)
        self.assertEqual(size.convert("4.35kB", None, None), 4350)
        self.assertEqual(size.convert("9007199254740993", None, None), 9007199254740993)
        self.assertEqual(size.convert("9007.199254740993TB", None, None), 9007199254740993)
        self.assertEqual(size.convert("0.1" + "0" * 60 + "kB", None, None), 100)

    def test_refused(self):
        size = click.ByteSize()
        for bad in ("", " ", "kB", ".5", "5.", "1e3", "+1", "-1", "1_000", "1,5kB", "10 miles", "1 k B", "1kk", "0.5", "1.0001kB", "0.3KiB", "nan", "inf", "1.5.2", ".5kB", "5.kB", "+1kB",
                    "0.0000000000000000000000000000001TB", -1, 1.5, True, False, None, b"10"):
            with self.subTest(repr(bad)):
                with self.assertRaises(click.BadParameter) as e:
                    size.convert(bad, None, None)
                self.assertEqual(e.exception.message, f"{bad!r} is not a valid size.")

    def test_in_a_program(self):
        @click.command()
        @click.option("--limit", type=click.ByteSize(), default=4096, show_default=True)
        def go(limit):
            click.echo(repr(limit))
        run = CliRunner().invoke
        self.assertEqual(run(go, []).output, "4096\n")
        self.assertEqual(run(go, ["--limit", "2 MiB"]).output, "2097152\n")
        bad = run(go, ["--limit", "lots"])
        self.assertEqual(bad.exit_code, 2)
        self.assertIn("Invalid value for '--limit': 'lots' is not a valid size.", bad.output)
        self.assertIn("--limit SIZE", run(go, ["--help"]).output)
        self.assertEqual(click.ByteSize().to_info_dict()["name"], "size")
