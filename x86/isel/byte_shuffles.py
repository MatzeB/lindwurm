"""Byte selections as one PSHUFB, before vector legalization.

## Interface

`byte_shuffle_rule(features)`, a rewrite rule for SSSE3, replaces a chain
of at least two operations on a 128-bit integer vector that each only move
whole bytes, or clear them, by one `pshufb` of the chain's source with a
constant mask (`llvm.x86.ssse3.pshuf.b.128` between bitcasts). The
operations are:

- `lshr` and `shl` by constants that are multiples of 8 and narrower than
  the lane, per lane;
- `and` with a constant whose every byte is 0x00 or 0xff;
- `shufflevector` of one vector of the same type with an undefined or
  zero second operand.

The same rule takes an OR tree assembling whole bytes into wider lanes.
The byte trace in isel/loaded_bytes.py stops at a single byte vector.
It can duplicate bytes and supply zeroes via the high bit of the mask.

Every operation but the last must be read once, by the next one, in the
same block. A result byte is then a byte of the source or zero, and the
mask names that byte or sets bit 7. Undefined bytes are zero too.

For example, SLP-vectorized AES T-table rounds index their gathers with
`shufflevector(and(lshr(s, 16), 255), <2, 3, 0, 1>)`: `vpsrld`, `vandps`
and `vpshufd` on the gather's dependency chain become one `vpshufb`.

## Why here

LLVM's DAG combine treats byte shifts and byte masks as shuffles with
zeroing (`getFauxShuffleMask()`) and merges a chain of shuffles into one
PSHUFB (`combineX86ShufflesRecursively()`). Here the chain is still whole
before vector legalization splits or widens it. The rule emits the target
intrinsic rather than a generic `shufflevector` with a zero vector, which
the x86 shuffle lowering would select as two PSHUFB and an OR. Wider
vectors stay as they are: a 256-bit PSHUFB only moves bytes within each
128-bit half (doc/x86_vectors.md).
"""

from __future__ import annotations

from functools import partial

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, build_value, function_of
from isel.generic_ops import (
    CastProperties,
    I_And,
    I_BitCast,
    I_Call,
    I_Constant,
    I_LShr,
    I_Or,
    I_Shl,
    I_ShuffleVector,
)
from isel.loaded_bytes import byte_columns
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from isel.vector_legalize import constant_lane
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.types import FunctionType, IntegerType, VectorType
from x86.gen.features import X86Feature

_PSHUFB = "llvm.x86.ssse3.pshuf.b.128"
_BYTES = VectorType(IntegerType(8), 16)
# A result byte: the number of a source byte, or one of these.
_ZERO = -1
_UNDEF = -2
_CHAIN = (I_LShr, I_Shl, I_And, I_ShuffleVector)
# How many operations a chain is followed through.
_DEPTH = 8


def byte_shuffle_rule(features: X86Feature) -> RewriteRule[RewriteContext]:
    """PSHUFB for byte moves, byte masks and assembled columns with SSSE3."""
    return RewriteRule(
        partial(_combine, features=features),
        operations=(*_CHAIN, I_Or),
    )


def _combine(_ctx: RewriteContext, operation: Operation, features: X86Feature) -> bool:
    if X86Feature.FeatureSSSE3 not in features:
        return False
    result = operation.results[0]
    typ = g.value_type(result)
    if (
        not isinstance(typ, VectorType)
        or not _bytes_vector(typ)
        or _extends(result, operation.block, typ)
    ):
        return False
    if operation.name is I_Or:
        # Let the outer OR see every column before taking a partial mask.
        if typ == _BYTES or any(
            isinstance(use, OpOperand) and use.owner.name is I_Or for use in result.uses
        ):
            return False
        traced = byte_columns(operation, _BYTES)
    else:
        traced = _trace(operation, typ, _DEPTH)
    if traced is None:
        return False
    source, chain, selection = traced
    if len(chain) < 2:
        # One shift, mask or PSHUFD is as cheap as PSHUFB.
        return False
    block = operation.block
    function = function_of(block)
    bytes_ = (
        source
        if g.value_type(source) == _BYTES
        else build_value(block, I_BitCast, _BYTES, (source,), CastProperties())
    )
    mask = ConstantVector(
        _BYTES,
        [
            ConstantInt(IntegerType(8), byte if byte >= 0 else -128)
            for byte in selection
        ],
    )
    function_type = FunctionType(_BYTES, (_BYTES, _BYTES), False)
    target = declare_function(function, _PSHUFB, function_type)
    shuffled = build_call(
        block,
        _BYTES,
        (
            build_constant(function, target),
            bytes_,
            build_constant(function, mask),
        ),
        build_call_properties(
            I_Call,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": function_type,
                "num_arguments": 2,
                "argument_attributes": (),
            },
        ),
    )
    replace_pure(
        operation,
        build_value(
            block,
            I_BitCast,
            typ,
            (shuffled.results[0],),
            CastProperties(),
        ),
    )
    for dead in chain[1:]:
        if not any(value.uses for value in dead.results):
            invalidate_operation(dead)
    return True


def _bytes_vector(typ: VectorType) -> bool:
    """Whether `typ` is a 128-bit vector of integer lanes of whole bytes."""
    return (
        not typ.scalable
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits in (8, 16, 32, 64)
        and typ.element_type.bits * typ.num_elements == 128
    )


def _extends(value: Value, block: Block, typ: VectorType) -> bool:
    """Whether the one reader of `value`, defined in `block`, would take it
    into its own chain: the rule then starts there instead."""
    if len(value.uses) != 1 or not isinstance(use := value.uses[0], OpOperand):
        return False
    reader = use.owner
    return (
        isinstance(reader, Operation)
        and reader.name in _CHAIN
        and reader.block is block
        and g.value_type(reader.results[0]) == typ
        and _step(reader, typ) is not None
    )


def _trace(
    root: Operation, typ: VectorType, depth: int
) -> tuple[Value, list[Operation], list[int]] | None:
    """The source of the chain ending at `root`, its operations from `root`
    up, and for each result byte the source byte or `_ZERO`/`_UNDEF`; None
    where `root` is no such chain."""
    chain: list[Operation] = []
    tables: list[list[int]] = []
    source: Value | None = None
    operation = root
    while len(chain) < depth:
        step = _step(operation, typ)
        if step is None:
            break
        source, table = step
        chain.append(operation)
        tables.append(table)
        owner = source.owner
        if (
            len(source.uses) != 1
            or not isinstance(owner, Operation)
            or owner.block is not root.block
            or owner.name not in _CHAIN
        ):
            break
        operation = owner
    if source is None or g.matches(source, I_Constant):
        return None
    selection: list[int] = []
    for byte in range(16):
        for table in tables:
            byte = table[byte]
            if byte < 0:
                break
        selection.append(byte)
    return source, chain, selection


def _step(operation: Operation, typ: VectorType) -> tuple[Value, list[int]] | None:
    """For an operation of the chain: its vector input and, for each result
    byte, the input byte it is or `_ZERO`/`_UNDEF`; None otherwise."""
    if operation.name not in _CHAIN or g.value_type(operation.results[0]) != typ:
        return None
    lanes = typ.num_elements
    size = 16 // lanes
    inputs = g.data_inputs(operation)
    if operation.name is I_ShuffleVector:
        first, second = inputs[0], inputs[1]
        mask = g.vector_mask(operation.results[0])
        if mask is None or g.value_type(first) != typ:
            return None
        zero_second = g.matches(second, I_Constant) and isinstance(
            g.payload(second), ConstantAggregateZero
        )
        if not (g.is_undef_or_poison(second) or zero_second):
            return None
        table: list[int] = []
        for lane in mask:
            for k in range(size):
                if lane is None:
                    table.append(_UNDEF)
                elif lane < lanes:
                    table.append(lane * size + k)
                else:
                    table.append(_ZERO if zero_second else _UNDEF)
        return first, table
    value, constant = inputs
    if operation.name is I_And and g.matches(value, I_Constant):
        value, constant = constant, value
    if not g.matches(constant, I_Constant) or g.value_type(value) != typ:
        return None
    payload = g.payload(constant)
    bits = size * 8
    table = []
    for lane in range(lanes):
        number = constant_lane(payload, lane)  # ty: ignore[invalid-argument-type]
        if isinstance(number, UndefValue):
            if operation.name is not I_And:
                return None
            table.extend([_ZERO] * size)
            continue
        if not isinstance(number, ConstantInt):
            return None
        amount = number.value & ((1 << bits) - 1)
        for k in range(size):
            if operation.name is I_And:
                byte = (amount >> (8 * k)) & 0xFF
                if byte not in (0, 0xFF):
                    return None
                table.append(lane * size + k if byte else _ZERO)
                continue
            if amount % 8 or amount >= bits:
                return None
            shift = amount // 8
            moved = k + shift if operation.name is I_LShr else k - shift
            table.append(lane * size + moved if 0 <= moved < size else _ZERO)
    return value, table
