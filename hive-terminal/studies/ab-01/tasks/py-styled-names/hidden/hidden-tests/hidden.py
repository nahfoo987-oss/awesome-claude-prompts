import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

import click
from click.testing import CliRunner


def table(rows, **more):
    f = click.HelpFormatter(width=60)
    f.write_dl(rows, **more)
    return f.getvalue()


def red(s):
    return click.style(s, fg="red", bold=True)


class Hidden(unittest.TestCase):
    def same(self, rows, **more):
        plain = table(rows, **more)
        for pick in ([0], [1], [0, 1]):
            styled = table([(red(a) if i in pick else a, b) for i, (a, b) in enumerate(rows)], **more)
            self.assertEqual(click.unstyle(styled), plain)
            self.assertIn("\x1b[31m", styled)

    def test_short_names(self):
        self.same([("--quiet", "Say less."), ("--verbose", "Say more.")])

    def test_a_name_near_the_limit(self):
        self.same([("--" + "a" * 28, "Exactly thirty."), ("-b", "Short.")])

    def test_a_name_past_the_limit(self):
        self.same([("--" + "a" * 40, "Goes on the next line."), ("-b", "Short.")])

    def test_names_just_past_the_limit(self):
        for n in (31, 32, 33):
            self.same([("-" * n, "Goes on the next line."), ("-b", "Short.")])
            self.assertIn("-" * n + "\n" + " " * 32 + "Goes on", table([("-" * n, "Goes on the next line."), ("-b", "Short.")]))

    def test_a_small_limit_and_long_text(self):
        self.same([("--name", "word " * 30), ("--other-name", "word " * 30)], col_max=8, col_spacing=3)

    def test_plain_tables_are_as_before(self):
        self.assertEqual(table([("-a", "A."), ("-long", "B."), ("-c", "")]), "-a     A.\n-long  B.\n-c\n")

    def test_colored_text(self):
        self.assertEqual(click.unstyle(table([("-a", red("Red."))])), "-a  Red.\n")

    def test_a_real_program(self):
        @click.command(context_settings={"max_content_width": 60})
        @click.option("--count", help="How many.")
        def go(count):
            "Go."
        out = CliRunner().invoke(go, ["--help"]).output
        self.assertIn("  --count TEXT  How many.\n  --help        Show this message and exit.\n", out)
