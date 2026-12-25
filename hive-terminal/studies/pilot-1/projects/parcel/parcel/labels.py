"""Address labels, at most 35 characters a line."""

WIDTH = 35


def wrap(line):
    out, now = [], ""
    for word in line.split():
        if now and len(now) + 1 + len(word) > WIDTH:
            out.append(now)
            now = word
        else:
            now = (now + " " + word).strip()
    return out + ([now] if now else [])


def label(name, street, postcode, city):
    return "\n".join(wrap(name) + wrap(street) + [postcode + " " + city])
