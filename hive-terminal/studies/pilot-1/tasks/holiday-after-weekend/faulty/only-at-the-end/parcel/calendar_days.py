"""Working days. Holidays are given by the caller, as dates."""

from datetime import timedelta


def is_working(day, holidays=()):
    return day.weekday() < 5 and day not in holidays


def add_working_days(day, count, holidays=()):
    """The working day that comes `count` working days after `day`. With 0, `day` itself or the next working day."""
    if count < 0:
        raise ValueError("count can't be negative")
    while not is_working(day, holidays):
        day += timedelta(days=1)
    for _ in range(count):
        day += timedelta(days=1)
        if day in holidays:
            day += timedelta(days=1)
        while day.weekday() >= 5:
            day += timedelta(days=1)
    while not is_working(day, holidays):
        day += timedelta(days=1)
    return day
