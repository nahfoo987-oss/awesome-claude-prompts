import unittest

from parcel import quote


class Task(unittest.TestCase):
    def test_exactly_two_kilos(self):
        self.assertEqual(quote.quote("10115", 2000, (10, 10, 10))["price"], 499)
