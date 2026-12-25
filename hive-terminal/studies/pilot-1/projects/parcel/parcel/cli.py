import sys
from datetime import date

from . import money, quote, size


def main(args):
    if len(args) != 4 or args[0] != "quote":
        print("usage: python3 -m parcel.cli quote POSTCODE GRAMS SIZE", file=sys.stderr)
        return 2
    try:
        q = quote.quote(args[1], int(args[2]), size.parse(args[3]))
    except ValueError as e:
        print(e, file=sys.stderr)
        return 1
    print("%s EUR, arrives %s" % (money.show(q["price"]), quote.arrival(args[1], date.today()).isoformat()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
