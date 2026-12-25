import unittest

from parcel import quote, rates


class Hidden(unittest.TestCase):
    def test_every_limit(self):
        for zone, brackets in rates.BRACKETS.items():
            for i, (limit, cents) in enumerate(brackets):
                self.assertEqual(rates.price(zone, limit), cents)
                self.assertEqual(rates.price(zone, limit - 1), cents)
                if i + 1 < len(brackets):
                    self.assertEqual(rates.price(zone, limit + 1), brackets[i + 1][1])

    def test_table_is_unchanged(self):
        self.assertEqual([b[0] for b in rates.BRACKETS["near"]], [1000, 2000, 5000, 10000, 31500])
        self.assertEqual(rates.heaviest("far"), 31500)

    def test_refused(self):
        for grams in (31501, 0, -5):
            with self.assertRaises(ValueError):
                rates.price("near", grams)

    def test_charged_weight_is_reported_unchanged(self):
        q = quote.quote("10115", 31500, (10, 10, 10))
        self.assertEqual((q["price"], q["charged_grams"]), (1649, 31500))
