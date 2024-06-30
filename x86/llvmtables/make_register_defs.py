#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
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
        stderr.write(f"Don't know how to evaluate {name}")
        result = ()
    cached_results[name] = result
    return result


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

from target.registers import Register, RegisterClass, SUBREGINDEX_NONE

"""
    )

    registers = []
    regclasses = []
    subregindices = []

    for name, instance in data.items():
        classes = instance.get("!superclasses", ())
        if "Register" in classes:
            registers.append((name, instance))
        elif "RegisterClass" in classes:
            regclasses.append((name, instance))
        elif "SubRegIndex" in classes:
            subregindices.append((name, instance))

    out.write("# {{{ SubRegister\n")
    out.write("assert SUBREGINDEX_NONE == 0\n")
    out.write("class X86SubReg(IntEnum):\n")
    out.write("    none = SUBREGINDEX_NONE\n")
    for subreg_index, (name, _instance) in enumerate(subregindices):
        out.write(f"    {name} = {subreg_index + 1}\n")

    out.write(
        """\
# }}}
#
# {{{ Register
"""
    )

    sorted_regs: list[Instance] = []
    added: set[str] = set()
    remaining = True
    while remaining:
        remaining = False
        to_add: list[Instance] = []
        for name, instance in registers:
            if name in added:
                continue
            can_add = True
            for subreg in instance["SubRegs"]:
                subreg_name = subreg["def"]
                if subreg_name not in added:
                    can_add = False
                    break
            if not can_add:
                remaining = True
                continue
            to_add.append(instance)
        to_add.sort(key=lambda i: i["!name"])
        sorted_regs.extend(to_add)
        added.update(i["!name"] for i in to_add)

    for instance in sorted_regs:
        name = instance["!name"]
        asmname = instance["AsmName"]
        sub_registers: dict[str, str] = {}
        sub_reg_indices = instance["SubRegIndices"]
        assert isinstance(sub_reg_indices, list)
        sub_regs = instance["SubRegs"]
        assert isinstance(sub_regs, list)
        assert len(sub_reg_indices) == len(sub_regs)
        for index, subreg in zip(sub_reg_indices, sub_regs):
            index_name = index["def"]
            subreg_name = subreg["def"]
            sub_registers[f"X86SubReg.{index_name}"] = f"R_{subreg_name}"

        out.write(
            f"""\
R_{name} = Register(
    name={as_str(name)},
    asmname={as_str(asmname)},
    sub_registers={as_dict('    ', sub_registers)},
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
CLS_{name} = RegisterClass({as_str(name)},
    size_bits = {size_bits},
    alignment = {instance['Alignment']},
    allocatable = {bool(instance['isAllocatable'])},
    members = {as_tuple('    ', members)},
)
"""
        )

    out.write("# }}}\n")


if __name__ == "__main__":
    _main()
