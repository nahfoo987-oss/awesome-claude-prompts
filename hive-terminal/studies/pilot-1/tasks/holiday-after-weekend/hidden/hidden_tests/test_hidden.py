import unittest
from datetime import date, timedelta

from parcel import calendar_days, quote


def slow(day, count, holidays):
    ok = [d for d in (day + timedelta(days=n) for n in range(90)) if d.weekday() < 5 and d not in holidays]
    return ok[count]


class Hidden(unittest.TestCase):
    def test_all_starts(self):
        sets = [[], [date(2026, 12, 25), date(2026, 12, 28)], [date(2026, 12, 24), date(2026, 12, 25), date(2026, 12, 28), date(2026, 12, 29), date(2027, 1, 1)], [date(2026, 12, 26)]]
        for holidays in sets:
            for n in range(30):
                for count in range(6):
                    day = date(2026, 12, 10) + timedelta(days=n)
                    self.assertEqual(calendar_days.add_working_days(day, count, holidays), slow(day, count, holidays), (day, count, holidays))

    def test_island(self):
        self.assertEqual(quote.arrival("25980", date(2026, 12, 23), [date(2026, 12, 25), date(2026, 12, 28)]), date(2026, 12, 31))

    def test_negative(self):
        with self.assertRaises(ValueError):
            calendar_days.add_working_days(date(2026, 12, 10), -1)
