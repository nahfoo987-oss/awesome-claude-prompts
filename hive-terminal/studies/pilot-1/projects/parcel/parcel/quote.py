"""Puts zone, weight, price and days together."""

from . import calendar_days, discount, rates, size, zones


def quote(postcode, grams, sides, parcels_a_month=0):
    where = zones.zone(postcode)
    weight = size.charged_weight(grams, sides)
    full = rates.price(where, weight)
    return {"zone": where, "charged_grams": weight, "price": full - discount.discount(full, parcels_a_month)}


def arrival(postcode, sent, holidays=()):
    return calendar_days.add_working_days(sent, zones.transit_days(zones.zone(postcode)), holidays)
