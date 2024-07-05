#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
from dataclasses import dataclass, field
from sys import stderr
from typing import Any, Sequence, TypeAlias, cast

ArgsT: TypeAlias = list[list[dict[str, Any]]]
EvalResult: TypeAlias = tuple[str, ...]
ExpressionT: TypeAlias = dict[str, Any]
Instance: TypeAlias = dict[str, Any]


data: dict[str, Instance] = {}


def eval_add(args: ArgsT) -> EvalResult:
    result: list[str] = []
    for arg in args:
        assert isinstance(arg, list) and len(arg) == 2
        argval = eval_expression(arg[0])
        result.extend(argval)
    return tuple(result)


def eval_and(args: ArgsT) -> EvalResult:
    arg0 = eval_expression(args[0][0])
    arg1 = eval_expression(args[1][0])
    return tuple(set(arg0) & set(arg1))


def eval_sequence(args: ArgsT) -> EvalResult:
    assert len(args) == 3
    pattern = cast(str, args[0][0])
    begin = cast(int, args[1][0])
    end = cast(int, args[2][0])
    result: list[str] = []
    for i in range(begin, end + 1):
        name = pattern.replace("%u", str(i))
        value = eval_def(name)
        result.extend(value)
    return tuple(result)


def eval_sub(args: ArgsT) -> EvalResult:
    arg0 = eval_expression(args[0][0])
    arg1 = eval_expression(args[1][0])
    return tuple(set(arg0) - set(arg1))


cached_results: dict[str, EvalResult] = {}


def eval_def(name: str) -> EvalResult:
    cached_result: EvalResult | None = cached_results.get(name)
    if cached_result is not None:
        return cached_result

    instance = data[name]

    assert isinstance(instance, dict)
    classes = instance.get("!superclasses", ())
    result: EvalResult
    if "Register" in classes:
        result = (f"R_{name}",)
    elif "RegisterClass" in classes:
        result = eval_expression(instance["MemberList"])
    elif "RegisterTuple" in classes:
        stderr.write(f"TODO RegisterTuple {name}")
        result = ()
    else:
        stderr.write(f"Don't know how to evaluate {name}\n")
        result = ()
    cached_results[name] = result
    return result


@dataclass(slots=True)
class RegisterSpec:
    instance: Instance
    name: str
    sub_registers: dict[str, RegisterSpec] = field(default_factory=dict)
    register_unit_mask: int = 0


def eval_expression(expr: ExpressionT) -> EvalResult:
    kind = expr.get("kind")
    if kind == "dag":
        assert isinstance(expr, dict)
        operator = expr.get("operator", {"def": None})["def"]
        args = expr.get("args", ())
        if operator == "add":
            return eval_add(args)
        if operator == "sequence":
            return eval_sequence(args)
        if operator == "sub":
            return eval_sub(args)
        if operator == "and":
            return eval_and(args)
        raise Exception(f"Failed to evaluate: {expr}")
    if kind == "def":
        name = expr["def"]
        return eval_def(name)
    raise Exception(f"Cannot evaluate: {expr}")


def as_str(string: str) -> str:
    # TODO
    return f'"{string}"'


def as_dict(indent: str, d: dict[str, str]) -> str:
    if len(d) == 0:
        return "{}"

    result = []
    if len(d) == 1:
        result.append("{")
        item_begin = ""
        item_sep = ""
        end = "}"
    else:
        result.append("{\n")
        item_begin = f"{indent}    "
        item_sep = ",\n"
        end = f"{indent}}}"

    for key, value in d.items():
        result.append(item_begin)
        result.append(f"{key}: {value}")
        result.append(item_sep)
    result.append(end)
    return "".join(result)


def as_tuple(indent: str, list_: Sequence[str]) -> str:
    if len(list_) == 0:
        return "()"

    result = "(\n"
    for entry in list_:
        result += f"{indent}    {entry},\n"
    result += f"{indent})"
    return result


def _main() -> None:
    global data
    out = sys.stdout
    data = json.load(sys.stdin)

    out.write(
        """\
from __future__ import annotations

from enum import IntEnum

from target.registers import Register, RegisterClass

"""
    )

    registers: dict[str, RegisterSpec] = {}
    regclasses = []
    subregindices = []

    for name, instance in data.items():
        classes = instance.get("!superclasses", ())
        if "Register" in classes:
            register = RegisterSpec(instance, name)
            registers[name] = register
        elif "RegisterClass" in classes:
            regclasses.append((name, instance))
        elif "SubRegIndex" in classes:
            subregindices.append((name, instance))

    for register in registers.values():
        instance = register.instance
        sub_regs = instance["SubRegs"]
        sub_reg_indices = instance["SubRegIndices"]
        for index, subreg in zip(sub_reg_indices, sub_regs):
            index_name = index["def"]
            subreg_name = subreg["def"]
            subreg = registers[subreg_name]
            register.sub_registers[index_name] = subreg

    out.write("# {{{ SubRegister\n")
    out.write("class X86SubReg(IntEnum):\n")
    for subreg_index, (name, _instance) in enumerate(subregindices):
        out.write(f"    {name} = {subreg_index}\n")

    out.write(
        """\
# }}}
#
# {{{ Register
"""
    )

    # Compute register list and units
    register_unit_names: list[str] = []
    sorted_registers: list[RegisterSpec] = []
    added: set[str] = set()
    remaining = True
    while remaining:
        remaining = False
        to_add: list[RegisterSpec] = []
        for name, register in registers.items():
            if name in added:
                continue
            sub_registers = register.sub_registers
            can_add = all(
                sub_register.name in added
                for sub_register in sub_registers.values()
            )
            if not can_add:
                remaining = True
                continue
            to_add.append(register)
        to_add.sort(key=lambda register: register.name)
        # Assign register units
        for register in to_add:
            sub_registers = register.sub_registers
            register_unit_mask = 0
            if (
                len(sub_registers) == 0
                or not register.instance["CoveredBySubRegs"]
            ):
                register_unit_mask |= 1 << len(register_unit_names)
                register_unit_names.append(register.name)
            for sub_register in sub_registers.values():
                register_unit_mask |= sub_register.register_unit_mask
            register.register_unit_mask = register_unit_mask

        sorted_registers.extend(to_add)
        added.update(register.name for register in to_add)

    for register in sorted_registers:
        instance = register.instance
        name = instance["!name"]
        register_unit_mask = register.register_unit_mask
        asmname = instance["AsmName"]
        sub_registers_def: dict[str, str] = {}
        sub_reg_indices = instance["SubRegIndices"]
        assert isinstance(sub_reg_indices, list)
        sub_regs = instance["SubRegs"]
        assert isinstance(sub_regs, list)
        assert len(sub_reg_indices) == len(sub_regs)
        for index_name, subreg in register.sub_registers.items():
            sub_registers_def[f"X86SubReg.{index_name}"] = f"R_{subreg.name}"

        out.write(
            f"""\
R_{name} = Register(
    name={as_str(name)},
    register_unit_mask={register_unit_mask:#x},
    asmname={as_str(asmname)},
    sub_registers={as_dict('    ', sub_registers_def)},
)
"""
        )

    out.write(
        """\
# }}}
#
# {{{ RegisterClass
"""
    )

    for name, instance in regclasses:
        members = eval_def(name)

        register_unit_mask = 0
        for member_name in members:
            assert member_name.startswith("R_")
            member_name = member_name[2:]
            register = registers[member_name]
            register_unit_mask |= register.register_unit_mask

        regtype = instance["RegTypes"][0]["def"]
        size_bits = None
        for typename, type_size in (
            ("f80", 80),
            ("i64", 64),
            ("f64", 64),
            ("i32", 32),
            ("f32", 32),
            ("i16", 16),
            ("f16", 16),
            ("v16i1", 16),
            ("i8", 8),
            ("untyped", 0),
        ):
            if regtype == typename:
                size_bits = type_size
        if size_bits is None:
            stderr.write(f"Unknown size for register class {name}\n")
            size_bits = 0

        out.write(
            f"""\
CLS_{name} = RegisterClass(
    name={as_str(name)},
    register_unit_mask={register_unit_mask:#x},
    size_bits = {size_bits},
    alignment = {instance['Alignment']},
    allocatable = {bool(instance['isAllocatable'])},
    members = {as_tuple('    ', members)},
)
"""
        )

    out.write("# }}}\n")

    register_unit_strings = [as_str(name) for name in register_unit_names]
    out.write(f"REGISTER_UNITS = {as_tuple('  ', register_unit_strings)}\n")


if __name__ == "__main__":
    _main()
