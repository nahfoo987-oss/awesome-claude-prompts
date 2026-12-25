import unittest

from parcel import tracking


class Hidden(unittest.TestCase):
    def place(self, raw):
        return tracking.parse_event("2026-12-24T10:00:00|DELIVERED|" + raw)["place"]

    def test_escapes(self):
        self.assertEqual(self.place(r"C:\\x"), "C:\\x")
        self.assertEqual(self.place(r"a\\\|b"), "a\\|b")
        self.assertEqual(self.place(r"\|\|"), "||")
        self.assertEqual(self.place("plain"), "plain")

    def test_bad_lines(self):
        for raw in (r"a\n", "a\\", r"a\\|b"):
            with self.assertRaises(ValueError):
                self.place(raw)
        with self.assertRaises(ValueError):
            tracking.parse_event("2026-12-24T10:00:00|LOST|x")

    def test_mixed_offsets(self):
        text = "2026-12-24T10:00:00|ACCEPTED|utc\n2026-12-24T12:30:00+03:00|IN_TRANSIT|earlier\n"
        self.assertEqual(tracking.latest(text)["place"], "utc")
        self.assertEqual(tracking.latest("\n".join(reversed(text.splitlines())))["place"], "utc")

    def test_same_moment(self):
        text = "2026-12-24T10:00:00|ACCEPTED|a\n2026-12-24T11:00:00+01:00|IN_TRANSIT|b"
        self.assertEqual(tracking.latest(text)["place"], "b")
        self.assertEqual(tracking.latest("\n".join(reversed(text.splitlines())))["place"], "a")

    def test_event_is_as_parsed(self):
        line = "2026-12-24T10:00:00|DELIVERED|x"
        self.assertEqual(tracking.latest(line), tracking.parse_event(line))
