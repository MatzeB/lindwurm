"""Read subtarget features and processors from the filtered TableGen dump.

ISA features include their transitive implications. Keep tuning features
separate, as listed for the processor. The target interprets its model.
"""

from __future__ import annotations

from llvmtables import Record, def_name


def _closure(
    name: str, implies: dict[str, list[str]], cache: dict[str, set[str]]
) -> set[str]:
    """Everything `name` implies, transitively, without itself."""
    result = cache.get(name)
    if result is not None:
        return result
    result = set()
    for implied in implies[name]:
        result.add(implied)
        result |= _closure(implied, implies, cache)
    cache[name] = result
    return result


def feature_implications(data: dict[str, Record]) -> dict[str, list[str]]:
    """Map each feature record name to the sorted names it implies."""
    features = sorted(
        name
        for name, record in data.items()
        if "SubtargetFeature" in record["!superclasses"]
    )
    implies = {
        name: sorted(def_name(value) for value in data[name]["Implies"])
        for name in features
    }
    cache: dict[str, set[str]] = {}
    return {name: sorted(_closure(name, implies, cache)) for name in features}


def processor_records(data: dict[str, Record]) -> list[Record]:
    return sorted(
        (record for record in data.values() if "Processor" in record["!superclasses"]),
        key=lambda record: record["Name"],
    )


def processor_features(
    record: Record, implications: dict[str, list[str]]
) -> tuple[list[str], list[str]]:
    own = [def_name(value) for value in record["Features"]]
    closed = set(own)
    for name in own:
        closed.update(implications[name])
    tuning = sorted({def_name(value) for value in record["TuneFeatures"]})
    return sorted(closed), tuning
