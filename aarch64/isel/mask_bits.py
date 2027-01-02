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
    I_Or,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_Trunc,
    I_ZExt,
)
from llvm_ir.constant_pool import signed_integer
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mioperation import MIOperationProperties
from passes.refusal import RefusedInputError


def pure_builtin_call(
    block: Block, name: str, typ: IntegerType | VectorType, *args: Value
) -> Value:
    """A call of the builtin `name` without side effects, returning `typ`."""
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
    if n == 1:
        # The reduction of one lane, which no rule after this pass takes.
        zero = build_iconst(function_of(block), IntegerType(32), 0)
        return _extract(block, lanes, zero, lane)
    return pure_builtin_call(
        block, f"llvm.vector.reduce.{kind}.v{n}i{lane.bits}", lane, lanes
    )


def _packed(block: Block, lanes: Value, typ: VectorType, lane: IntegerType) -> Value:
    # Each lane supplies a different bit. Sums cannot carry into another
    # bit. For sixteen bytes reduce the two groups of eight separately.
    n = typ.num_elements
    if n == 1:
        # Its lane, 0 or -1, holds the bit; readers keep the bits they need.
        return _extract(
            block, lanes, build_iconst(function_of(block), IntegerType(32), 0), lane
        )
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
        masked = pure_builtin_call(
            block, "llvm.aarch64.neon.addp.v16i8", typ, masked, masked
        )
    half = IntegerType(16)
    pairs = build_value(
        block, I_BitCast, VectorType(half, 8), [masked], CastProperties()
    )
    return _extract(
        block, pairs, build_iconst(function_of(block), IntegerType(32), 0), half
    )


def _packed_groups(block: Block, lanes: Value, n: int, dest: IntegerType) -> Value:
    """The bits of more than sixteen byte lanes, sixteen at a time, each
    group shifted to its place in `dest`. `n` counts the padded lanes: no
    group starts at or beyond the width of `dest`, where the shift would be
    poison, and the padding of the last group leaves through the shift."""
    function = function_of(block)
    byte = IntegerType(8)
    group = VectorType(byte, 16)
    whole: Value | None = None
    for start in range(0, min(n, dest.bits), 16):
        indices = ConstantVector(
            VectorType(IntegerType(32), 16),
            [ConstantInt(IntegerType(32), start + i) for i in range(16)],
        )
        part = build_value(
            block,
            I_ShuffleVector,
            group,
            [lanes, lanes, build_constant(function, indices)],
            MIOperationProperties(),
        )
        bits = build_value(
            block, I_ZExt, dest, [_packed(block, part, group, byte)], CastProperties()
        )
        if start:
            shift = build_iconst(function, dest, start)
            bits = build_value(block, I_Shl, dest, [bits, shift], BinOpProperties())
            assert whole is not None
            bits = build_value(block, I_Or, dest, [whole, bits], BinOpProperties())
        whole = bits
    assert whole is not None
    return whole


def _kind(user: Operation) -> str | None:
    """The reduction a bitcast or reduction of a mask stands for."""
    if user.name is I_BitCast:
        return _test(user.results[0])
    return user.props(BuiltinCallProperties).callee_name.split(".")[3]


def _padded(user: Operation, lanes: Value, typ: VectorType, lane: IntegerType) -> Value:
    n = typ.num_elements
    wide = 1 << n.bit_length()
    true = _kind(user) == "and"
    fill = ConstantVector(typ, [ConstantInt(lane, -1 if true else 0)] * n)
    indices = ConstantVector(
        VectorType(IntegerType(32), wide),
        [ConstantInt(IntegerType(32), min(i, n)) for i in range(wide)],
    )
    function = function_of(user)
    return build_value(
        user.block,
        I_ShuffleVector,
        VectorType(lane, wide),
        [lanes, build_constant(function, fill), build_constant(function, indices)],
        MIOperationProperties(),
    )


def read_bits(user: Operation, lanes: Value) -> Value:
    typ = g.value_type(lanes)
    assert isinstance(typ, VectorType)
    n = typ.num_elements
    lane = typ.element_type
    if n > 64 or not isinstance(lane, IntegerType):
        raise RefusedInputError(
            f"@{function_of(user).name}: unsupported AArch64 mask of {n} lanes"
        )
    block = user.block
    if user.name is not I_ExtractElement and n & (n - 1):
        # Pad to a power of two with lanes that change no result: false,
        # or true where only whether all lanes are set is observed.
        lanes, n = _padded(user, lanes, typ, lane), 1 << n.bit_length()
        typ = VectorType(lane, n)
    # Every bit in a lane agrees. Narrow wide masks to Q for a reduction,
    # or to bytes where more than sixteen lanes take several Q registers
    # that the vector legalizer reduces one into the other; an extract
    # reads one lane of the split vector. The vector legalizer pads
    # shorter reductions with the operation's identity.
    if user.name is not I_ExtractElement and n * lane.bits > 128:
        lane = IntegerType(max(8, 128 // n))
        typ = VectorType(lane, n)
        lanes = build_value(block, I_Trunc, typ, [lanes], CastProperties())
    dest = g.value_type(user.results[0])
    assert isinstance(dest, IntegerType)
    if user.name is I_ExtractElement:
        value = _extract(block, lanes, user.operands[1].value, lane)
    else:
        kind = _kind(user)
        if kind in ("and", "or"):
            # Each half of an all-ones doubleword is another true lane.
            if lane.bits == 64:
                lane = IntegerType(32)
                n *= 2
                lanes = build_value(
                    block, I_BitCast, VectorType(lane, n), [lanes], CastProperties()
                )
            value = _reduce(block, "umax" if kind == "or" else "umin", lanes, lane, n)
        elif kind == "xor":
            # Lanes are 0 or -1: the low bit of their sum is the parity.
            value = _reduce(block, "add", lanes, lane, n)
        elif kind is None and n > 16:
            value = _packed_groups(block, lanes, n, dest)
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
