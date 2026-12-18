#!/usr/bin/env python3
"""Generate x86/gen/features.py from the SubtargetFeature and Processor records
of LLVM's X86.td (a `llvm-tblgen --dump-json` dump, filtered).

The generated module has

- `X86Feature`, an IntFlag with one member per SubtargetFeature, named like
  its TableGen record: ISA features (`FeatureAVX2`), tuning flags
  (`TuningMacroFusion`) and the few others (`Is64Bit`, `ProcIntelAtom`);
- `FEATURE_NAMES`, from LLVM's feature strings as `"target-features"`
  spells them (`"avx2"`, `"macrofusion"`) to members;
- `IMPLIES`, each member to everything it implies, transitively;
- `CPUS`, each processor name (`"raptorlake"`, `"x86-64-v3"`) to its ISA
  features, closed under implication, and its tuning flags;
- `FLOAT_LATENCIES`, each processor name whose scheduling model has them to
  the cycles of a floating-point addition, multiplication and fused
  multiply-add;
- `FLOAT_PORTS`, each such processor name to the pipes that the three use:
  per operation, each resource it holds as a mask of pipes and the cycles it
  holds it. A resource of several units, or a group of resources, has one
  bit per unit, numbered per scheduling model.
"""

from __future__ import annotations

import json
import sys
from typing import Any

type Record = dict[str, Any]


def _def_name(value: str | dict[str, Any]) -> str:
    """A reference to a record: a plain name, or `{"def": name, ...}`."""
    if isinstance(value, dict):
        name = value["def"]
        assert isinstance(name, str)
        return name
    return value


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


def _union(names: list[str], indent: str) -> str:
    if not names:
        return "X86Feature(0)"
    joined = f"\n{indent}| ".join(f"X86Feature.{name}" for name in names)
    return f"(\n{indent}{joined}\n{indent[:-4]})"


def _float_latencies(data: dict[str, Record], processors: list[Record]) -> list[str]:
    """`FLOAT_LATENCIES`, from the `WriteRes` of each scheduling model."""
    writes = ("WriteFAdd", "WriteFMul", "WriteFMA")
    cycles: dict[tuple[str, str], int] = {}
    for record in data.values():
        if "WriteRes" in record["!superclasses"]:
            write = _def_name(record["WriteType"])
            if write in writes:
                cycles[_def_name(record["SchedModel"]), write] = record["Latency"]
    out = [
        "",
        "# Processor name to the cycles of a scalar floating-point addition,",
        "# multiplication and fused multiply-add in its scheduling model.",
        "FLOAT_LATENCIES: frozendict[str, tuple[int, int, int]] = frozendict({",
    ]
    seen: set[str] = set()
    for record in processors:
        cpu, model = record["Name"], _def_name(record["SchedModel"])
        if cpu in seen or any((model, write) not in cycles for write in writes):
            continue
        seen.add(cpu)
        add, multiply, fused = (cycles[model, write] for write in writes)
        out.append(f'    "{cpu}": ({add}, {multiply}, {fused}),')
    out.append("})")
    return out


def _units(name: str, data: dict[str, Record]) -> list[str]:
    """The units of a resource or a group of resources, one entry each."""
    record = data[name]
    if "ProcResGroup" in record["!superclasses"]:
        return [
            unit
            for member in record["Resources"]
            for unit in _units(_def_name(member), data)
        ]
    return [f"{name}.{n}" for n in range(record["NumUnits"])]


def _float_ports(data: dict[str, Record], processors: list[Record]) -> list[str]:
    """`FLOAT_PORTS`, from the resources of the same `WriteRes` records."""
    writes = ("WriteFAdd", "WriteFMul", "WriteFMA")
    uses: dict[tuple[str, str], list[tuple[list[str], int]]] = {}
    for record in data.values():
        if "WriteRes" not in record["!superclasses"]:
            continue
        write = _def_name(record["WriteType"])
        if write not in writes:
            continue
        resources = [_def_name(resource) for resource in record["ProcResources"]]
        cycles = record["ReleaseAtCycles"] or [1] * len(resources)
        uses[_def_name(record["SchedModel"]), write] = [
            (_units(resource, data), held)
            for resource, held in zip(resources, cycles, strict=True)
        ]
    out = [
        "",
        "# Processor name to the pipes of a scalar floating-point addition,",
        "# multiplication and fused multiply-add: for each, the resources it",
        "# holds as (mask of pipes, cycles).",
        "FLOAT_PORTS: frozendict[",
        "    str, tuple[tuple[tuple[int, int], ...], ...]",
        "] = frozendict({",
    ]
    seen: set[str] = set()
    for record in processors:
        cpu, model = record["Name"], _def_name(record["SchedModel"])
        if cpu in seen or any((model, write) not in uses for write in writes):
            continue
        seen.add(cpu)
        names = sorted(
            {
                unit
                for write in writes
                for units, _ in uses[model, write]
                for unit in units
            }
        )
        bit = {name: 1 << n for n, name in enumerate(names)}
        per_write = [
            tuple(
                (sum(bit[unit] for unit in units), held)
                for units, held in uses[model, write]
                if units
            )
            for write in writes
        ]
        out.append(f'    "{cpu}": {tuple(per_write)!r},')
    out.append("})")
    return out


def generate(data: dict[str, Record]) -> str:
    features = sorted(
        name
        for name, record in data.items()
        if "SubtargetFeature" in record["!superclasses"]
    )
    implies = {
        name: sorted(_def_name(value) for value in data[name]["Implies"])
        for name in features
    }
    cache: dict[str, set[str]] = {}
    processors = sorted(
        (record for record in data.values() if "Processor" in record["!superclasses"]),
        key=lambda record: record["Name"],
    )

    out: list[str] = [
        "# Generated by x86.llvmtables.make_feature_defs.",
        "from __future__ import annotations",
        "",
        "from enum import IntFlag, auto",
        "from x86.frozendict_compat import frozendict",
        "",
        "",
        "class X86Feature(IntFlag):",
        '    """The SubtargetFeatures of LLVM\'s X86.td, named like their records.',
        "",
        "    The bits carry no meaning: X86.td does not number features, and",
        '    nothing outside this process sees the values."""',
        "",
    ]
    for name in features:
        out.append(f"    {name} = auto()")
    out += ["", "", '# LLVM\'s feature strings, as `"target-features"` spells them.']
    out.append("FEATURE_NAMES: frozendict[str, X86Feature] = frozendict({")
    for name in sorted(features, key=lambda name: data[name]["Name"]):
        out.append(f'    "{data[name]["Name"]}": X86Feature.{name},')
    out += ["})", "", "# What each feature implies, transitively, without itself."]
    out.append("IMPLIES: frozendict[X86Feature, X86Feature] = frozendict({")
    for name in features:
        implied = sorted(_closure(name, implies, cache))
        if implied:
            out.append(f"    X86Feature.{name}: {_union(implied, ' ' * 8)},")
    out += [
        "})",
        "",
        "# Processor name to (ISA features, closed under IMPLIES; tuning flags).",
        "CPUS: frozendict[str, tuple[X86Feature, X86Feature]] = frozendict({",
    ]
    seen: set[str] = set()
    for record in processors:
        cpu = record["Name"]
        if cpu in seen:
            continue
        seen.add(cpu)
        own = [_def_name(value) for value in record["Features"]]
        closed = set(own)
        for name in own:
            closed |= _closure(name, implies, cache)
        tuning = sorted({_def_name(value) for value in record["TuneFeatures"]})
        out.append(f'    "{cpu}": (')
        out.append(f"        {_union(sorted(closed), ' ' * 12)},")
        out.append(f"        {_union(tuning, ' ' * 12)},")
        out.append("    ),")
    out.append("})")
    out += _float_latencies(data, processors)
    out += _float_ports(data, processors)
    return "\n".join(out) + "\n"


def main() -> None:
    data = json.load(sys.stdin)
    sys.stdout.write(generate(data))


if __name__ == "__main__":
    main()
