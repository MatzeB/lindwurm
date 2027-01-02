"""Instruction records shared by the target generators.

Read the named DAG operands and constraints without assigning MIR operand
numbers. The target decides which operands become properties, which ties
and early clobbers it can enforce, and how to model implicit registers.
"""

from __future__ import annotations

import re
from typing import Any, Literal

type Instance = dict[str, Any]


def is_a(instance: Instance, classname: str) -> bool:
    return classname in instance.get("!superclasses", ())


def iname(instance: Instance) -> str:
    name = instance["!name"]
    assert isinstance(name, str)
    return name


def operands(
    instance: Instance, kind: Literal["ins", "outs"]
) -> list[tuple[Instance, str | None]]:
    """Keep the operand record, including named parts of nested DAGs."""
    dag = instance["InOperandList" if kind == "ins" else "OutOperandList"]
    assert dag["kind"] == "dag" and dag["operator"]["def"] == kind
    return dag["args"]


def operand_def(arg: Instance) -> str:
    """A reference to an operand, possibly applied to named suboperands."""
    return arg["operator"]["def"] if arg.get("kind") == "dag" else arg["def"]


def implicit_registers(instance: Instance, field: Literal["Uses", "Defs"]) -> list[str]:
    return [arg["def"] for arg in instance.get(field, ())]


def register_class(data: dict[str, Instance], value: Instance) -> Instance:
    """Resolve a RegisterOperand to its class, leaving other records alone."""
    if is_a(value, "RegisterOperand"):
        regclass = value.get("RegClass")
        if isinstance(regclass, dict):
            inner = data.get(regclass.get("def", ""), {})
            if is_a(inner, "RegisterClass"):
                return inner
    return value


SAME_CONSTRAINT = re.compile(
    r"\$(?P<src>[a-zA-Z_][a-zA-Z0-9_]*) = \$(?P<dst>[a-zA-Z_][a-zA-Z0-9_]*)"
)
EARLY_CLOBBER = re.compile(r"@earlyclobber \$(?P<name>[a-zA-Z_][a-zA-Z0-9_]*)")


def constraints(
    instance: Instance,
) -> tuple[dict[str, str], list[str], list[str]]:
    """Ties in both directions, early-clobbered results and refusals."""
    ties: dict[str, str] = {}
    early: list[str] = []
    unsupported: list[str] = []
    text = instance.get("Constraints")
    if text:
        for part in text.split(","):
            constraint = part.strip()
            if not constraint:
                # LLVM writes some with a trailing comma ("$Vt = $dst,").
                continue
            if (m := SAME_CONSTRAINT.fullmatch(constraint)) is not None:
                ties[m["dst"]] = m["src"]
                ties[m["src"]] = m["dst"]
            elif (m := EARLY_CLOBBER.fullmatch(constraint)) is not None:
                early.append(m["name"])
            else:
                unsupported.append(f"unsupported constraint '{constraint}'")
    return ties, early, unsupported
