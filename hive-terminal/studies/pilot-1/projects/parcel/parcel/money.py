"""Whole cents. No floats anywhere."""


def percent(amount, basis_points):
    """amount * basis_points / 10000, rounded half up. Works for negative amounts too, away from zero."""
    if not isinstance(amount, int) or not isinstance(basis_points, int):
        raise ValueError("amounts are whole cents")
    sign = -1 if amount * basis_points < 0 else 1
    return sign * ((abs(amount * basis_points) + 5000) // 10000)


def show(amount):
    sign = "-" if amount < 0 else ""
    return "%s%d.%02d" % (sign, abs(amount) // 100, abs(amount) % 100)


def parse(text):
    text = text.strip()
    sign = -1 if text.startswith("-") else 1
    whole, dot, cents = text.lstrip("-").partition(".")
    if not whole.isdigit() or (dot and (len(cents) != 2 or not cents.isdigit())):
        raise ValueError("not an amount: %r" % text)
    return sign * (int(whole) * 100 + int(cents or 0))
