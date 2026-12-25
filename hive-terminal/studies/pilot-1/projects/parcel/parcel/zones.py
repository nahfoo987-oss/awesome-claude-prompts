"""Which zone a German postcode is in, seen from the depot in Berlin."""

NEAR = ("10", "12", "13", "14", "15", "16")
ISLANDS = ("25849", "25859", "25863", "25869", "25980", "26465", "26474", "26486", "26548", "26571", "26579", "26757", "27498")


def zone(postcode):
    if len(postcode) != 5 or not postcode.isdigit():
        raise ValueError("not a postcode: %r" % postcode)
    if postcode in ISLANDS:
        return "island"
    if postcode[:2] in NEAR:
        return "near"
    return "far"


def transit_days(name):
    return {"near": 1, "far": 2, "island": 4}[name]
