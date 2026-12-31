"""Read NEON all-zero or all-one lanes without a MOVMSK instruction."""

from __future__ import annotations

from ir.ir import Block, Operation, OpOperand, Value
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.generic_build import build_constant, build_iconst, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    I_And,
    I_BitCast,
    I_BuiltinCall,
    I_ExtractElement,
    I_ICmp,
    I_SExt,
    I_Trunc,
)
from llvm_ir.constant_pool import signed_integer
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mioperation import MIOperationProperties
from passes.refusal import RefusedInputError

from .vector_legalize import native_integer_vector


def _call(
    block: Block, name: str, typ: IntegerType | VectorType, *args: Value
) -> Value:
    return build_value(
        block,
        I_BuiltinCall,
        typ,
        args,
        BuiltinCallProperties(
            function_type=FunctionType(
                typ, tuple(g.value_type(arg) for arg in args), False
            ),
            callee_name=name,
            num_arguments=len(args),
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )


def _extract(block: Block, value: Value, index: Value, lane: IntegerType) -> Value:
    return build_value(
        block, I_ExtractElement, lane, [value, index], MIOperationProperties()
    )


def _test(value: Value) -> str | None:
    """If only equality to zero or only equality to -1 is observed,
    any or all can stand in for the original bits."""
    test = None
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.name is not I_ICmp:
            return None
        op = use.owner
        if op.props(CompareProperties).pred not in (Predicate.EQ, Predicate.NE):
            return None
        other = g.int_constant(op.operands[1 - use.number].value)
        if other not in (0, -1) or (test is not None and other != test):
            return None
        test = other
    return {0: "or", -1: "and"}.get(test) if test is not None else None


def _reduce(block: Block, kind: str, lanes: Value, lane: IntegerType, n: int) -> Value:
    return _call(block, f"llvm.vector.reduce.{kind}.v{n}i{lane.bits}", lane, lanes)


def _packed(block: Block, lanes: Value, typ: VectorType, lane: IntegerType) -> Value:
    # Each lane supplies a different bit. Sums cannot carry into another
    # bit. For sixteen bytes reduce the two groups of eight separately.
    n = typ.num_elements
    weights = ConstantVector(
        typ,
        [ConstantInt(lane, signed_integer(1 << (i % 8), lane.bits)) for i in range(n)],
    )
    masked = build_value(
        block,
        I_And,
        typ,
        [lanes, build_constant(function_of(block), weights)],
        BinOpProperties(),
    )
    if n <= 8:
        return _reduce(block, "add", masked, lane, n)
    for _ in range(3):
        masked = _call(block, "llvm.aarch64.neon.addp.v16i8", typ, masked, masked)
    half = IntegerType(16)
    pairs = build_value(
        block, I_BitCast, VectorType(half, 8), [masked], CastProperties()
    )
    return _extract(
        block, pairs, build_iconst(function_of(block), IntegerType(32), 0), half
    )


def read_bits(user: Operation, lanes: Value) -> Value:
    typ = g.value_type(lanes)
    assert isinstance(typ, VectorType)
    # All bits in a comparison lane agree. Narrow a wide mask to
    # one register before the usual bit packing or any/all reduction.
    if (
        isinstance(typ.element_type, IntegerType)
        and typ.num_elements in (4, 8, 16)
        and typ.element_type.bits * typ.num_elements > 128
    ):
        typ = VectorType(IntegerType(128 // typ.num_elements), typ.num_elements)
        lanes = build_value(user.block, I_Trunc, typ, [lanes], CastProperties())
    if not native_integer_vector(typ) or typ.num_elements < 2:
        raise RefusedInputError(
            f"@{function_of(user).name}: unsupported AArch64 mask "
            f"of {typ.num_elements} lanes"
        )
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    block = user.block
    n = typ.num_elements
    dest = g.value_type(user.results[0])
    assert isinstance(dest, IntegerType)
    if user.name is I_ExtractElement:
        value = _extract(block, lanes, user.operands[1].value, lane)
    else:
        kind = (
            _test(user.results[0])
            if user.name is I_BitCast
            else user.props(BuiltinCallProperties).callee_name.split(".")[3]
        )
        if kind in ("and", "or"):
            # Each half of an all-ones doubleword is another true lane.
            if lane.bits == 64:
                lane = IntegerType(32)
                n *= 2
                lanes = build_value(
                    block, I_BitCast, VectorType(lane, n), [lanes], CastProperties()
                )
            value = _reduce(block, "umax" if kind == "or" else "umin", lanes, lane, n)
        elif kind is None:
            value = _packed(block, lanes, typ, lane)
        else:
            raise RefusedInputError(
                f"@{function_of(user).name}: unsupported AArch64 mask reduction {kind}"
            )
    source = g.value_type(value)
    assert isinstance(source, IntegerType)
    if source == dest:
        return value
    cast = I_SExt if source.bits < dest.bits else I_Trunc
    return build_value(block, cast, dest, [value], CastProperties())
