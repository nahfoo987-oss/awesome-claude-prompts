"""Discounts for customers who send a lot."""

from . import money

STEPS = [(100, 1500), (50, 1000), (10, 500)]  # parcels a month, basis points


def basis_points(parcels_a_month):
    for least, points in STEPS:
        if parcels_a_month >= least:
            return points
    return 0


def discount(total, parcels_a_month):
    return money.percent(total, basis_points(parcels_a_month))


def split(total, amounts):
    """Shares a discount among parcels in proportion to their amounts. The shares add up to exactly `total`."""
    if not isinstance(total, int) or not all(isinstance(a, int) for a in amounts):
        raise ValueError("amounts are whole cents")
    whole = sum(amounts)
    if total < 0 or min(amounts, default=0) < 0 or whole <= 0:
        raise ValueError("needs amounts above zero")
    shares = [int(total * a / whole) for a in amounts]
    order = sorted(range(len(amounts)), key=lambda i: (-(total * amounts[i] % whole), i))
    for i in order[: total - sum(shares)]:
        shares[i] += 1
    return shares
