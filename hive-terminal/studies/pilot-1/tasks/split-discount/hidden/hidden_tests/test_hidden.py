import unittest
import random

from parcel import discount


def slow(total, amounts):
    whole = sum(amounts)
    shares = [total * a // whole for a in amounts]
    left = {i: total * a % whole for i, a in enumerate(amounts)}
    while sum(shares) < total:
        i = max(left, key=lambda k: (left[k], -k))
        del left[i]
        shares[i] += 1
    return shares


class Hidden(unittest.TestCase):
    def test_random(self):
        r = random.Random(7)
        for _ in range(500):
            amounts = [r.randrange(0, 2000) for _ in range(r.randrange(1, 9))]
            if sum(amounts) == 0:
                continue
            total = r.randrange(0, 5000)
            self.assertEqual(discount.split(total, amounts), slow(total, amounts), (total, amounts))

    def test_huge_and_whole(self):
        total, amounts = 10**20 + 1, [10**18 + 3, 7, 10**17]
        self.assertEqual(discount.split(total, amounts), slow(total, amounts))
        self.assertTrue(all(type(x) is int for x in discount.split(100, [1, 2])))

    def test_refused(self):
        for total, amounts in ((-1, [1]), (5, []), (5, [0, 0]), (5, [3, -1])):
            with self.assertRaises(ValueError):
                discount.split(total, amounts)

    def test_input_is_kept(self):
        amounts = [3, 1, 2]
        discount.split(10, amounts)
        self.assertEqual(amounts, [3, 1, 2])
