"""TableGen records and storage shared by the machine table generators."""

import json
import re
from pathlib import Path

Record = dict


def def_name(value) -> str:
    """A reference to a record: a plain name, or `{"def": name, ...}`."""
    return value["def"] if isinstance(value, dict) else value


def load(path: Path) -> dict[str, Record]:
    with open(path, encoding="utf-8") as stream:
        data = json.load(stream)
    return {k: v for k, v in data.items() if isinstance(v, dict)}


def is_a(record: Record, name: str) -> bool:
    return name in record.get("!superclasses", ())


def closure(name, implies, cache):
    """Everything `name` implies, transitively, without itself."""
    result = cache.get(name)
    if result is None:
        result = set()
        for implied in implies[name]:
            result.add(implied)
            result |= closure(implied, implies, cache)
        cache[name] = result
    return result


def rust_units(units: int, limbs: int) -> str:
    parts = [f"{(units >> (64 * i)) & (2**64 - 1):#x}" for i in range(limbs)]
    return "RegisterUnits([" + ", ".join(parts) + "])"


def rust_str(s: str) -> str:
    return (
        '"'
        + s.replace("\\", "\\\\")
        .replace("\t", "\\t")
        .replace("\n", "\\n")
        .replace('"', '\\"')
        + '"'
    )


SAME_CONSTRAINT = re.compile(
    r"\$(?P<src>[a-zA-Z_][a-zA-Z0-9_]*) = \$(?P<dst>[a-zA-Z_][a-zA-Z0-9_]*)"
)
EARLY_CLOBBER = re.compile(r"@earlyclobber \$(?P<name>[a-zA-Z_][a-zA-Z0-9_]*)")


def register_class_of(data, value):
    """A RegisterOperand (GR32orGR64) stands for its register class."""
    if is_a(value, "RegisterOperand"):
        regclass = value.get("RegClass")
        if isinstance(regclass, dict):
            inner = data.get(regclass.get("def", ""), {})
            if is_a(inner, "RegisterClass"):
                return inner
    return value


def constraints(instance):
    """Both directions of each tie, early results and unsupported constraints."""
    unsupported = []
    same: dict[str, str] = {}
    early: list[str] = []
    constraints = instance.get("Constraints")
    if constraints:
        for constraint in constraints.split(","):
            constraint = constraint.strip()
            if (m := SAME_CONSTRAINT.match(constraint)) is not None:
                same[m.group("dst")] = m.group("src")
                same[m.group("src")] = m.group("dst")
            elif (m := EARLY_CLOBBER.match(constraint)) is not None:
                early.append(m.group("name"))
            else:
                unsupported.append(f"unsupported constraint '{constraint}'")
    return same, early, unsupported


def instruction_flags(path: Path):
    from llvmtables import instruction_flags

    with path.open(encoding="utf-8") as stream:
        return instruction_flags.parse(stream)


def layouts_in_order(layouts):
    """Property layouts are numbered at first use, in instruction order."""
    return {layout: i for i, layout in enumerate(dict.fromkeys(layouts))}


class OperandPool:
    """An equal ordered list of operand specs occupies one range."""

    def __init__(self):
        self.specs = []
        self.starts = {}

    def intern(self, key: tuple) -> int:
        start = self.starts.get(key)
        if start is None:
            start = self.starts[key] = len(self.specs)
            self.specs.extend(key)
        return start
