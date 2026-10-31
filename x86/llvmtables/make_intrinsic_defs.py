#!/usr/bin/env python3
"""Generate llvm_ir/gen/intrinsics.py from the Intrinsic records of LLVM's
Intrinsics.td, which X86.td includes (a `llvm-tblgen --dump-json` dump,
filtered to Intrinsic, IntrinsicProperty, TypeInfoGen and
IntrinsicMemoryLocation records).

The generated module has

- `ATTRIBUTE_SETS`, the distinct function attribute sets, each a tuple of
  `(name, argument)` pairs as llvm_parse reads them: `("nounwind", None)`,
  `("memory", "argmem: readwrite")`;
- `INTRINSICS`, each intrinsic name (`"llvm.cttz"`) to whether it is
  overloaded, taking type suffixes (`llvm.cttz.i32`), and the index of its
  attribute set.

The sets are the ones `Intrinsic::getAttributes()` gives a function,
computed as LLVM's TableGen backend computes them (CodeGenIntrinsic and
IntrinsicEmitter): the IntrProperties in order, then the default
properties (`IntrinsicProperty<1>`: nocallback, nofree, nosync,
willreturn) unless DisableDefaultAttributes is set; nounwind unless the
intrinsic Throws; memory effects intersected from IntrNoMem, IntrReadMem,
IntrArgMemOnly and the others, unknown again for IntrHasSideEffects without
memory access, and printed as LLVM prints `memory(...)`. Argument
attributes are left out. Only the target-independent intrinsics and those
of x86 are listed: the backend selects no others.
"""

from __future__ import annotations

import json
import sys
from typing import Any

type Record = dict[str, Any]

TARGET_PREFIXES = ("", "x86")

# IRMemLocation in LLVM's order, with the names `memory(...)` prints;
# "other" is the default access kind and never printed by name.
LOCATIONS = (
    "argmem",
    "inaccessiblemem",
    "errnomem",
    "other",
    "target_mem0",
    "target_mem1",
)
ARGMEM, INACCESSIBLEMEM, _ERRNOMEM, OTHER, TARGET_MEM0, TARGET_MEM1 = range(6)
NONE, REF, MOD, MODREF = range(4)
MODREF_NAMES = ("none", "read", "write", "readwrite")

# TableGen's IntrinsicMemoryLocation records for IntrRead<> and IntrWrite<>.
MEMORY_LOCATIONS = {
    "ArgMem": ARGMEM,
    "InaccessibleMem": INACCESSIBLEMEM,
    "TargetMem0": TARGET_MEM0,
    "TargetMem1": TARGET_MEM1,
}

type Effects = tuple[int, ...]

UNKNOWN: Effects = (MODREF,) * len(LOCATIONS)
NO_EFFECTS: Effects = (NONE,) * len(LOCATIONS)

# Flag properties and the function attributes they become, in the order
# IntrinsicEmitter adds them.
FLAGS = (
    ("IntrNoReturn", "noreturn"),
    ("IntrNoCallback", "nocallback"),
    ("IntrNoSync", "nosync"),
    ("IntrNoFree", "nofree"),
    ("IntrWillReturn", "willreturn"),
    ("IntrCold", "cold"),
    ("IntrNoDuplicate", "noduplicate"),
    ("IntrNoMerge", "nomerge"),
    ("IntrConvergent", "convergent"),
    ("IntrSpeculatable", "speculatable"),
    ("IntrStrictFP", "strictfp"),
    ("IntrNoCreateUndefOrPoison", "nocreateundeforpoison"),
)
FLAG_NAMES = dict(FLAGS)


def _def_name(value: str | dict[str, Any]) -> str:
    """A reference to a record: a plain name, or `{"def": name, ...}`."""
    if isinstance(value, dict):
        name = value["def"]
        assert isinstance(name, str)
        return name
    return value


def _intersect(a: Effects, b: Effects) -> Effects:
    return tuple(x & y for x, y in zip(a, b, strict=True))


def _with_locations(base: int, locations: list[int]) -> Effects:
    effects = [base] * len(LOCATIONS)
    for location in locations:
        effects[location] = MODREF
    return tuple(effects)


def memory_argument(effects: Effects) -> str:
    """`MemoryEffects` as `Attribute::getAsString()` prints them, without
    `memory(` and `)`."""
    parts = []
    other = effects[OTHER]
    if other != NONE or all(access == other for access in effects):
        parts.append(MODREF_NAMES[other])
    targets_same = effects[TARGET_MEM0] == effects[TARGET_MEM1]
    targets_printed = False
    for location, access in enumerate(effects):
        if access == other:
            continue
        if location in (TARGET_MEM0, TARGET_MEM1) and targets_same:
            if not targets_printed:
                parts.append(f"target_mem: {MODREF_NAMES[access]}")
                targets_printed = True
            continue
        parts.append(f"{LOCATIONS[location]}: {MODREF_NAMES[access]}")
    return ", ".join(parts)


def intrinsic_name(record: Record) -> str:
    """The `llvm.` name: LLVMName, or the record name with `int_` and
    underscores replaced, as CodeGenIntrinsic derives it."""
    name = record["LLVMName"]
    if name:
        return name
    return "llvm." + record["!name"].removeprefix("int_").replace("_", ".")


def function_attributes(
    record: Record, records: dict[str, Record], defaults: list[str]
) -> tuple[tuple[str, str | None], ...]:
    """The function attributes `Intrinsic::getAttributes()` gives."""
    effects = UNKNOWN
    flags: set[str] = set()
    throws = False
    side_effects = False
    properties = [_def_name(p) for p in record["IntrProperties"]]
    if not record["DisableDefaultAttributes"]:
        properties += defaults
    for name in properties:
        superclasses = records[name]["!superclasses"]
        if name == "IntrNoMem":
            effects = NO_EFFECTS
        elif name == "IntrReadMem":
            effects = _intersect(effects, (REF,) * len(LOCATIONS))
        elif name == "IntrWriteMem":
            effects = _intersect(effects, (MOD,) * len(LOCATIONS))
        elif name == "IntrArgMemOnly":
            effects = _intersect(effects, _with_locations(NONE, [ARGMEM]))
        elif name == "IntrInaccessibleMemOnly":
            effects = _intersect(effects, _with_locations(NONE, [INACCESSIBLEMEM]))
        elif name == "IntrInaccessibleMemOrArgMemOnly":
            effects = _intersect(
                effects, _with_locations(NONE, [ARGMEM, INACCESSIBLEMEM])
            )
        elif "IntrRead" in superclasses or "IntrWrite" in superclasses:
            locations = [
                MEMORY_LOCATIONS[_def_name(location)]
                for location in records[name]["MemLoc"]
            ]
            base = MOD if "IntrRead" in superclasses else REF
            effects = _intersect(effects, _with_locations(base, locations))
        elif name == "Throws":
            throws = True
        elif name == "IntrHasSideEffects":
            side_effects = True
        elif name == "IntrWillReturn":
            if "IntrNoReturn" not in flags:
                flags.add(name)
        elif name in FLAG_NAMES:
            flags.add(name)
    if effects == NO_EFFECTS and side_effects:
        effects = UNKNOWN
    attributes: list[tuple[str, str | None]] = []
    if not throws:
        attributes.append(("nounwind", None))
    attributes.extend((attribute, None) for flag, attribute in FLAGS if flag in flags)
    if effects != UNKNOWN:
        attributes.append(("memory", memory_argument(effects)))
    return tuple(attributes)


def main() -> None:
    records: dict[str, Record] = json.load(sys.stdin)
    defaults = sorted(
        name
        for name, record in records.items()
        if "IntrinsicProperty" in record["!superclasses"] and record.get("IsDefault")
    )
    sets: dict[tuple[tuple[str, str | None], ...], int] = {}
    intrinsics: dict[str, tuple[bool, int]] = {}
    for record in records.values():
        if "Intrinsic" not in record["!superclasses"]:
            continue
        if record["TargetPrefix"] not in TARGET_PREFIXES:
            continue
        attributes = function_attributes(record, records, defaults)
        index = sets.setdefault(attributes, len(sets))
        overloaded = bool(records[_def_name(record["TypeInfo"])]["isOverloaded"])
        intrinsics[intrinsic_name(record)] = (overloaded, index)
    out = sys.stdout
    out.write(
        "# Generated by x86/llvmtables/make_intrinsic_defs.py from LLVM's\n"
        "# Intrinsics.td; do not edit.\n"
        "from __future__ import annotations\n\n"
        "ATTRIBUTE_SETS: tuple[tuple[tuple[str, str | None], ...], ...] = (\n"
    )
    for attributes in sets:
        out.write(f"    {attributes!r},\n")
    out.write(")\n\nINTRINSICS: dict[str, tuple[bool, int]] = {\n")
    for name in sorted(intrinsics):
        overloaded, index = intrinsics[name]
        out.write(f"    {name!r}: ({overloaded}, {index}),\n")
    out.write("}\n")


if __name__ == "__main__":
    main()
