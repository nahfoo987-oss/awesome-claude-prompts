"""Tracking events from the depots. One line for each: time|status|place"""

from datetime import datetime, timezone

STATUSES = ("ACCEPTED", "IN_TRANSIT", "OUT_FOR_DELIVERY", "DELIVERED", "RETURNED")


def parse_event(line):
    parts, now, escaped = [], "", False
    for c in line.rstrip("\n"):
        if escaped:
            if c not in "|\\":
                raise ValueError("bad escape: %r" % line)
            now, escaped = now + c, False
        elif c == "\\":
            escaped = True
        elif c == "|":
            parts.append(now)
            now = ""
        else:
            now += c
    if escaped:
        raise ValueError("bad escape: %r" % line)
    parts.append(now)
    if len(parts) != 3:
        raise ValueError("an event has three parts: %r" % line)
    time, status, place = parts
    if status not in STATUSES:
        raise ValueError("unknown status: %r" % status)
    return {"time": datetime.fromisoformat(time), "status": status, "place": place}


def read_events(text):
    return [parse_event(line) for line in text.splitlines() if line.strip()]


def latest(text):
    """The newest event, or None. Times without an offset are UTC. Of equal times the later line wins."""
    best = None
    for event in read_events(text):
        if best is None or event["time"] >= best["time"]:
            best = event
    return best


def moment(event):
    time = event["time"]
    return time if time.tzinfo else time.replace(tzinfo=timezone.utc)
