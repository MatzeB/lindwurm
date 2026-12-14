"""x86's conversions of `half` for isel/half_promotion.py: F16C's VCVTPH2PS
and VCVTPS2PH where the function has them, the integer arithmetic of
isel/half_bits.py otherwise and for `bfloat`.

With F16C a scalar converts in lane 0 of an XMM register, as LLVM does:

    %f = fpext half %h to float   ->   vmovd %edi, %xmm0; vcvtph2ps %xmm0, %xmm0

the bits inserted into an `<8 x i16>`, converted by
`llvm.x86.vcvtph2ps.128` and lane 0 extracted; back by
`llvm.x86.vcvtps2ph.128` with rounding immediate 4, the current mode.
Lanes convert as they are: `<8 x half>` by `llvm.x86.vcvtph2ps.256`,
`<4 x half>` widened to eight lanes for the 128-bit form, `<16 x half>` by
`llvm.x86.avx512.mask.vcvtph2ps.512` of all lanes where the function has
AVX-512 and as two halves of eight otherwise. Other counts up to 16 convert
as the next of these, with undefined lanes above: a pair of scale and bias,
`<2 x half>`, is one `vcvtph2ps`. These are how Clang's `_cvtsh_ss()`,
`_mm_cvtph_ps()` and `_mm256_cvtph_ps()` arrive: as `fpext` of `half`.
The 128- and 256-bit `vcvtph2ps` intrinsics are those LLVM had before it
expressed them as `fpext`; here they name the instructions for vector
legalization and selection (x86/isel/simd_intrinsics.py).
The selector can fold a four-lane load through the padding shuffle: that
form of VCVTPH2PS reads precisely the original four words.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ops import (
    CastProperties,
    I_BitCast,
    I_BuiltinCall,
    I_ExtractElement,
    I_InsertElement,
    I_ShuffleVector,
)
from isel.half_bits import from_float, to_float
from isel.half_promotion import HalfConversions
from isel.rewrite_utils import declare_function
from llvm_ir.constants import ConstantInt, ConstantVector, PoisonValue
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    Type,
    VectorType,
    typ_float,
    typ_half,
)
from mir.arbitrary import arbitrary_state
from mir.mioperation import MIOperationProperties
from mir.mistate import type_state
from x86.gen.features import X86Feature
from x86.isel.lower_generic import build_runtime_call

_I16 = IntegerType(16)
_I32 = IntegerType(32)
_I64 = IntegerType(64)
_EIGHT_BITS = VectorType(_I16, 8)
# The current rounding mode.
_CURRENT = 4


def _call(block: Block, name: str, result: Type, arguments: tuple[Value, ...]) -> Value:
    signature = FunctionType(
        result, tuple(g.value_type(argument) for argument in arguments), False
    )
    function = function_of(block)
    callee = declare_function(function, name, signature)
    return build_call(
        block,
        result,
        (build_constant(function, callee), *arguments),
        build_call_properties(
            I_BuiltinCall,
            {
                "function_type": signature,
                "num_arguments": len(arguments),
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    ).results[0]


def _lane(block: Block, vector: Value, typ: Type) -> Value:
    return build_value(
        block,
        I_ExtractElement,
        typ,
        (vector, build_iconst(function_of(block), _I64, 0)),
        MIOperationProperties(),
    )


def _in_lane(block: Block, typ: VectorType, value: Value) -> Value:
    return build_value(
        block,
        I_InsertElement,
        typ,
        (
            build_poison(function_of(block), typ),
            value,
            build_iconst(function_of(block), _I64, 0),
        ),
        MIOperationProperties(),
    )


def _padded(block: Block, vector: Value, lanes: int) -> Value:
    """`vector` in the low lanes of one of `lanes` lanes, the others poison."""
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    if typ.num_elements == lanes:
        return vector
    function = function_of(block)
    indices = [
        ConstantInt(_I32, lane) if lane < typ.num_elements else PoisonValue(_I32)
        for lane in range(lanes)
    ]
    return build_value(
        block,
        I_ShuffleVector,
        VectorType(typ.element_type, lanes),
        (
            vector,
            build_poison(function, typ),
            build_constant(function, ConstantVector(VectorType(_I32, lanes), indices)),
        ),
        MIOperationProperties(),
    )


def _packed_lanes(typ: VectorType) -> int | None:
    """The lanes, 4, 8 or 16, of the packed conversion that converts a vector
    of type `typ`; None where its lanes go one by one."""
    if typ.element_type is not typ_half or not 2 <= typ.num_elements <= 16:
        return None
    return next(lanes for lanes in (4, 8, 16) if typ.num_elements <= lanes)


def _shuffle(block: Block, first: Value, second: Value | None, lanes: range) -> Value:
    """The `lanes` of `first` and `second` (poison for None) together."""
    typ = g.value_type(first)
    assert isinstance(typ, VectorType)
    function = function_of(block)
    indices = ConstantVector(
        VectorType(_I32, len(lanes)), [ConstantInt(_I32, lane) for lane in lanes]
    )
    return build_value(
        block,
        I_ShuffleVector,
        VectorType(typ.element_type, len(lanes)),
        (
            first,
            build_poison(function, typ) if second is None else second,
            build_constant(function, indices),
        ),
        MIOperationProperties(),
    )


def _f16c_to_float(block: Block, typ: Type, bits: Value) -> Value:
    if typ is not typ_half:
        return to_float(block, typ, bits)
    vector = _in_lane(block, _EIGHT_BITS, bits)
    floats = _call(block, "llvm.x86.vcvtph2ps.128", VectorType(typ_float, 4), (vector,))
    return _lane(block, floats, typ_float)


def _f16c_from_float(block: Block, typ: Type, value: Value) -> Value:
    if typ is not typ_half:
        return from_float(block, typ, value)
    vector = _in_lane(block, VectorType(typ_float, 4), value)
    rounding = build_iconst(function_of(block), _I32, _CURRENT)
    bits = _call(block, "llvm.x86.vcvtps2ph.128", _EIGHT_BITS, (vector, rounding))
    return _lane(block, bits, _I16)


class _F16CVectors:
    def __init__(self, avx512: bool) -> None:
        self.avx512 = avx512

    def __call__(self, block: Block, typ: Type, bits: Value) -> Value | None:
        assert isinstance(typ, VectorType)
        lanes = _packed_lanes(typ)
        if lanes is None:
            return None
        floats = self._convert(block, lanes, _padded(block, bits, max(lanes, 8)))
        if lanes == typ.num_elements:
            return floats
        return _shuffle(block, floats, None, range(typ.num_elements))

    def _convert(self, block: Block, lanes: int, bits: Value) -> Value:
        """`lanes` floats, 4, 8 or 16, of the low lanes of `bits`."""
        floats = VectorType(typ_float, lanes)
        if lanes == 4:
            return _call(block, "llvm.x86.vcvtph2ps.128", floats, (bits,))
        if lanes == 8:
            return _call(block, "llvm.x86.vcvtph2ps.256", floats, (bits,))
        function = function_of(block)
        if not self.avx512:
            low, high = (
                _call(
                    block,
                    "llvm.x86.vcvtph2ps.256",
                    VectorType(typ_float, 8),
                    (_shuffle(block, bits, None, range(start, start + 8)),),
                )
                for start in (0, 8)
            )
            return _shuffle(block, low, high, range(16))
        return _call(
            block,
            "llvm.x86.avx512.mask.vcvtph2ps.512",
            floats,
            (
                bits,
                build_poison(function, floats),
                build_iconst(function, IntegerType(16), -1),
                build_iconst(function, _I32, _CURRENT),
            ),
        )


def _f16c_from_floats(block: Block, typ: Type, value: Value) -> Value | None:
    """VCVTPS2PH of 4, 8 or 16 `float` lanes, 16 as two of eight, and of
    fewer lanes with undefined ones above."""
    assert isinstance(typ, VectorType)
    lanes = _packed_lanes(typ)
    if lanes is None:
        return None
    value = _padded(block, value, lanes)
    rounding = build_iconst(function_of(block), _I32, _CURRENT)
    if lanes == 4:
        bits = _call(block, "llvm.x86.vcvtps2ph.128", _EIGHT_BITS, (value, rounding))
    elif lanes == 8:
        bits = _call(block, "llvm.x86.vcvtps2ph.256", _EIGHT_BITS, (value, rounding))
    else:
        low, high = (
            _call(
                block,
                "llvm.x86.vcvtps2ph.256",
                _EIGHT_BITS,
                (_shuffle(block, value, None, range(start, start + 8)), rounding),
            )
            for start in (0, 8)
        )
        bits = _shuffle(block, low, high, range(16))
    if max(lanes, 8) == typ.num_elements:
        return bits
    return _shuffle(block, bits, None, range(typ.num_elements))


def _runtime(block: Block, name: str, typ: Type, argument: Value) -> Value:
    """A call of the runtime function `name`, which stands for a pure
    conversion: it reads the arbitrary state, as `frem`'s `fmod` does."""
    call = build_runtime_call(block, name, typ, (argument,), unordered=True)
    call.add_operand(arbitrary_state(function_of(block)))
    call.add_result(type_state)
    return call.results[0]


def _bits(block: Block, value: Value) -> Value:
    return build_value(block, I_BitCast, _I16, (value,), CastProperties())


def _libcall_to_float(block: Block, typ: Type, bits: Value) -> Value:
    """compiler-rt's `__extendhfsf2`, as llc calls it without F16C; a
    `bfloat` is its bits shifted into place."""
    if typ is not typ_half:
        return to_float(block, typ, bits)
    value = build_value(block, I_BitCast, typ, (bits,), CastProperties())
    return _runtime(block, "__extendhfsf2", typ_float, value)


def _libcall_from_float(block: Block, typ: Type, value: Value) -> Value:
    if typ is not typ_half:
        return from_float(block, typ, value)
    return _bits(block, _runtime(block, "__truncsfhf2", typ, value))


def _libcall_from_double(block: Block, typ: Type, value: Value) -> Value:
    """`__truncdfhf2` or `__truncdfbf2`, which round once, as llc calls
    them with or without F16C."""
    name = "__truncdfhf2" if typ is typ_half else "__truncdfbf2"
    return _bits(block, _runtime(block, name, typ, value))


def x86_half_conversions(features: X86Feature) -> HalfConversions:
    """F16C's conversions where `features` have it, else compiler-rt's;
    `fptrunc` of a `double` always calls compiler-rt."""
    if X86Feature.FeatureF16C not in features:
        return HalfConversions(
            _libcall_to_float,
            _libcall_from_float,
            _libcall_from_double,
        )
    return HalfConversions(
        _f16c_to_float,
        _f16c_from_float,
        _libcall_from_double,
        _F16CVectors(X86Feature.FeatureAVX512 in features),
        _f16c_from_floats,
    )
