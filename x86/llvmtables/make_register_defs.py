#!/usr/bin/env python3
from __future__ import annotations

import json
import sys
from sys import stderr
from typing import Any, cast

EvalResult = tuple[str, ...]
ExpressionT = dict[str, Any]
ArgsT = list[list[dict[str, Any]]]


data: dict[str, Any] = {}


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

    value = data[name]

    assert isinstance(value, dict)
    classes = value.get("!superclasses", ())
    result: EvalResult
    if "Register" in classes:
        result = (f"R_{name}",)
    elif "RegisterClass" in classes:
        result = eval_expression(value["MemberList"])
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


def _main() -> None:
    global data
    out = sys.stdout
    data = json.load(sys.stdin)

    out.write(
        """\
from __future__ import annotations

from target.registers import make_register, make_register_class

"""
    )

    registers = []
    regclasses = []

    for name, value in data.items():
        classes = value.get("!superclasses", ())
        if "Register" in classes:
            registers.append((name, value))
        elif "RegisterClass" in classes:
            regclasses.append((name, value))

    for name, _value in registers:
        out.write(f'R_{name} = make_register("{name}")\n')

    out.write("\n")
    for name, value in regclasses:
        members = eval_def(name)

        out.write(f'CLS_{name} = make_register_class("{name}",\n')
        out.write(f"    alignment = {value['Alignment']},\n")
        out.write(f"    allocatable = {bool(value['isAllocatable'])},\n")
        out.write("    members = (\n")
        for reg in members:
            out.write(f"      {reg},\n")
        out.write("    ),\n")
        out.write(")\n")


if __name__ == "__main__":
    _main()
