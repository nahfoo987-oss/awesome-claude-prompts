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
