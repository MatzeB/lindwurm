"""Recover whole-word memory idioms after free-width demotion.

These target rules run after the narrowing fixpoint, so their whole-word
forms survive until selection. They do not move memory accesses in state.
"""

from __future__ import annotations

from ir.ir import Operation
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LLVMValueType, MemoryAccessProperties
from isel.generic_rewrite import GenericRewriteContext
from isel.rewrite import RewriteRule
from llvm_ir.types import IntegerType
from mir.mistate import input_state, state_result, type_state


def _widen_masked_rmw(ctx: GenericRewriteContext, store: Operation) -> bool:
    """Restore a masked narrow load to the width its immediate store writes.

    Reading the additional bytes is safe at this state position: the next
    ordered effect writes the same bytes, and the mask discards their bits.
    Only an exact, private value chain and a single load-to-store state edge
    qualify; volatile and atomic accesses retain their original widths.
    """
    access = store.props(MemoryAccessProperties)
    if access.volatile or access.ordering is not None or not ctx.layout.little_endian:
        return False
    value, pointer = g.data_inputs(store)
    wide = g.value_type(value)
    if not isinstance(wide, IntegerType) or wide.bits not in (32, 64):
        return False
    chain: list[Operation] = []
    masked = value
    if g.matches(value, ops.I_ZExt):
        if len(value.uses) != 1:
            return False
        chain.append(g.operation(value))
        masked = g.data_inputs(chain[-1])[0]
    if not g.matches(masked, ops.I_And) or len(masked.uses) != 1:
        return False
    chain.append(g.operation(masked))
    a, b = g.data_inputs(chain[-1])
    if g.int_constant(a) is not None:
        a, b = b, a
    mask = g.int_constant(b)
    if mask is None or mask <= 0:
        return False
    if g.matches(a, ops.I_ZExt) and len(a.uses) == 1:
        chain.append(g.operation(a))
        a = g.data_inputs(chain[-1])[0]
    if not g.matches(a, ops.I_Load) or len(a.uses) != 1:
        return False
    load = g.operation(a)
    narrow = g.value_type(a)
    if (
        not isinstance(narrow, IntegerType)
        or not 0 < narrow.bits < wide.bits
        or mask >= 1 << narrow.bits
        or load.block is not store.block
        or load.props(MemoryAccessProperties).volatile
        or load.props(MemoryAccessProperties).ordering is not None
        or g.data_inputs(load)[0] is not pointer
        or input_state(store) is not state_result(load)
        or len(state_result(load).uses) != 1
    ):
        return False
    widened = Operation(
        ops.I_Load,
        load.block,
        ops.LoadProperties(align=load.props(MemoryAccessProperties).align),
    )
    widened.add_operand(pointer)
    widened.add_operand(input_state(load))
    result = widened.add_result(LLVMValueType(wide))
    state = widened.add_result(type_state)
    load.block.operations.insert(load.block.operations.index(load), widened)
    ctx.made.add(widened)
    replacement = ctx.emit(
        store,
        ops.I_And,
        (result, ctx.constant(store, wide, mask)),
        LLVMValueType(wide),
    )
    store.operands[0].set(replacement)
    replace_uses_with(state_result(load), state)
    for operation in chain:
        invalidate_operation(operation)
    invalidate_operation(load)
    return True


# Target-dependent: x86 can select the recovered whole-word AND as memory RMW.
R_WIDEN_MASKED_RMW = RewriteRule(_widen_masked_rmw, operations=(ops.I_Store,))
