"""Read register members and units from one filtered TableGen dump.

Only evaluate requested classes. A target may use a subset of LLVM's
registers without modeling unrelated classes such as register tuples.
Names here are TableGen names. The target writer chooses Python spellings.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field
from typing import Any

type Record = dict[str, Any]


@dataclass(slots=True)
class RegisterClasses:
    records: dict[str, Record]
    _cache: dict[str, tuple[str, ...]] = field(default_factory=dict, init=False)

    def members(self, name: str) -> tuple[str, ...]:
        """Expand a register or class in allocation order."""
        if name in self._cache:
            return self._cache[name]
        record = self.records[name]
        classes = record["!superclasses"]
        if "Register" in classes:
            return (name,)
        if "RegisterClass" not in classes:
            raise ValueError(f"Unsupported register definition {name}")
        members = self._expression(record["MemberList"])
        if not members:
            raise ValueError(f"Empty register class {name}")
        self._cache[name] = members
        return members

    def _expression(self, expr: Record) -> tuple[str, ...]:
        if expr["kind"] == "def":
            return self.members(expr["def"])
        operator = expr["operator"]["def"]
        args = [value for value, _ in expr["args"]]
        if operator == "add":
            return tuple(member for arg in args for member in self._expression(arg))
        if operator == "sequence":
            pattern, begin, end = args
            return tuple(
                member
                for i in range(begin, end + 1)
                for member in self.members(pattern.replace("%u", str(i)))
            )
        # Keep the order of the first operand, which breaks allocator ties.
        if operator == "and":
            first, second = args
            keep = set(self._expression(second))
            return tuple(member for member in self._expression(first) if member in keep)
        if operator == "sub":
            first, *rest = args
            omit = {member for arg in rest for member in self._expression(arg)}
            return tuple(
                member for member in self._expression(first) if member not in omit
            )
        raise ValueError(f"Unsupported register set operator {operator}")


@dataclass(slots=True)
class RegisterSpec:
    name: str
    sub_registers: dict[str, str]
    register_units: int


def register_units(
    records: dict[str, Record], names: Iterable[str]
) -> tuple[dict[str, RegisterSpec], list[str]]:
    """Assign units to the requested registers and their subregisters.

    Each round emits registers whose children have all been emitted in
    previous rounds, ordered by name within a round. This also fixes the
    order of the generated definitions.
    """
    pending = list(names)
    children: dict[str, dict[str, str]] = {}
    while pending:
        name = pending.pop()
        if name in children:
            continue
        record = records[name]
        if "Register" not in record["!superclasses"]:
            raise ValueError(f"Unsupported register definition {name}")
        children[name] = {
            index["def"]: sub["def"]
            for index, sub in zip(
                record["SubRegIndices"], record["SubRegs"], strict=True
            )
        }
        pending.extend(children[name].values())

    registers: dict[str, RegisterSpec] = {}
    units: list[str] = []
    while children:
        ready = sorted(
            name
            for name, subs in children.items()
            if all(sub in registers for sub in subs.values())
        )
        if not ready:
            raise ValueError("Cyclic subregister definitions")
        for name in ready:
            subs = children.pop(name)
            mask = 0
            if not subs or not records[name]["CoveredBySubRegs"]:
                mask = 1 << len(units)
                units.append(name)
            for sub in subs.values():
                mask |= registers[sub].register_units
            registers[name] = RegisterSpec(name, subs, mask)
    return registers, units
