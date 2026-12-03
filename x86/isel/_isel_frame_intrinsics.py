"""Select entry stack and return addresses using the x86-64 frame layout."""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.isel import Forward, isel_parent
from mir.mifunction import FRAME_ADDRESS_TAKEN
from mir.mioperation import FixedRegisterResult, new_mi_operation

from .. import isel
from ..gen.instructions import I_MOV64rm, I_MOV64rr
from ..gen.registers import R_RBP
from ..operands import (
    ConstantAddress,
    add_address_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from ..policy import FramePointerKind
from .isel_context import X86ISel


def _read_pointer(
    ctx: X86ISel,
    block: Block,
    state: Value | Forward,
    address: ConstantAddress,
    base: Value | None = None,
) -> tuple[Value, Value]:
    op = I_MOV64rm
    load = new_mi_operation(op, block)
    if isinstance(state, Forward):
        isel._isel_state_op(ctx, load, op.OP_state, state.source_value)
    else:
        add_state_op(load, op.OP_state, state)
    add_address_op(load, op.OP_src, address, base, None, 0)
    return add_state_res(load, op.RES_state), add_reg_res(load, op.RES_dst)


def _frame_pointer(ctx: X86ISel, block: Block) -> Value:
    ctx.function.add_property(FRAME_ADDRESS_TAKEN)
    entry = next(
        saved.entry
        for saved in ctx.callee_saves
        if isinstance(saved.entry.type, FixedRegisterResult)
        and saved.entry.type.register is R_RBP
    )
    return isel._register_move(ctx, block, I_MOV64rr, entry)


def select_intrinsic(
    ctx: X86ISel, call: Operation, name: str
) -> tuple[Value | Forward, Value]:
    block = isel_parent(ctx, call)
    stem = name.removesuffix(".p0")
    arguments = g.call_arguments(call)
    source_state = isel._state_input(ctx, call)
    state = isel._state_ref_value(ctx, source_state)
    if stem in ("llvm.addressofreturnaddress", "llvm.sponentry"):
        if arguments:
            raise ValueError(f"{stem} takes no arguments")
        # Incoming argument offsets are relative to the first stack argument,
        # one word above the hardware return slot.
        slot = isel._incoming_slot(ctx, -8, 8, 8)
        return state, isel._stack_pointer(ctx, slot)

    depth = g.int_constant(arguments[0]) if len(arguments) == 1 else None
    if depth is None or depth < 0:
        raise ValueError(f"{stem} requires a nonnegative constant level")
    if depth and ctx.policy.frame_pointer_attribute is not FramePointerKind.ALL:
        raise ValueError(f'{stem} level {depth} requires "frame-pointer"="all"')

    if stem == "llvm.returnaddress" and depth == 0:
        slot = isel._incoming_slot(ctx, -8, 8, 8)
        return _read_pointer(ctx, block, state, isel._stack_address(slot))

    frame = _frame_pointer(ctx, block)
    for _ in range(depth):
        state, frame = _read_pointer(ctx, block, state, ConstantAddress(0), frame)
    if stem == "llvm.returnaddress":
        return _read_pointer(ctx, block, state, ConstantAddress(8), frame)
    return state, frame


FRAME_INTRINSICS = frozenset(
    (
        "llvm.addressofreturnaddress",
        "llvm.addressofreturnaddress.p0",
        "llvm.frameaddress",
        "llvm.frameaddress.p0",
        "llvm.returnaddress",
        "llvm.returnaddress.p0",
        "llvm.sponentry",
        "llvm.sponentry.p0",
    )
)
