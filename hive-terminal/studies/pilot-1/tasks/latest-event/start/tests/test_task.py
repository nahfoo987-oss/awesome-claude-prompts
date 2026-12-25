import unittest

from parcel import tracking


class Task(unittest.TestCase):
    def test_escape(self):
        self.assertEqual(tracking.parse_event("2026-12-24T10:00:00|DELIVERED|Hall A\\|B")["place"], "Hall A|B")

    def test_latest(self):
        text = "2026-12-24T10:00:00+09:00|ACCEPTED|Tokyo\n2026-12-24T09:00:00+01:00|IN_TRANSIT|Berlin\n"
        self.assertEqual(tracking.latest(text)["place"], "Berlin")
        self.assertIsNone(tracking.latest(""))
