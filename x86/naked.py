"""Validate and emit naked bodies without ABI setup or register allocation."""

from __future__ import annotations

from collections.abc import Iterator
from functools import partial

from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.constants import ConstantPointerNull
from llvm_ir.function import Argument, Function
from llvm_ir.instructions import Call, InlineAsm, Return, Unreachable
from llvm_ir.types import IntegerType
from mir.arbitrary import is_arbitrary
from mir.definition_order import definition_order
from mir.mifunction import MIFunction

from .inline_asm import (
    InlineAsmError,
    allows_immediate,
    format_immediate,
    format_inline_asm,
    parse_constraints,
)


def check_naked_body(function: Function) -> None:
    """Check the input before any LLVM operation can be simplified away."""
    if len(function.basic_blocks) != 1:
        raise InlineAsmError(f"@{function.name}: naked function requires one block")
    if any(
        value is not None
        for value in (
            function.personality,
            function.prefix_data,
            function.prologue_data,
        )
    ):
        raise InlineAsmError(
            f"@{function.name}: naked function has a personality, prefix, or prologue"
        )
    for instruction in function.basic_blocks[0]:
        if any(isinstance(value, Argument) for value in instruction.operands):
            raise InlineAsmError(
                f"@{function.name}: cannot use an argument of a naked function"
            )
        if isinstance(instruction, (Return, Unreachable)):
            continue
        if isinstance(instruction, Call) and isinstance(
            instruction.operands[0], InlineAsm
        ):
            continue
        raise InlineAsmError(
            f"@{function.name}: naked body requires inline asm, ret, or unreachable"
        )


def _immediate(
    values: list[int], number: int, modifier: str | None, *, intel: bool
) -> str:
    if number >= len(values):
        raise InlineAsmError(f"inline asm template refers to operand {number}")
    return format_immediate(values[number], modifier, intel=intel)


def _return_constant(function: MIFunction) -> str | None:
    entry = function.entry()
    if len(entry.outs[0].operands) == 1:
        return None
    value = entry.outs[0].operands[1].value
    if is_arbitrary(value) or value.owner.name in (ops.I_UndefValue, ops.I_PoisonValue):
        return None
    declaration = function.declaration
    assert declaration is not None
    if declaration.calling_convention != 0 or len(entry.outs[0].operands) != 2:
        raise InlineAsmError("naked function return requires an ABI register transfer")
    number = g.int_constant(value)
    typ = g.value_type(value)
    if isinstance(g.payload(value), ConstantPointerNull):
        return "xorl\t%eax, %eax"
    if number is None or not isinstance(typ, IntegerType) or typ.bits > 64:
        raise InlineAsmError("naked function return requires an ABI register transfer")
    bits = typ.bits
    # LLVM emits a narrow move in a naked return. A true i1 occupies
    # either bit zero or the sign-extended byte, depending on the ABI.
    if bits == 1 and number:
        signed = any(attr.name == "signext" for attr in declaration.return_attributes)
        number = -1 if signed else 1
    if number == 0:
        return "xorl\t%eax, %eax"
    if bits <= 8:
        return f"movb\t${number}, %al"
    if bits <= 16:
        return f"movw\t${number}, %ax"
    if bits <= 32 or 0 <= number < 1 << 32:
        return f"movl\t${number}, %eax"
    mnemonic = "movq" if -(1 << 31) <= number < 1 << 31 else "movabsq"
    return f"{mnemonic}\t${number}, %rax"


def naked_body(function: MIFunction, function_number: int) -> Iterator[str]:
    """Render the state-ordered asm templates and the optional bare return."""
    if len(function.blocks) != 2:
        raise InlineAsmError(f"@{function.name}: naked function requires one block")
    entry = function.entry()
    asm_number = 0
    for operation in definition_order(function.blocks)[entry]:
        name = operation.name
        if name is ops.I_InlineAsmCall:
            asm = operation.props(ops.InlineAsmCallProperties)
            if asm.can_unwind or asm.align_stack or asm.bundles:
                raise InlineAsmError("unsupported inline asm options in naked function")
            constraints = parse_constraints(asm.constraints)
            arguments = g.call_arguments(operation)
            if len(constraints.operands) != len(arguments):
                raise InlineAsmError(
                    "naked inline asm requires literal or immediate operands"
                )
            values = []
            for argument, constraint in zip(
                arguments, constraints.operands, strict=True
            ):
                value = g.int_constant(argument)
                if (
                    value is None
                    or constraint.output
                    or constraint.indirect
                    or not allows_immediate(constraint)
                ):
                    raise InlineAsmError(
                        "naked inline asm requires literal or immediate operands"
                    )
                values.append(value)
            asm_number += 1
            yield "#APP"
            yield from format_inline_asm(
                asm.asm_string.decode(errors="surrogateescape"),
                partial(_immediate, values, intel=asm.intel_dialect),
                function_number * 1000 + asm_number,
                intel=asm.intel_dialect,
            )
            yield "#NO_APP"
        elif name is ops.I_Return:
            move = _return_constant(function)
            if move is not None:
                yield move
            yield "retq"
        elif name not in (
            ops.I_Unreachable,
            ops.I_IConst,
            ops.I_Constant,
            ops.I_UndefValue,
            ops.I_PoisonValue,
        ):
            raise InlineAsmError(
                f"@{function.name}: naked function cannot emit {name.name}"
            )
