#!/usr/bin/env python3
import json
import sys

filename = sys.argv[1]
classes = set(sys.argv[2:])

with open(filename, "rb") as fp:
    data = json.load(fp)

new_data = {}
for key, value in data.items():
    if not isinstance(value, dict):
        continue
    superclasses = value.get("!superclasses", ())
    keep = False
    for c in superclasses:
        if c in classes:
            keep = True
            break
    if keep:
        new_data[key] = value

json.dump(new_data, sys.stdout, indent=2, sort_keys=True)
