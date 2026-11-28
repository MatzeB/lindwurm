"""Select paired signed lane reads through one native integer word.

The target opts into R_SHARED_PACKED_SIGNED_EXTRACTS before scalar selection.
It preserves the vector for its other users and shares only its low word's
integer transfer. No memory operation or register-allocation policy changes.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import BinOpProperties, CastProperties
from isel.generic_rewrite import GenericRewriteContext
from isel.rewrite import RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationProperties


def _signed_lane(operation: Operation) -> tuple[Value, int] | None:
    if operation.name is not ops.I_SExt:
        return None
    if g.value_type(operation.results[0]) != IntegerType(64):
        return None
    lane = g.data_inputs(operation)[0]
    if not g.matches(lane, ops.I_ExtractElement) or len(lane.uses) != 1:
        return None
    vector, index = g.data_inputs(g.operation(lane))
    typ = g.value_type(vector)
    if (
        not isinstance(typ, VectorType)
        or typ.num_elements != 2
        or typ.element_type != IntegerType(32)
    ):
        return None
    number = g.int_constant(index)
    if number is None or number not in (0, 1):
        return None
    return vector, number


def _shared_packed_signed_extracts(
    ctx: GenericRewriteContext, operation: Operation
) -> bool:
    """Two sext(extractelement <2 x i32>, 0/1) share a bitcast to i64.

    Forward to combinespec: low = sext(trunc(word)), high = ashr(word, 32),
    where word = bitcast(freeze(vector)). Both reads must occur in one block,
    each extraction has only its extension as a user, and the target is
    little-endian with native 64-bit integer/vector transfers. Freezing the
    vector prevents poison in one lane from contaminating the other through
    the whole-word bitcast; it refines, rather than invents, lane values.
    """
    matched = _signed_lane(operation)
    if matched is None or not ctx.layout.little_endian:
        return False
    vector, index = matched
    companion = None
    for use in vector.uses:
        if not isinstance(use, OpOperand) or use.number != 0:
            continue
        extract = use.owner
        if extract.name is not ops.I_ExtractElement:
            continue
        lane = extract.results[0]
        if len(lane.uses) != 1:
            continue
        reader = lane.uses[0]
        if not isinstance(reader, OpOperand):
            continue
        extension = reader.owner
        other = _signed_lane(extension) if isinstance(extension, Operation) else None
        if (
            isinstance(extension, Operation)
            and extension.block is operation.block
            and other is not None
            and other[0] is vector
            and other[1] == 1 - index
        ):
            companion = extension
            break
    if companion is None:
        return False
    low, high = (operation, companion) if index == 0 else (companion, operation)
    block = operation.block
    anchor = min((low, high), key=block.operations.index)
    i64 = IntegerType(64)
    frozen = build_value(
        anchor.block,
        ops.I_Freeze,
        g.value_type(vector),
        (vector,),
        MIOperationProperties(),
    )
    word = build_value(anchor.block, ops.I_BitCast, i64, (frozen,), CastProperties())
    narrow = build_value(
        anchor.block, ops.I_Trunc, IntegerType(32), (word,), CastProperties()
    )
    lower = build_value(anchor.block, ops.I_SExt, i64, (narrow,), CastProperties())
    upper = build_value(
        anchor.block,
        ops.I_AShr,
        i64,
        (word, build_iconst(function_of(anchor), i64, 32)),
        BinOpProperties(),
    )
    replace_pure(low, lower)
    replace_pure(high, upper)
    return True


R_SHARED_PACKED_SIGNED_EXTRACTS = RewriteRule(
    _shared_packed_signed_extracts, operations=(ops.I_SExt,)
)
