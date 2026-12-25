import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

import click
from click.testing import CliRunner


class Visible(unittest.TestCase):
    def test_a_colored_name_lines_up(self):
        f = click.HelpFormatter(width=60)
        f.write_dl([(click.style("--quiet", fg="red"), "Say less."), ("--verbose", "Say more.")])
        self.assertEqual(click.unstyle(f.getvalue()), "--quiet    Say less.\n--verbose  Say more.\n")
