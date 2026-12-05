"""Gather bytes from a masked load wider than a ZMM register through ZMM pieces.

The loop vectorizer reads one field of interleaved records as a masked load
of all their bytes that only the field's bytes are active in, and shuffles
those out. For example F14VectorMap's iteration over 16 records of 16
bytes:

    %all = call <241 x i8> @llvm.masked.load.v241i8.p0(ptr align 1 %p,
               <241 x i1> <true, false x 15, true, ...>, <241 x i8> poison)
    %field = shufflevector <241 x i8> %all, <241 x i8> poison,
               <16 x i32> <240, 224, ..., 16, 0>

`rewrite_masked_memory()` (isel/masked_memory.py) would load each byte on
its own. On a CPU that uses ZMM registers and has VBMI, as LLVM's x86
lowering does, `gather_masked_bytes()` instead loads each 64 bytes that
hold an active lane under its part of the mask (`<64 x i8>` masked loads,
`vmovdqu8` under a mask register), and puts the bytes each shuffle wants
together by two-source shuffles of those (`vpermt2b`), pair by pair, each
byte at its place in the result; a shuffle taking the low lanes of the
last one gives the result.
"""

from __future__ import annotations

from functools import partial
from math import gcd

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, build_poison, build_value, function_of
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import I_BuiltinCall, I_ShuffleVector
from isel.masked_memory import constant_mask, masked_parts, masked_signature
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    PoisonValue,
)
from llvm_ir.gep import signed_index
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.mioperation import MIOperationProperties
from mir.mistate import optional_input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.isel.vector import zmm_registers
from x86.policy import X86Policy

_CHUNK = 64
_I1 = IntegerType(1)
_I8 = IntegerType(8)
_I32 = IntegerType(32)
_CHUNK_TYPE = VectorType(_I8, _CHUNK)
# What a gathered shuffle may make: the bytes of an XMM, YMM or ZMM register.
_RESULT_LANES = (16, 32, 64)

# Where each lane a shuffle wants is in a vector: lane of the result ->
# lane of the vector.
type _Places = dict[int, int]


def masked_byte_gather_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_gather, policy.features), callee_prefixes=("llvm.masked.load.",)
    )


def _gather(features: X86Feature, ctx: RewriteContext, call: Operation) -> bool:
    if not zmm_registers(features) or X86Feature.FeatureVBMI not in features:
        return False
    shuffles = gathered_shuffles(call)
    if shuffles is None:
        return False
    gather_masked_bytes(ctx, call, shuffles)
    return True


def gathered_shuffles(call: Operation) -> list[Operation] | None:
    """The shuffles that read masked byte load `call`, where it is more than
    a ZMM register of bytes, at most four, its mask is constant, and each of
    its readers is a shuffle of it alone into 16, 32 or 64 bytes that reads
    only active lanes; None where any of that does not hold."""
    stored, _, _, mask, passthru, typ = masked_parts(call)
    if (
        stored is not None
        or typ.element_type != _I8
        or not _CHUNK < typ.num_elements <= 4 * _CHUNK
        or g.call_properties(call).bundles
    ):
        return None
    active = constant_mask(mask)
    assert passthru is not None
    if active is None or not (
        g.is_undef_or_poison(passthru)
        or isinstance(g.payload(passthru), ConstantAggregateZero)
    ):
        return None
    shuffles = []
    for use in call.results[0].uses:
        if not isinstance(use, OpOperand) or use.number != 0:
            return None
        reader = use.owner
        if reader.name is not I_ShuffleVector or not g.is_undef_or_poison(
            g.data_inputs(reader)[1]
        ):
            return None
        lanes = g.vector_mask(reader.results[0])
        if (
            lanes is None
            or len(lanes) not in _RESULT_LANES
            or any(lane is not None and not active[lane] for lane in lanes)
        ):
            return None
        shuffles.append(reader)
    return shuffles or None


def gather_masked_bytes(
    ctx: RewriteContext, call: Operation, shuffles: list[Operation]
) -> None:
    """Replace masked byte load `call` and the `shuffles` that read it
    (`gathered_shuffles()`) by masked loads of its 64-byte chunks and
    two-source shuffles of those."""
    _, pointer, align, mask, _, typ = masked_parts(call)
    active = constant_mask(mask)
    assert active is not None
    function = ctx.function
    block = call.block
    state = optional_input_state(call)
    chunks: dict[int, Value] = {}
    for start in range(0, typ.num_elements, _CHUNK):
        lanes = [
            start + k < typ.num_elements and active[start + k] for k in range(_CHUNK)
        ]
        if not any(lanes):
            continue
        address = pointer
        if start:
            pointer_type = g.value_type(pointer)
            assert isinstance(pointer_type, PointerType)
            bits = function.data_layout.index_size_bits(pointer_type.address_space_id)
            offset = build_constant(
                function, ConstantInt(IntegerType(bits), signed_index(start, bits))
            )
            address = build_value(
                block,
                I_PtrAdd,
                pointer_type,
                [pointer, offset],
                MIOperationProperties(),
            )
        chunk_mask = build_constant(
            function,
            ConstantVector(
                VectorType(_I1, _CHUNK),
                [ConstantInt(_I1, -1 if lane else 0) for lane in lanes],
            ),
        )
        name, function_type = masked_signature(
            call, _CHUNK_TYPE, VectorType(_I1, _CHUNK)
        )
        callee = declare_function(function_of(call), name, function_type)
        arguments = [address]
        if align is not None:
            arguments.append(
                build_constant(
                    function, ConstantInt(_I32, gcd(align, start) if start else align)
                )
            )
        arguments += [chunk_mask, build_poison(function, _CHUNK_TYPE)]
        operands = [build_constant(function, callee), *arguments]
        if state is not None:
            operands.append(state)
        load = build_call(
            block,
            _CHUNK_TYPE,
            operands,
            build_call_properties(
                I_BuiltinCall,
                {"num_arguments": len(arguments), "function_type": function_type},
            ),
        )
        if state is not None:
            state = load.add_result(type_state)
        chunks[start] = load.results[0]
    for shuffle in shuffles:
        lanes = g.vector_mask(shuffle.results[0])
        assert lanes is not None
        replace_uses_with(
            shuffle.results[0], _gathered(ctx, call, chunks, lanes, shuffle)
        )
        invalidate_operation(shuffle)
    if state is not None:
        replace_uses_with(state_result(call), state)
    invalidate_operation(call)


def _gathered(
    ctx: RewriteContext,
    call: Operation,
    chunks: dict[int, Value],
    lanes: tuple[int | None, ...],
    shuffle: Operation,
) -> Value:
    """The bytes `lanes` names, out of `chunks`: the chunks that hold any of
    them joined pair by pair, each wanted byte at its lane of the result."""
    block = call.block
    pieces: list[tuple[Value, _Places]] = []
    for start, chunk in chunks.items():
        places = {
            k: lane - start
            for k, lane in enumerate(lanes)
            if lane is not None and start <= lane < start + _CHUNK
        }
        if places:
            pieces.append((chunk, places))
    if len(pieces) == 1:
        value, places = pieces[0]
        if any(k != place for k, place in places.items()):
            value = _shuffle(ctx, call, (value, None), (places, {}))
            places = {k: k for k in places}
        pieces = [(value, places)]
    while len(pieces) > 1:
        joined = []
        for first, second in zip(pieces[::2], pieces[1::2], strict=False):
            value = _shuffle(ctx, call, (first[0], second[0]), (first[1], second[1]))
            joined.append((value, {k: k for k in (*first[1], *second[1])}))
        if len(pieces) % 2:
            joined.append(pieces[-1])
        pieces = joined
    value = pieces[0][0]
    typ = g.value_type(shuffle.results[0])
    assert isinstance(typ, VectorType)
    if typ.num_elements == _CHUNK:
        return value
    return build_value(
        block,
        I_ShuffleVector,
        typ,
        (
            value,
            build_poison(ctx.function, _CHUNK_TYPE),
            _indices(ctx, list(range(typ.num_elements))),
        ),
        MIOperationProperties(),
    )


def _shuffle(
    ctx: RewriteContext,
    call: Operation,
    sources: tuple[Value, Value | None],
    places: tuple[_Places, _Places],
) -> Value:
    """A `<64 x i8>` shuffle of `sources` that puts lane `places[0][k]` of
    the first in lane k, and lane `places[1][k]` of the second; the other
    lanes undefined."""
    first, second = places
    lanes: list[int | None] = [None] * _CHUNK
    for k, place in first.items():
        lanes[k] = place
    for k, place in second.items():
        lanes[k] = _CHUNK + place
    other = sources[1]
    if other is None:
        other = build_poison(ctx.function, _CHUNK_TYPE)
    return build_value(
        call.block,
        I_ShuffleVector,
        _CHUNK_TYPE,
        (sources[0], other, _indices(ctx, lanes)),
        MIOperationProperties(),
    )


def _indices(ctx: RewriteContext, lanes: list[int | None]) -> Value:
    return build_constant(
        ctx.function,
        ConstantVector(
            VectorType(_I32, len(lanes)),
            [
                PoisonValue(_I32) if lane is None else ConstantInt(_I32, lane)
                for lane in lanes
            ],
        ),
    )
