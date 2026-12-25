import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))

import click
from click.testing import CliRunner


class Visible(unittest.TestCase):
    def test_sizes(self):
        size = click.ByteSize()
        self.assertEqual(size.convert("10", None, None), 10)
        self.assertEqual(size.convert("1.5kB", None, None), 1500)
        self.assertEqual(size.convert("2 KiB", None, None), 2048)
        with self.assertRaises(click.BadParameter):
            size.convert("10 miles", None, None)
