#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
from dataclasses import dataclass
from sys import stderr
from typing import Any, Iterable, TypeAlias

from x86.encoding import ADDRESS_MODES, BRANCH_TARGET_IMMEDIATES, IMMEDIATES

Instance: TypeAlias = dict[str, Any]
RegisterInstance: TypeAlias = Instance


def is_a(instance: dict[str, Any], classname: str) -> bool:
    return classname in instance.get("!superclasses", ())


@dataclass(frozen=True, slots=True)
class DataEntry:
    name: str
    python_type: str


UNKNOWN_OPS: set[str] = set()


def adjust(data: dict[str, Instance]) -> None:
    # We don't attach function return registers to return instructions
    # (but use block-outs instead)
    for i in "RET64", "RET32", "RET16":
        instance = data[i]
        instance["InOperandList"]["args"] = ()


@dataclass(frozen=True, slots=True)
class OperandInfo:
    data_entries: list[DataEntry]
    in_constraints: list[str]
    out_constraints: list[str]
    unsupported: list[str]


def process_operands(
    data: dict[str, Instance], instance: Instance
) -> OperandInfo:
    data_entries: list[DataEntry] = []
    in_constraints: list[str] = []
    out_constraints: list[str] = []
    unsupported: list[str] = []
    had_jump_targets = -1

    uses = instance.get("Uses", ())
    for use in uses:
        use_def = use["def"]
        use_value = data.get(use_def, {})
        if is_a(use_value, "Register"):
            in_constraints.append(f"registers.R_{use_value['!name']}")
        else:
            UNKNOWN_OPS.add(use_def)
            unsupported.append(f"unknown operand for def '{use_def}'")

    in_ops = instance["InOperandList"]
    assert isinstance(in_ops, dict)
    assert in_ops["kind"] == "dag"
    assert in_ops["operator"]["def"] == "ins"
    for arg, name in in_ops["args"]:
        if name is None:
            unsupported.append(f"arg without name ({arg})")
            continue
        assert isinstance(name, str)
        assert isinstance(arg, dict)
        arg_def = arg["def"]
        arg_value = data.get(arg_def, {})
        if is_a(arg_value, "RegisterClass"):
            in_constraints.append(f"registers.CLS_{arg_value['!name']}")
        elif is_a(arg_value, "Register"):
            in_constraints.append(f"registers.R_{arg_value['!name']}")
        elif (immediate := IMMEDIATES.get(arg_def)) is not None:
            data_entries.append(
                DataEntry(
                    name=name, python_type=f"encoding.{immediate.__name__}"
                )
            )
        elif (am := ADDRESS_MODES.get(arg_def)) is not None:
            data_entries.append(
                DataEntry(name=name, python_type=f"encoding.{am.__name__}")
            )
        elif arg_def in BRANCH_TARGET_IMMEDIATES:
            # only support 1 branch target immediate right now...
            if had_jump_targets != -1:
                unsupported.append("no support for multiple branch targets")
            had_jump_targets = len(in_constraints)
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"Unknown operand kind '{arg_def}'")
            break

    # should be last arg and 1 more name for it
    if had_jump_targets >= 0 and (had_jump_targets != len(in_constraints)):
        unsupported.append("unsupported jump target position")

    out_ops = instance["OutOperandList"]
    assert isinstance(out_ops, dict)
    assert out_ops["kind"] == "dag"
    assert out_ops["operator"]["def"] == "outs"
    for arg, _name in out_ops["args"]:
        arg_def = arg["def"]
        arg_value = data.get(arg_def, {})
        if is_a(arg_value, "RegisterClass"):
            out_constraints.append(f"registers.CLS_{arg_value['!name']}")
        elif is_a(arg_value, "Register"):
            out_constraints.append(f"registers.R_{arg_value['!name']}")
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"unknown operand kind '{arg_def}'")

    defs = instance.get("Defs", ())
    for arg in defs:
        arg_def = arg["def"]
        arg_value = data.get(arg_def, {})
        if is_a(arg_value, "Register"):
            out_constraints.append(f"registers.R_{arg_value['!name']}")
        else:
            UNKNOWN_OPS.add(arg_def)
            unsupported.append(f"unknown operand for def '{arg_def}'")

    return OperandInfo(
        data_entries=data_entries,
        in_constraints=in_constraints,
        out_constraints=out_constraints,
        unsupported=unsupported,
    )


def as_tuple(strings: Iterable[str]) -> str:
    result = "("
    first = True
    for s in strings:
        if first:
            first = False
        else:
            result += " "
        result += f"{s},"
    result += ")"
    return result


def as_str(string: str) -> str:
    # TODO
    return f'"{string}"'


TRAITMAP: list[tuple[str, str]] = [
    ("hasSideEffects", "HAS_SIDEEFFECTS"),
    ("mayLoad", "MAY_LOAD"),
    ("mayStore", "MAY_STORE"),
]


def _main() -> None:
    out = sys.stdout

    stderr.write("loading...\n")
    data = json.load(sys.stdin)

    stderr.write("writing...\n")
    adjust(data)

    out.write(
        """\
# Warning: Automatically generated file (make_instruction_defs.py)
# flake8: noqa: E501
from __future__ import annotations

from dataclasses import dataclass

from isel.mioperation import MIOperationProperties, MIOperationName
from isel.mlir import TERMINATOR
from .traits import MAY_LOAD, MAY_STORE, HAS_SIDEEFFECTS
from . import registers
from . import encoding
"""
    )

    for name, instance in data.items():
        if not is_a(instance, "X86Inst"):
            continue

        opinfo = process_operands(data, instance)

        unsupported = opinfo.unsupported
        if unsupported:
            out.write(
                f"I_{name} = None   # unsupported: {'; '.join(unsupported)}\n"
            )
            continue

        data_entries = opinfo.data_entries
        if data_entries:
            data_type = f"{name}Properties"
            out.write(
                f"""\
@dataclass(slots=True)
class {data_type}(MIOperationProperties):
"""
            )
            for entry in data_entries:
                out.write(f"    {entry.name}: {entry.python_type}\n")
            out.write("\n")
        else:
            data_type = "None"

        asmstring = instance["AsmString"]

        traits = []
        for instance_trait, mi_trait in TRAITMAP:
            if instance.get(instance_trait, False):
                traits.append(mi_trait)

        out.write(f"I_{name} = MIOperationName(\n")
        out.write(f"    name={as_str(name)},\n")
        out.write(f"    asmstring={as_str(asmstring)},\n")
        out.write(f"    in_constraints={as_tuple(opinfo.in_constraints)},\n")
        out.write(f"    out_constraints={as_tuple(opinfo.out_constraints)},\n")
        out.write(f"    properties_type={data_type},\n")
        out.write(f"    traits={as_tuple(traits)},\n")
        out.write(")\n")
        out.write("\n")


if __name__ == "__main__":
    _main()
