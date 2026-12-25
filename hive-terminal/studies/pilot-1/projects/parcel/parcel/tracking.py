"""Tracking events from the depots. One line for each: time|status|place"""

from datetime import datetime

STATUSES = ("ACCEPTED", "IN_TRANSIT", "OUT_FOR_DELIVERY", "DELIVERED", "RETURNED")


def parse_event(line):
    parts = line.rstrip("\n").split("|")
    if len(parts) != 3:
        raise ValueError("an event has three parts: %r" % line)
    time, status, place = parts
    if status not in STATUSES:
        raise ValueError("unknown status: %r" % status)
    return {"time": datetime.fromisoformat(time), "status": status, "place": place}


def read_events(text):
    return [parse_event(line) for line in text.splitlines() if line.strip()]
