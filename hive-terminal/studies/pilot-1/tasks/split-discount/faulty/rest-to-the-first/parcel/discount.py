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
    whole = sum(amounts)
    if total < 0 or min(amounts, default=0) < 0 or whole <= 0:
        raise ValueError("needs amounts above zero")
    shares = [total * a // whole for a in amounts]
    shares[0] += total - sum(shares)
    return shares
