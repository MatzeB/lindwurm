"""Select paired signed lane reads through one native integer word.

The target opts into R_SHARED_PACKED_SIGNED_EXTRACTS before scalar selection.
It preserves the vector for its other users and shares only its low word's
integer transfer. No memory operation or register-allocation policy changes.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import LLVMValueType
from isel.generic_rewrite import GenericRewriteContext
from isel.rewrite import RewriteRule
from llvm_ir.types import IntegerType, VectorType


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
    frozen = ctx.emit(
        anchor, ops.I_Freeze, (vector,), LLVMValueType(g.value_type(vector))
    )
    word = ctx.emit(anchor, ops.I_BitCast, (frozen,), LLVMValueType(i64))
    narrow = ctx.emit(anchor, ops.I_Trunc, (word,), LLVMValueType(IntegerType(32)))
    lower = ctx.emit(anchor, ops.I_SExt, (narrow,), LLVMValueType(i64))
    upper = ctx.emit(
        anchor,
        ops.I_AShr,
        (word, ctx.constant(anchor, i64, 32)),
        LLVMValueType(i64),
    )
    ctx.replace(low, lower)
    ctx.replace(high, upper)
    return True


R_SHARED_PACKED_SIGNED_EXTRACTS = RewriteRule(
    _shared_packed_signed_extracts, operations=(ops.I_SExt,)
)
