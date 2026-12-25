"""One line for each parcel, then the total."""

import csv
import io

from . import money


def rows(items):
    """items: (reference, cents)"""
    out = [(ref, money.show(cents)) for ref, cents in items]
    out.append(("Total", money.show(sum(c for _, c in items))))
    return out


def as_csv(items):
    f = io.StringIO()
    csv.writer(f, lineterminator="\n").writerows([("Parcel", "Amount")] + rows(items))
    return f.getvalue()
