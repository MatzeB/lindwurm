#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
from dataclasses import dataclass
from sys import stderr
from typing import Any, TypeAlias

from x86.registers import init as x86_registers_init

Instance: TypeAlias = dict[str, Any]
RegisterInstance: TypeAlias = Instance


@dataclass(frozen=True, slots=True)
class OutOperand:
    pass


@dataclass(frozen=True, slots=True)
class FixedRegisterOp:
    register: RegisterInstance


def is_a(instance: dict[str, Any], classname: str) -> bool:
    return classname in instance.get("!superclasses", ())


def eval_outs(args: list[Any]) -> list[OutOperand]:
    if len(args) > 0:
        stderr.write("TODO: outs operand list\n")
    return []


def _main() -> None:
    x86_registers_init()

    stderr.write("loading...\n")

    data = json.load(sys.stdin)

    stderr.write("writing...\n")
    out = sys.stdout

    out.write(
        """\
# Warning: Automatically generated file (make_instruction_defs.py)
# flake8: noqa: E501
from __future__ import annotations

from target.instructions import make_instruction_kind
"""
    )

    for name, instance in data.items():
        if not is_a(instance, "X86Inst"):
            continue

        operands = []
        for opdata in instance.get("Defs", ()):
            if opdata["kind"] == "def":
                def_name = opdata["def"]
                def_value = data.get(def_name)
                if def_value is not None and is_a(def_value, "Register"):
                    operand = FixedRegisterOp(register=def_value)
                    operands.append(operand)

        # for opdata in instance.get("OutOperandList", ()):

        asmstring = instance["AsmString"]

        out.write(f'I_{name} = make_instruction_kind("{name}",\n')
        out.write(f'    asmstring="{asmstring}",\n')
        out.write(")\n")


if __name__ == "__main__":
    _main()
