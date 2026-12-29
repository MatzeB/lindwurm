"""Read the memory and side-effect flags LLVM infers for each instruction
from TableGen's `-gen-instr-info` output, and write
them as JSON: `{"MOV32rm": ["MayLoad"], ...}`, every instruction listed.

The JSON dump (`--dump-json`) leaves `mayLoad`, `mayStore` and
`hasSideEffects` unset (`?`) where LLVM infers them from an instruction's
selection patterns, or guesses all three for one without patterns; only
the instruction descriptions written by `-gen-instr-info` hold the result.
The target generator checks its own decisions against them.

    python -m llvmtables.instruction_flags < X86GenInstrInfo.inc
"""

from __future__ import annotations

import json
import re
import sys
from collections.abc import Iterable
from typing import Any

# The flags kept: what decides whether an instruction takes and makes state.
FLAGS = ("MayLoad", "MayStore", "UnmodeledSideEffects")

# `{ 2587, 6, 1, ..., 0|(1ULL<<MCID::MayLoad)|..., 0x...ULL },  // MOV32rm`
_DESCRIPTION = re.compile(r"^\s*\{\s*\d+,.*\},\s*// (?P<name>\w+)\s*$")
_FLAG = re.compile(r"MCID::(\w+)")


def parse(lines: Iterable[str]) -> dict[str, list[str]]:
    flags: dict[str, list[str]] = {}
    for line in lines:
        match = _DESCRIPTION.match(line)
        if match is None:
            continue
        found = set(_FLAG.findall(line))
        flags[match.group("name")] = [flag for flag in FLAGS if flag in found]
    return flags


# LLVM's names of the flags and the fields they set.
_EFFECT_FIELDS = {
    "MayLoad": "mayLoad",
    "MayStore": "mayStore",
    "UnmodeledSideEffects": "hasSideEffects",
}


def apply_effects(
    name: str, instance: dict[str, Any], flags: dict[str, list[str]]
) -> None:
    """Add inferred effects to the explicit effects in one selected record."""
    effects = flags.get(name)
    if effects is None:
        raise ValueError(f"No LLVM instruction description of {name}")
    for effect in effects:
        instance[_EFFECT_FIELDS[effect]] = 1


def main() -> None:
    flags = parse(sys.stdin.readlines())
    if len(flags) < 1000:
        raise SystemExit(f"Found only {len(flags)} instruction descriptions")
    json.dump(flags, sys.stdout, indent=0, sort_keys=True)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
