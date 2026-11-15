"""Integer lanes of a loaded vector, read with scalar loads.

## Interface

`extracted_lane_rule(parallel_loads)` gives the rewrite rule for
`extractelement`: a lane at a constant index of a plain vector load, an
integer or a pointer of 8 to 64 bits, becomes a scalar load of the lane's
bytes where the lane is needed in the load's own block. The scalar load
reads the state the vector load read, so it sees the same bytes whatever
is stored afterwards, and everything that waited for the vector load waits
for it too. The vector load stays for its other readers and goes with the
unread loads once it has none (isel/unread_loads.py).

The rule runs on unscheduled generic MIR before vector legalization, so it
sees the vector types of the input, legal or not.

## Why

An integer lane taken out of a vector register crosses from the vector
registers to the general ones, a `movd` or `pextr` with a latency of about
three cycles, in front of whatever scalar code reads it. The bytes are in
memory, where the vector came from, and a scalar load costs less, starts
without waiting for the vector, and can become the memory operand of its
reader. LLVM does this for a load whose only reader is the extract
(`scalarizeExtractedVectorLoad()`). SLP-vectorized code often reads a pair
of fields both ways: SIBsim4's `link_msps` compares the two fields of a
`<2 x i32>` in rejecting guards on every iteration and subtracts the pair
as a vector on the few that pass.

Lanes needed only in other blocks stay extracts. Code placement sinks an
extract to the block that needs it, where a load stays in its block and
its value would occupy a general register from there on. Floating-point
lanes stay too: they are read in the vector registers they are in.
"""

from __future__ import annotations

from dataclasses import replace
from functools import partial
from math import gcd

from ir.ir import BlockEdgeOperand, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import emit, emit_iconst, function_of, replace_pure
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.mioperation import add_mi_operand
from mir.mistate import (
    STATE_JOIN,
    join_states,
    optional_input_state,
    state_result,
    type_state,
)


def _needed_in_block(value: Value, operation: Operation) -> bool:
    """Whether `value` of `operation` is read in the operation's block: by
    an operation there or on an edge that leaves it."""
    block = operation.block
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            if use.owner.source is block:
                return True
        else:
            assert isinstance(use, OpOperand)
            if use.owner.block is block:
                return True
    return False


def _load_lane(parallel_loads: bool, _ctx: RewriteContext, extract: Operation) -> bool:
    vector, index_value = g.data_inputs(extract)[:2]
    load = vector.owner
    if not isinstance(load, Operation) or load.name is not ops.I_Load:
        return False
    properties = load.props(ops.LoadProperties)
    typ = g.value_type(vector)
    index = g.int_constant(index_value)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or index is None
        or not 0 <= index < typ.num_elements
        or properties.volatile
        or properties.ordering is not None
        or properties.memory_bits is not None
        or properties.elementwise
        or load.block is not extract.block
        or not _needed_in_block(extract.results[0], extract)
    ):
        return False
    element = typ.element_type
    layout = function_of(load).data_layout
    if isinstance(element, IntegerType):
        if element.bits not in (8, 16, 32, 64):
            return False
    elif not isinstance(element, PointerType):
        return False
    block = load.block
    size = layout.store_size(element)
    offset = index * size
    address = g.data_inputs(load)[0]
    if offset:
        pointer = g.value_type(address)
        assert isinstance(pointer, PointerType)
        bits = layout.index_size_bits(pointer.address_space_id)
        step = emit_iconst(function_of(load), IntegerType(bits), offset)
        address = emit(block, I_PtrAdd, pointer, [address, step]).results[0]
    align = properties.align or layout.abi_alignment(typ)
    after = state_result(load)
    waiting = list(after.uses)
    # The bytes the vector load read: beside it on parallel state, else
    # right behind it.
    before = optional_input_state(load) if parallel_loads else after
    assert before is not None
    lane = emit(
        block,
        ops.I_Load,
        element,
        [address],
        state=before,
        properties=replace(properties, align=gcd(align, offset) if offset else align),
    )
    # What waited for the vector load waits for the lane's load as well:
    # behind it, or through a join of the two, which the loads of further
    # lanes join in turn.
    lane_state = state_result(lane)
    only = waiting[0] if len(waiting) == 1 else None
    join = only.owner if isinstance(only, OpOperand) else None
    if not parallel_loads:
        for use in waiting:
            use.set(lane_state)
    elif (
        isinstance(join, Operation) and join.name is STATE_JOIN and join.block is block
    ):
        add_mi_operand(join, type_state, lane_state)
    else:
        following = join_states(block, [after, lane_state])
        for use in waiting:
            use.set(following)
    replace_pure(extract, lane)
    return True


def extracted_lane_rule(parallel_loads: bool) -> RewriteRule[RewriteContext]:
    """The rule of this module (see its documentation), for loads on
    parallel or on serial state."""
    return RewriteRule(
        partial(_load_lane, parallel_loads),
        operations=(ops.I_ExtractElement,),
        name="load extracted lanes",
    )
