import unittest
from datetime import date

from parcel import calendar_days, discount, invoice, labels, money, quote, rates, size, tracking, zones


class Basics(unittest.TestCase):
    def test_money(self):
        self.assertEqual(money.percent(399, 500), 20)
        self.assertEqual(money.show(-1205), "-12.05")
        self.assertEqual(money.parse("12.05"), 1205)

    def test_zone(self):
        self.assertEqual([zones.zone(p) for p in ("10115", "80331", "25980")], ["near", "far", "island"])

    def test_price(self):
        self.assertEqual(rates.price("near", 1500), 499)
        with self.assertRaises(ValueError):
            rates.price("near", 40000)

    def test_size(self):
        self.assertEqual(size.charged_weight(500, (30, 20, 10)), 1200)

    def test_days(self):
        self.assertEqual(calendar_days.add_working_days(date(2026, 12, 7), 2), date(2026, 12, 9))

    def test_quote(self):
        self.assertEqual(quote.quote("80331", 2300, (30, 20, 10), 60)["price"], 719)

    def test_rest(self):
        self.assertEqual(discount.basis_points(9), 0)
        self.assertEqual(invoice.rows([("A", 399), ("B", 1)])[-1], ("Total", "4.00"))
        self.assertEqual(tracking.parse_event("2026-12-24T10:00:00|DELIVERED|Berlin")["place"], "Berlin")
        self.assertEqual(labels.label("Kim", "Weg 1", "10115", "Berlin"), "Kim\nWeg 1\n10115 Berlin")
