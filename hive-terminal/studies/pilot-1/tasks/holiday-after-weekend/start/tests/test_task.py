import unittest
from datetime import date

from parcel import quote


class Task(unittest.TestCase):
    def test_easter(self):
        self.assertEqual(quote.arrival("10115", date(2026, 4, 3), [date(2026, 4, 6)]), date(2026, 4, 7))
