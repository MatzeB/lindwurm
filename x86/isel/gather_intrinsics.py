"""Rewrite the AVX2 gather intrinsics as `g.gather` (isel/gather.py), and
the AVX-512 ones as `llvm.masked.gather`.

`llvm.x86.avx2.gather.d.ps.256(src, base, index, mask, scale)` loads lane
`i` from `base + sext(index[i]) * scale` where lane `i` of `mask` has its
sign bit set, and takes lane `i` of `src` elsewhere: `g.gather` with an
integer mask, the floating-point mask bitcast to integer lanes. The name
says the index lanes (`d`, `q`) and the data lanes (`d`, `q`, `ps`, `pd`),
and `.256` a YMM register for the wider of the two. Where the index has more
lanes than the data (`gather.d.q`, `gather.d.pd`), the data's number of low
index lanes is gathered; where the data has more (`gather.q.d`,
`gather.q.ps`), as many lanes as the index has are gathered from the low
lanes of `src` and `mask`, and the rest of the result is zero, as the
instruction leaves it. Selection then takes the VGATHER of the shapes
(x86/isel/_isel_gather.py), as for `llvm.masked.gather`.

`llvm.x86.avx512.mask.gather.dpi.512(src, base, index, mask, scale)` has
an `<N x i1>` mask, as `llvm.masked.gather` does; it becomes that of the
addresses `getelementptr iS, ptr base, sext(index)`, S the scale in bits,
which the masked memory rewrite keeps for the ZMM gather and isel/gather.py
takes apart into base, index and scale again. Its name says the index (`d`,
`q`) and data lanes (`i`, `q` integers, `s`, `d` floating-point) of 512
bits for the wider of the two. Those of 128 and 256 bits are `gather3siv4.df`
and its kin, named as the scatters are (x86/isel/scatter_intrinsics.py):
their low lanes are gathered as for AVX2.
"""

from __future__ import annotations

import re
from functools import partial

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_poison,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import GatherProperties, I_Gather
from isel.generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    GetElementPtrProperties,
    I_BitCast,
    I_BuiltinCall,
    I_Constant,
    I_GetElementPtr,
    I_SExt,
    I_ShuffleVector,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantVector,
)
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, optional_input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.policy import X86Policy

_NAME = re.compile(r"llvm\.x86\.avx2\.gather\.([dq])\.([dq]|ps|pd)(\.256)?")
_I32 = IntegerType(32)
_DATA = {
    "d": IntegerType(32),
    "q": IntegerType(64),
    "ps": typ_float,
    "pd": typ_double,
}


def gather_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_rewrite, policy), callee_prefixes=("llvm.x86.avx2.gather.",)
    )


def _signature(call: Operation, name: str) -> tuple[VectorType, VectorType]:
    """The data and index types of gather intrinsic `name`."""
    match = _NAME.fullmatch(name)
    if match is None:
        raise ValueError(f"Unknown gather intrinsic {name}")
    index_letter, data_letter, wide = match.groups()
    bits = 256 if wide else 128
    element = _DATA[data_letter]
    index_bits = 32 if index_letter == "d" else 64
    data_bits = 32 if data_letter in ("d", "ps") else 64
    # The wider of the lanes fills the register; the other fills 128 bits.
    lanes = bits // max(data_bits, index_bits)
    data = VectorType(element, max(lanes, 128 // data_bits))
    index = VectorType(IntegerType(index_bits), max(lanes, 128 // index_bits))
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    if (
        function_type.return_type != data
        or function_type.variable_arguments
        or [g.value_type(argument) for argument in arguments]
        != [data, PointerType(0), index, data, IntegerType(8)]
    ):
        raise ValueError(f"Invalid signature for {name}")
    return data, index


def _low_lanes(call: Operation, value: Value, lanes: int) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if typ.num_elements == lanes:
        return value
    return _shuffle(
        call, value, build_poison(function_of(call), typ), list(range(lanes))
    )


def _shuffle(call: Operation, first: Value, second: Value, lanes: list[int]) -> Value:
    typ = g.value_type(first)
    assert isinstance(typ, VectorType)
    indices = build_constant(
        function_of(call),
        ConstantVector(
            VectorType(_I32, len(lanes)), [ConstantInt(_I32, lane) for lane in lanes]
        ),
    )
    return build_value(
        call.block,
        I_ShuffleVector,
        VectorType(typ.element_type, len(lanes)),
        (first, second, indices),
        MIOperationProperties(),
    )


def _all_lanes(mask: Value, bits: int) -> bool:
    """Whether constant `mask` has the sign bit of every lane set."""
    payload = g.payload(mask) if g.matches(mask, I_Constant) else None
    if not isinstance(payload, ConstantVector):
        return False
    return all(
        (isinstance(lane, ConstantInt) and lane.value < 0)
        or (isinstance(lane, ConstantFP) and lane.bits >> (bits - 1) & 1)
        for lane in payload.operands
    )


def _rewrite(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    name = call.props(BuiltinCallProperties).callee_name
    data, index_type = _signature(call, name)
    if X86Feature.FeatureAVX2 not in policy.features:
        raise ValueError(f"{name} requires the avx2 target feature")
    source, base, index, mask, scale_value = g.call_arguments(call)
    scale = g.int_constant(scale_value)
    if scale not in (1, 2, 4, 8):
        raise ValueError(f"{name} needs a constant scale of 1, 2, 4 or 8")
    bits = 32 if data.element_type in (_I32, typ_float) else 64
    if _all_lanes(mask, bits):
        # Every lane loads: the source is not read.
        source = build_poison(function_of(call), data)
    lanes = min(data.num_elements, index_type.num_elements)
    gathered = VectorType(data.element_type, lanes)
    index = _low_lanes(call, index, lanes)
    source = _low_lanes(call, source, lanes)
    mask = _low_lanes(call, mask, lanes)
    if not isinstance(data.element_type, IntegerType):
        mask = build_value(
            call.block,
            I_BitCast,
            VectorType(IntegerType(bits), lanes),
            (mask,),
            CastProperties(),
        )
    value, state = build_values(
        call.block,
        I_Gather,
        (gathered, type_state),
        (base, index, mask, source, input_state(call)),
        GatherProperties(scale=scale, align=1),
    )
    if lanes < data.num_elements:
        # The lanes above the gathered ones are zero.
        zeros = build_constant(function_of(call), ConstantAggregateZero(gathered))
        value = _shuffle(call, value, zeros, list(range(data.num_elements)))
    replace_uses_with(call.results[0], value)
    replace_uses_with(state_result(call), state)
    invalidate_operation(call)
    return True


_WIDE_NAME = re.compile(r"llvm\.x86\.avx512\.mask\.gather\.([dq])p([idsq])\.512")
_NARROW_NAME = re.compile(
    r"llvm\.x86\.avx512\.mask\.gather3(siv|div)([248])\.(df|di|sf|si)"
)
_NARROW_DATA = {"sf": "s", "si": "i", "df": "d", "di": "q"}
_WIDE_DATA = {
    "i": IntegerType(32),
    "s": typ_float,
    "d": typ_double,
    "q": IntegerType(64),
}
_I1 = IntegerType(1)


def avx512_gather_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_rewrite_wide, policy),
        callee_prefixes=("llvm.x86.avx512.mask.gather",),
    )


def _rewrite_wide(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.x86.avx512.mask.gather.dpi.512(src, base, index, mask, scale)`
    and its kin as `llvm.masked.gather` of the lanes' addresses `base +
    sext(index[i]) * scale` under its `<N x i1>` mask, with `src` passing
    through: the masked memory rewrite keeps it for `vpgatherdd` and the
    others (isel/gather.py takes the addresses apart again)."""
    name = call.props(BuiltinCallProperties).callee_name
    if (match := _WIDE_NAME.fullmatch(name)) is not None:
        index_letter, data_letter = match.groups()
        element = _WIDE_DATA[data_letter]
        index_bits = 32 if index_letter == "d" else 64
        data_bits = 32 if data_letter in ("i", "s") else 64
        bits = 512
    elif (match := _NARROW_NAME.fullmatch(name)) is not None:
        kind, count, data_letters = match.groups()
        element = _WIDE_DATA[_NARROW_DATA[data_letters]]
        index_bits = 32 if kind == "siv" else 64
        data_bits = 32 if data_letters[0] == "s" else 64
        bits = int(count) * data_bits
        if bits not in (128, 256):
            raise ValueError(f"Unknown gather intrinsic {name}")
    else:
        raise ValueError(f"Unknown gather intrinsic {name}")
    needed, spelling = (
        (X86Feature.FeatureAVX512, "avx512f")
        if bits == 512
        else (X86Feature.FeatureAVX512 | X86Feature.FeatureVLX, "avx512vl")
    )
    if needed not in policy.features:
        raise ValueError(f"{name} requires the {spelling} target feature")
    lanes = bits // max(index_bits, data_bits)
    result_type = VectorType(element, max(lanes, 128 // data_bits))
    data = VectorType(element, lanes)
    index_type = VectorType(IntegerType(index_bits), max(lanes, 128 // index_bits))
    mask_type = VectorType(_I1, lanes)
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    if (
        function_type.return_type != result_type
        or function_type.variable_arguments
        or [g.value_type(argument) for argument in arguments]
        != [result_type, PointerType(0), index_type, mask_type, _I32]
    ):
        raise ValueError(f"Invalid signature for {name}")
    source, base, index, mask, scale_value = arguments
    scale = g.int_constant(scale_value)
    if scale not in (1, 2, 4, 8):
        raise ValueError(f"{name} needs a constant scale of 1, 2, 4 or 8")
    function = function_of(call)
    block = call.block
    i64 = IntegerType(64)
    source = _low_lanes(call, source, lanes)
    index = _low_lanes(call, index, lanes)
    if index_bits == 32:
        index = build_value(
            block, I_SExt, VectorType(i64, lanes), (index,), CastProperties()
        )
    pointers_type = VectorType(PointerType(0), lanes)
    pointers = build_value(
        block,
        I_GetElementPtr,
        pointers_type,
        (base, index),
        GetElementPtrProperties(source_element_type=IntegerType(scale * 8)),
    )
    mangled = {IntegerType(32): "i32", IntegerType(64): "i64"}.get(element) or (
        "f32" if element is typ_float else "f64"
    )
    gather_type = FunctionType(data, (pointers_type, mask_type, data), False)
    callee = declare_function(
        function, f"llvm.masked.gather.v{lanes}{mangled}.v{lanes}p0", gather_type
    )
    state = optional_input_state(call)
    operands = [build_constant(function, callee), pointers, mask, source]
    if state is not None:
        operands.append(state)
    gather = build_call(
        block,
        data,
        operands,
        build_call_properties(
            I_BuiltinCall, {"num_arguments": 3, "function_type": gather_type}
        ),
    )
    if state is not None:
        replace_uses_with(state_result(call), gather.add_result(type_state))
    value = gather.results[0]
    if data != result_type:
        # The lanes above the gathered ones are zero.
        zeros = build_constant(function, ConstantAggregateZero(data))
        value = _shuffle(call, value, zeros, list(range(result_type.num_elements)))
    replace_uses_with(call.results[0], value)
    invalidate_operation(call)
    return True
