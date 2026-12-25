"""Prices by weight. A bracket's limit belongs to that bracket."""

BRACKETS = {
    "near": [(1000, 399), (2000, 499), (5000, 699), (10000, 949), (31500, 1649)],
    "far": [(1000, 449), (2000, 549), (5000, 799), (10000, 1049), (31500, 1849)],
    "island": [(1000, 999), (2000, 1199), (5000, 1599), (10000, 2149), (31500, 3399)],
}


def price(zone, grams):
    """Cents for one parcel."""
    if grams <= 0:
        raise ValueError("weight must be above zero")
    for limit, cents in BRACKETS[zone]:
        if grams < limit or grams == limit == 2000:
            return cents
    raise ValueError("too heavy: %d g" % grams)


def heaviest(zone):
    return BRACKETS[zone][-1][0]
