"""Keep the records of the named TableGen classes from a --dump-json dump."""

from __future__ import annotations

import json
import sys


def main() -> None:
    classes = set(sys.argv[1:])
    data = json.load(sys.stdin)
    records = {
        name: record
        for name, record in data.items()
        if isinstance(record, dict)
        and not classes.isdisjoint(record.get("!superclasses", ()))
    }
    json.dump(records, sys.stdout, indent=2, sort_keys=True)


if __name__ == "__main__":
    main()
