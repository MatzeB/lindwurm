"""A lane of a truncated vector, read as a narrow lane of the source.

## Interface

`R_EXTRACT_TRUNCATED_LANE` rewrites `extractelement (trunc V), k` at a
constant k, where the truncation takes lanes of W bits to N bits and W is
a multiple of N, to `extractelement (bitcast V to <M x iN>), k * W / N`,
the lane's low N bits. A truncated `lshr V, C` whose lane k shifts by a
multiple of N below W reads `k * W / N + C_k / N` of V instead. The
truncation and the shift stay for their other readers.

The rule runs on unscheduled generic MIR before vector legalization, on a
little-endian target. It is not in combinespec: there the extraction moves
in front of a cast of one reader only (extelt of a cast), and
`combine.trunc.vector-element-slice` then turns the scalar truncation of
the extracted lane into a narrow extraction; LLVM's DAG combines the
multi-reader case.

## Example

The last AES round (OpenSSL's `AES_encrypt`), in LLVM's notation:

    %s = lshr <4 x i32> %v, splat (i32 24)
    %t = trunc nuw <4 x i32> %s to <4 x i8>
    %a = extractelement <4 x i8> %t, i64 0
    %b = extractelement <4 x i8> %t, i64 3

becomes

    %bytes = bitcast <4 x i32> %v to <16 x i8>
    %a = extractelement <16 x i8> %bytes, i64 3
    %b = extractelement <16 x i8> %bytes, i64 15

which x86 reads with `vpextrb $3` and `vpextrb $15`, as llc does. Without
the rule the truncation is a vector of its own: `vpsrld $24`, `vpackssdw`,
`vpsllw $8`, `vpsraw $8`, `vpacksswb`, then each byte read out of it.
`AES_decrypt` shifts each lane by another amount (`<24, 0, 8, 16>`), which
the byte index takes the same way.

## Why

A truncated vector that is only read lane by lane need not be built: each
lane is a piece of the source lane at a known place. Poison stays where it
was: a lane of V that is poison makes its bytes poison, as it made the
shifted and truncated lane, and a `nuw` or `exact` the rewrite drops only
made more of them poison.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import (
    CastProperties,
    I_BitCast,
    I_ExtractElement,
    I_LShr,
    I_Trunc,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import constant_lane
from llvm_ir.constants import Constant, ConstantInt
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationProperties


def _shift(shifted: Value, lane: int, bits: int) -> int | None:
    """By how many bits `shifted`, a shift right, moves lane `lane`: a
    constant below `bits`, or None."""
    amount = g.payload(g.data_inputs(g.operation(shifted))[1])
    if not isinstance(amount, Constant) or not isinstance(amount.type, VectorType):
        return None
    element = constant_lane(amount, lane)
    if not isinstance(element, ConstantInt) or not 0 <= element.value < bits:
        return None
    return element.value


def _extract_truncated_lane(_ctx: RewriteContext, extract: Operation) -> bool:
    truncated, index = g.data_inputs(extract)
    if not g.matches(truncated, I_Trunc):
        return False
    lane = g.int_constant(index)
    index_type = g.value_type(index)
    source = g.data_inputs(g.operation(truncated))[0]
    narrow, wide = g.value_type(truncated), g.value_type(source)
    function = function_of(extract)
    if (
        lane is None
        or not isinstance(index_type, IntegerType)
        or not isinstance(narrow, VectorType)
        or not isinstance(wide, VectorType)
        or wide.scalable
        or not 0 <= lane < wide.num_elements
        or not isinstance(narrow.element_type, IntegerType)
        or not isinstance(wide.element_type, IntegerType)
        or not function.data_layout.little_endian
    ):
        return False
    bits, wide_bits = narrow.element_type.bits, wide.element_type.bits
    if wide_bits % bits:
        return False
    ratio = wide_bits // bits
    position = lane * ratio
    if g.matches(source, I_LShr):
        shift = _shift(source, lane, wide_bits)
        if shift is not None and shift % bits == 0:
            position += shift // bits
            source = g.data_inputs(g.operation(source))[0]
    pieces = VectorType(narrow.element_type, wide.num_elements * ratio)
    block = extract.block
    bytes_ = build_value(block, I_BitCast, pieces, (source,), CastProperties())
    at = build_iconst(function, index_type, position)
    replace_pure(
        extract,
        build_value(
            block,
            I_ExtractElement,
            narrow.element_type,
            (bytes_, at),
            MIOperationProperties(),
        ),
    )
    return True


R_EXTRACT_TRUNCATED_LANE = RewriteRule(
    _extract_truncated_lane, operations=(I_ExtractElement,)
)
