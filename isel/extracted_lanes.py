"""Integer lanes of a small loaded vector, read through one integer word.

## Interface

`R_LOAD_WORD_FOR_LANES` rewrites the readers of a plain load of an integer
vector of 16, 32 or 64 bits in all, `<2 x i32>` say, where scalar code in
the load's block reads its lanes and no vector reader stands there: the
loaded vector is frozen and cast to the integer of its size, each
`extractelement` at a constant index becomes a shift and a truncation of
that word, and the other readers take the word cast back to the vector.
The load stays the one access of its bytes; x86 selects it as a load into
a general register, the lanes as a copy and a shift, and the vector as a
move from that register, which code placement sinks to the block that
needs it.

The rule runs on unscheduled generic MIR before vector legalization, on a
little-endian target, and keeps the load, its state and its attributes as
they are.

## Example

A pair of fields that guards read as scalars and the accepted path
subtracts as a vector, in LLVM's notation:

    entry:
      %pair = load <2 x i32>, ptr %p
      %a = extractelement <2 x i32> %pair, i64 0
      %b = extractelement <2 x i32> %pair, i64 1
      %c0 = icmp ugt i32 %a, %low
      %c1 = icmp ugt i32 %b, %high
      ...
    accept:
      %d = sub <2 x i32> %pair, %other

becomes

    entry:
      %pair = load <2 x i32>, ptr %p
      %frozen = freeze <2 x i32> %pair
      %word = bitcast <2 x i32> %frozen to i64
      %a = trunc i64 %word to i32
      %shifted = lshr i64 %word, 32
      %b = trunc i64 %shifted to i32
      %c0 = icmp ugt i32 %a, %low
      %c1 = icmp ugt i32 %b, %high
      ...
    accept:
      %vector = bitcast i64 %word to <2 x i32>
      %d = sub <2 x i32> %vector, %other

for which x86 emits one load and no move out of a vector register:

    movq    (%rdi), %rax          # the pair
    movq    %rax, %r8
    shrq    $32, %r8              # %b
    cmpl    %edx, %eax            # %a against %low
    ...
  accept:
    vmovq   %rax, %xmm0           # the pair as a vector, only here
    vpsubd  %xmm1, %xmm0, %xmm0

Without the rule the entry block has `vmovsd (%rdi), %xmm0`, `vmovd %xmm0,
%eax` and `vpextrd $1, %xmm0, %r8d`.

## Why

An integer lane taken out of a vector register crosses to the general
registers, a `movd` or `pextr` with about three cycles of latency, in
front of whatever scalar code reads it. SLP-vectorized code often reads a
pair of fields both ways: SIBsim4's `link_msps` compares the two fields of
a `<2 x i32>` in rejecting guards on every iteration and subtracts the pair
as a vector on the few that pass. LLVM loads such a pair into a general
register, shifts a copy for the second field, and moves it to a vector
register on the path that computes with it.

Loading the lanes on their own instead, beside the vector load, is worse
than what it replaces: where the bytes miss the first-level cache, every
further load of the line waits for the same fill, and that cost more than
the two moves between register files it saved (doc/benchmark_log.md,
2026-11-15). One load is the point, so the rewrite never adds one.

The freeze keeps the cast sound: a lane that is poison would make the
whole word poison, and the other lane with it. Frozen first, each lane of
the word is the lane the vector had, or some fixed value where that was
poison, which refines what the readers saw.

A vector with a vector reader in the load's block stays as it is: that
reader would wait for the move from the general register. So does one
whose lanes are read only in other blocks, where placement puts each
extract next to its reader.
"""

from __future__ import annotations

from ir.ir import BlockEdgeOperand, Operand, Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    I_BitCast,
    I_ExtractElement,
    I_Freeze,
    I_Load,
    I_LShr,
    I_Trunc,
    LoadProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationProperties


def _in_block(use: Operand, load: Operation) -> bool:
    """Whether `use` reads in the block of `load`: an operation there or an
    edge that leaves it."""
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source is load.block
    assert isinstance(use, OpOperand)
    return use.owner.block is load.block


def _lane(use: Operand, typ: VectorType) -> int | None:
    """The lane that `use` of a vector of `typ` extracts at a constant
    index, or None for any other reader."""
    if (
        not isinstance(use, OpOperand)
        or use.number != 0
        or use.owner.name is not I_ExtractElement
    ):
        return None
    index = g.int_constant(g.data_inputs(use.owner)[1])
    if index is None or not 0 <= index < typ.num_elements:
        return None
    return index


def _read_in_block(use: Operand, load: Operation) -> bool:
    """Whether the lane that the extract of `use` takes is read in the
    block of `load`."""
    assert isinstance(use, OpOperand)
    return any(_in_block(reader, load) for reader in use.owner.results[0].uses)


def _load_word(_ctx: RewriteContext, extract: Operation) -> bool:
    vector = g.data_inputs(extract)[0]
    load = vector.owner
    if not isinstance(load, Operation) or load.name is not I_Load:
        return False
    properties = load.props(LoadProperties)
    typ = g.value_type(vector)
    layout = function_of(load).data_layout
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or typ.num_elements < 2
        or not isinstance(typ.element_type, IntegerType)
        or typ.element_type.bits % 8
        or not layout.little_endian
        or properties.volatile
        or properties.ordering is not None
        or properties.memory_bits is not None
        or properties.elementwise
    ):
        return False
    lane_bits = typ.element_type.bits
    bits = lane_bits * typ.num_elements
    if bits not in (16, 32, 64) or layout.store_size(typ) * 8 != bits:
        return False
    lanes = [(use, _lane(use, typ)) for use in list(vector.uses)]
    # Scalar code in the load's block reads a lane, and no reader there
    # takes the vector.
    if not any(
        index is not None and _read_in_block(use, load) for use, index in lanes
    ) or any(index is None and _in_block(use, load) for use, index in lanes):
        return False
    block = load.block
    function = function_of(load)
    word_type = IntegerType(bits)
    frozen = build_value(block, I_Freeze, typ, (vector,), MIOperationProperties())
    word = build_value(block, I_BitCast, word_type, (frozen,), CastProperties())
    back: Value | None = None
    for use, index in lanes:
        if index is None:
            if back is None:
                back = build_value(block, I_BitCast, typ, (word,), CastProperties())
            use.set(back)
            continue
        assert isinstance(use, OpOperand)
        reader = use.owner
        shifted = word
        if index:
            amount = build_iconst(function, word_type, index * lane_bits)
            shifted = build_value(
                reader.block, I_LShr, word_type, (word, amount), BinOpProperties()
            )
        lane = build_value(
            reader.block, I_Trunc, typ.element_type, (shifted,), CastProperties()
        )
        replace_pure(reader, lane)
    return True


R_LOAD_WORD_FOR_LANES = RewriteRule(_load_word, operations=(I_ExtractElement,))
