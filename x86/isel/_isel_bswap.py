"""Select generic byte swaps, folding memory operands when MOVBE is available."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.isel import isel_map_state, isel_parent
from mir.mioperation import new_mi_operation

from .. import isel
from ..gen import instructions as insn
from ..gen.features import X86Feature
from ..operands import add_reg_res, add_state_res
from .isel_context import X86ISel

_LOADS = {16: insn.I_MOVBE16rm, 32: insn.I_MOVBE32rm, 64: insn.I_MOVBE64rm}
_STORES = {16: insn.I_MOVBE16mr, 32: insn.I_MOVBE32mr, 64: insn.I_MOVBE64mr}


def select_bswap(ctx: X86ISel, operation: Operation) -> Value:
    assert len(operation.operands) == len(operation.results) == 1
    return byte_swap(
        ctx,
        operation,
        operation.operands[0].value,
        isel._gpr_bits(operation.results[0]),
    )


def byte_swap(ctx: X86ISel, anchor: Operation, source: Value, bits: int) -> Value:
    """Swap the logical width; high bits of a narrow carrier remain unspecified."""
    assert bits in (16, 32, 64)
    block = isel_parent(ctx, anchor)
    if X86Feature.FeatureMOVBE in ctx.policy.features:
        match = isel._match_load_address_operand(ctx, source)
        if match is not None:
            load, address = match
            if isel._gpr_bits(source) == bits:
                op = _LOADS[bits]
                mi = new_mi_operation(op, block)
                isel._isel_state_op(ctx, mi, op.OP_state, isel._state_input(ctx, load))
                isel._isel_address_op(ctx, mi, op.OP_src1, address)
                isel_map_state(ctx, load, add_state_res(mi, op.RES_state))
                return add_reg_res(mi, op.RES_dst)
    if bits == 16:
        op = insn.I_ROL16ri
        mi = new_mi_operation(op, block, op.properties_type(src2=8))
        isel._isel_reg_op(ctx, mi, op.OP_src1, source)
        result = add_reg_res(mi, op.RES_dst)
        add_reg_res(mi, op.RES_EFLAGS)
        return result
    op = insn.I_BSWAP64r if bits == 64 else insn.I_BSWAP32r
    mi = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, mi, op.OP_src, source)
    return add_reg_res(mi, op.RES_dst)


def select_store(ctx: X86ISel, store: Operation) -> Value | None:
    if (
        X86Feature.FeatureMOVBE not in ctx.policy.features
        or store.props(MemoryAccessProperties).volatile
        or store.props(MemoryAccessProperties).ordering is not None
    ):
        return None
    value, pointer = g.data_inputs(store)
    if not g.matches(value, ops.I_BSwap) or len(value.uses) != 1:
        return None
    bits = isel._gpr_bits(value)
    if (
        bits not in _STORES
        or (store.props(MemoryAccessProperties).memory_bits or bits) != bits
    ):
        return None
    op = _STORES[bits]
    mi = new_mi_operation(op, isel_parent(ctx, store))
    isel._isel_state_op(ctx, mi, op.OP_state, isel._state_input(ctx, store))
    isel._isel_reg_op(ctx, mi, op.OP_src1, g.input_value(value, 0))
    isel._isel_address_op(
        ctx,
        mi,
        op.OP_dst,
        isel.match_address(pointer, ctx.data_layout, protected=ctx.protected_addresses),
    )
    return add_state_res(mi, op.RES_state)
