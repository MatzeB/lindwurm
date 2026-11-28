"""Recover whole-word memory idioms after free-width demotion.

These target rules run after the narrowing fixpoint, so their whole-word
forms survive until selection. They do not move memory accesses in state.
"""

from __future__ import annotations

from graph.loops import Loop
from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    LLVMValueType,
    MemoryAccessProperties,
)
from isel.generic_rewrite import GenericRewriteContext
from isel.rewrite import RewriteRule
from isel.rewrite_utils import append_operation, replace_pure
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
    append_operation(load.block, widened)
    replacement = build_value(
        store.block,
        ops.I_And,
        wide,
        (result, build_iconst(function_of(store), wide, mask)),
        BinOpProperties(),
    )
    store.operands[0].set(replacement)
    replace_uses_with(state_result(load), state)
    for operation in chain:
        invalidate_operation(operation)
    invalidate_operation(load)
    return True


# Target-dependent: x86 can select the recovered whole-word AND as memory RMW.
R_WIDEN_MASKED_RMW = RewriteRule(_widen_masked_rmw, operations=(ops.I_Store,))


def _call_free_loop(loop: Loop[Block]) -> bool:
    return all(
        _call_free_loop(member)
        if isinstance(member, Loop)
        else not any(
            operation.name in (ops.I_Call, ops.I_Invoke)
            for operation in member.operations
        )
        for member in loop.members
    )


def _competing_word_mask(source: Value, block: Block) -> bool:
    """A destructive low-word mask competing with the shifted field.

    A plain shift plus free truncation does not justify a BEXTR control
    register. With another word-sized AND, an untied extraction can instead
    avoid preserving the source for two destructive operations. Byte/word
    masks already have untied MOVZX forms and do not provide that saving.
    """
    for use in g.data_uses(source):
        if not isinstance(use, OpOperand):
            continue
        operation = use.owner
        value = source
        if operation.name is ops.I_Trunc:
            value = operation.results[0]
            typ = g.value_type(value)
            readers = g.data_uses(value)
            if (
                not isinstance(typ, IntegerType)
                or typ.bits != 32
                or len(readers) != 1
                or not isinstance(readers[0], OpOperand)
            ):
                continue
            operation = readers[0].owner
        if operation.name is not ops.I_And or operation.block is not block:
            continue
        first, second = g.data_inputs(operation)
        other = second if first is value else first
        mask = g.int_constant(other)
        if mask is not None and 0xFFFF < mask < 0x80000000:
            return True
    return False


def _truncated_field(ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Expose the low dword of a shifted qword to the existing BEXTR selector.

    combine.bitfield.extract: a contiguous field entirely inside W64, with
    its shift used once. BMI legality and fast-BEXTR tuning gate this rule
    at registration, separately. Selection retains its call-free loop cost
    gate so the register control word is hoisted without call preservation.
    """
    block = operation.block
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits != 32:
        return False
    shifted = g.data_inputs(operation)[0]
    wide = g.value_type(shifted)
    if (
        not isinstance(wide, IntegerType)
        or wide.bits != 64
        or not g.matches(shifted, ops.I_LShr, ops.I_AShr)
        or len(g.data_uses(shifted)) != 1
    ):
        return False
    source, amount = g.data_inputs(g.operation(shifted))
    if not _competing_word_mask(source, block):
        return False
    start = g.int_constant(amount)
    if start is None or not 0 < start <= wide.bits - typ.bits:
        return False
    loop = ctx.loops().node2loop.get(block)
    if loop is None or loop.depth == 0:
        return False
    while loop.parent is not None and loop.parent.depth > 0:
        loop = loop.parent
    if not _call_free_loop(loop):
        return False
    mask = build_iconst(function_of(operation), wide, (1 << typ.bits) - 1)
    field = build_value(block, ops.I_And, wide, (shifted, mask), BinOpProperties())
    result = build_value(block, ops.I_Trunc, typ, (field,), CastProperties())
    replace_pure(operation, result)
    return True


R_TRUNCATED_FIELD = RewriteRule(_truncated_field, operations=(ops.I_Trunc,))
