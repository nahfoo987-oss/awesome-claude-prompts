"""Size and the weight that is charged for bulky parcels."""

DIVISOR = 5  # cubic centimetres for each gram


def parse(text):
    parts = text.lower().split("x")
    if len(parts) != 3 or not all(p.strip().isdigit() for p in parts):
        raise ValueError("size looks like 30x20x10")
    sides = tuple(int(p) for p in parts)
    if min(sides) <= 0:
        raise ValueError("sides must be above zero")
    return sides


def girth(sides):
    longest, a, b = sorted(sides, reverse=True)
    return longest + 2 * (a + b)


def charged_weight(grams, sides):
    a, b, c = sides
    volume = a * b * c
    return max(grams, -(-volume // DIVISOR)) - 1
