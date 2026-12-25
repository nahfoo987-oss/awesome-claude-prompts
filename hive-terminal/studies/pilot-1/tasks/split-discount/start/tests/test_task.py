import unittest

from parcel import discount


class Task(unittest.TestCase):
    def test_adds_up(self):
        self.assertEqual(discount.split(100, [1, 1, 1]), [34, 33, 33])
        self.assertEqual(discount.split(50, [399, 799]), [17, 33])
