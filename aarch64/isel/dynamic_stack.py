"""Select dynamic allocations and keep outgoing arguments below the moving SP.

The generic lowering rounds the size to the ABI alignment. Fixed slots
stay relative to FP. Only an individual allocation can require a stronger
alignment, so rounding its address down does not move any fixed slot.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation, Value
from isel import matchers as g
from isel.calling_convention import StackBlock
from isel.dynamic_stack import (
    has_dynamic_stack,
    lower_dynamic_allocas,
    save_stack_around_invokes,
    stack_intrinsic,
)
from isel.generic_ops import AllocaProperties, I_Alloca
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import type_state
from mir.registers import Register
from passes.refusal import RefusedInputError

from ..gen import registers as r
from ..gen.instructions import I_ADDXri, I_ANDXri, I_SUBXri, I_SUBXrs
from ..operands import encode_logical
from ..stack import READ_SP, WRITE_SP
from .context import Context, _inputs, _instruction
from .leaf import call_locations


def argument_bytes(locations: list[Register | StackBlock]) -> int:
    for loc in reversed(locations):
        if isinstance(loc, StackBlock):
            return (loc.offset + loc.size + 15) & -16
    return 0


def _call_bytes(function: MIFunction, call: Operation) -> int:
    return argument_bytes(call_locations(function, call))


def lower_aarch64_allocas(function: MIFunction) -> None:
    """Prepare stack adjustments before legalizing the alloca counts."""
    try:
        if lower_dynamic_allocas(
            function, size_error="unsupported AArch64 alloca size of 2 GiB or more"
        ) or has_dynamic_stack(function):
            save_stack_around_invokes(
                function, partial(_call_bytes, function), explicit_state=True
            )
    except ValueError as exc:
        raise RefusedInputError(f"@{function.name}: {exc}") from exc


def _read(ctx: Context, op: Operation, state: Value) -> tuple[Value, Value]:
    read = new_mi_operation(READ_SP, ctx.block)
    add_mi_operand(read, FixedRegisterOperand(r.R_SP))
    add_mi_operand(read, type_state, state)
    ctx.stack_accesses.setdefault(op, []).append((read, True))
    return read.add_result(RegisterClassResult(r.CLS_GPR64)), read.add_result(
        type_state
    )


def _write(ctx: Context, op: Operation, value: Value, state: Value) -> Value:
    write = new_mi_operation(WRITE_SP, ctx.block)
    _inputs(ctx, write, (value,))
    add_mi_operand(write, type_state, state)
    write.add_result(FixedRegisterResult(r.R_SP))
    ctx.stack_accesses.setdefault(op, []).append((write, False))
    return write.add_result(type_state)


def stack_effect(ctx: Context, op: Operation, state: Value) -> Value:
    if stack_intrinsic(op) == "stackrestore":
        return _write(ctx, op, op.operands[0].value, state)
    value, state = _read(ctx, op, state)
    if op.name is I_Alloca:
        size = op.operands[0].value
        number = g.int_constant(size)
        if number is not None and 0 <= number < 4096:
            value = _instruction(ctx, I_SUBXri, value, imm=number, shift=0)
        else:
            value = _instruction(ctx, I_SUBXrs, value, size, shift=0)
        alignment = op.props(AllocaProperties).align
        if alignment > 16:
            mask = encode_logical((-alignment) & ((1 << 64) - 1), 64)
            assert mask is not None
            value = _instruction(ctx, I_ANDXri, value, imm=mask)
        state = _write(ctx, op, value, state)
        # Even an unordered access via the new pointer must follow the move.
        value, state = _read(ctx, op, state)
    ctx.value_map[op.results[0]] = value
    return state


def adjust_call(
    ctx: Context, op: Operation, state: Value, delta: int
) -> tuple[Value, Value]:
    base, state = _read(ctx, op, state)
    name = I_ADDXri if delta > 0 else I_SUBXri
    size = abs(delta)
    if size >= 4096:
        base = _instruction(ctx, name, base, imm=size >> 12, shift=12)
    if size & 4095:
        base = _instruction(ctx, name, base, imm=size & 4095, shift=0)
    return base, _write(ctx, op, base, state)
