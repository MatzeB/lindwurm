"""The SSE, AVX and AVX-512 target intrinsics that are one instruction:
their instructions, features and signatures, for selection
(x86/isel/_isel_simd.py) and vector legalization, which keeps those of 256
bits on YMM pieces and those of 512 on ZMM pieces, or splits a 512-bit one
into its `narrower` form on the halves where its graph takes narrower
pieces (`narrow_target_intrinsics()` in x86/isel/vector_legalize.py).

`SIMD_INTRINSICS["llvm.x86.avx2.packuswb"]` is a `SimdIntrinsic` of kind
`BINARY`, the 128-bit instruction `PACKUSWBrr` (whose YMM form selection
takes for 256 bits), the feature AVX2, the result `<32 x i8>` and two
arguments `<16 x i16>`. The kinds:

- `BINARY`: `op a, b` of the two arguments: the packs, PSADBW, PSHUFB, the
  horizontal additions and subtractions, PMULHRSW, PSIGN, PAVG, the
  per-lane shifts of AVX2 and VPERMILPS/PD by a variable control.
- `PERMUTE`: VPERMD and VPERMPS, which take the indices (the intrinsic's
  second argument) first.
- `SHIFT`: a shift of all lanes by the count in the low quadword of an XMM
  register; the 256-bit forms take their count in an XMM register too.
- `SHIFT_IMMEDIATE`: the same by an i32: a constant is the immediate, any
  other value moves into an XMM register for the `SHIFT` form, as LLVM's
  `getTargetVShiftNode()` does.
- `BLEND`: BLENDVPS/PD, the second argument where the third's lane has its
  sign bit set; the legacy form takes that mask in XMM0.
- `CONVERT`: a conversion of the lanes of its one argument, for
  `avx512.mask.cvtps2dq.512` of all lanes in the current rounding mode,
  the form x86/isel/masked_conversions.py gives it.
- `CONVERT_IMMEDIATE`: VCVTPS2PH, `float` lanes to the i16 bits of `half`
  ones, rounding as its immediate (the intrinsic's second argument) says.
- `TEST`: PTEST and VTESTPS/PD, an i32 that is a condition of their flags:
  ZF for `testz`, CF for `testc`, neither for `testnzc`.

Clang 23 still emits all of these as target intrinsics; those it turns into
generic IR (constant shifts, `pmulh`, the blends of constant selectors) are
selected as such.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum, auto

from llvm_ir.types import IntegerType, Type, VectorType, typ_double, typ_float
from mir.mioperation import MIOperationName

from ..gen import instructions as ins
from ..gen.features import X86Feature
from ..operands import CCODE


class SimdKind(Enum):
    CONVERT = auto()
    CONVERT_IMMEDIATE = auto()
    BINARY = auto()
    PERMUTE = auto()
    SHIFT = auto()
    SHIFT_IMMEDIATE = auto()
    BLEND = auto()
    TEST = auto()


@dataclass(slots=True, frozen=True)
class SimdIntrinsic:
    """An intrinsic of `kind`: `op` is the 128-bit instruction, the YMM
    form of which selection takes for `bits` 256 (VPERMD and VPERMPS are
    their 256-bit instructions) and its ZMM form for `bits` 512;
    `condition` is a `TEST`'s. `narrower` names the intrinsic of half the
    width that does on each half what this one does on the whole, for one
    that works within 128-bit lanes."""

    kind: SimdKind
    op: MIOperationName
    bits: int
    feature: X86Feature
    spelling: str
    result: Type
    arguments: tuple[Type, ...]
    condition: CCODE | None = None
    narrower: str | None = None


_I8 = IntegerType(8)
_I16 = IntegerType(16)
_I32 = IntegerType(32)
_I64 = IntegerType(64)
_ELEMENTS = {"b": _I8, "w": _I16, "d": _I32, "q": _I64}
_FLOATS = {"ps": typ_float, "pd": typ_double}
_SSE2 = (X86Feature.FeatureSSE2, "sse2")
_SSE3 = (X86Feature.FeatureSSE3, "sse3")
_SSSE3 = (X86Feature.FeatureSSSE3, "ssse3")
_SSE41 = (X86Feature.FeatureSSE41, "sse4.1")
_AVX = (X86Feature.FeatureAVX, "avx")
_AVX2 = (X86Feature.FeatureAVX2, "avx2")
_AVX512F = (X86Feature.FeatureAVX512, "avx512f")
_F16C = (X86Feature.FeatureF16C, "f16c")
_AVX512BW = (X86Feature.FeatureBWI, "avx512bw")


def _vector(element: Type, bits: int) -> VectorType:
    width = (
        element.bits
        if isinstance(element, IntegerType)
        else (32 if element is typ_float else 64)
    )
    return VectorType(element, bits // width)


SIMD_INTRINSICS: dict[str, SimdIntrinsic] = {}


def _add(
    name: str,
    kind: SimdKind,
    op: MIOperationName,
    bits: int,
    feature: tuple[X86Feature, str],
    result: Type,
    *arguments: Type,
    condition: CCODE | None = None,
    narrower: str | None = None,
) -> None:
    SIMD_INTRINSICS[f"llvm.x86.{name}"] = SimdIntrinsic(
        kind,
        op,
        bits,
        feature[0],
        feature[1],
        result,
        arguments,
        condition,
        None if narrower is None else f"llvm.x86.{narrower}",
    )


def _binary(
    name128: str | None,
    name256: str | None,
    op: MIOperationName,
    feature128: tuple[X86Feature, str],
    feature256: tuple[X86Feature, str],
    result: Type,
    argument: Type,
) -> None:
    """The 128-bit intrinsic `name128` and the 256-bit `name256` of `op`,
    with results of `result` lanes and arguments of `argument` lanes. All
    of them work within 128-bit lanes: `name128` is the `narrower` form of
    `name256`."""
    for name, bits, feature in ((name128, 128, feature128), (name256, 256, feature256)):
        if name is not None:
            arg = _vector(argument, bits)
            _add(
                name,
                SimdKind.BINARY,
                op,
                bits,
                feature,
                _vector(result, bits),
                arg,
                arg,
                narrower=name128 if bits == 256 else None,
            )


# AVX truncating conversions return the x86 indefinite integer on overflow.
_add(
    "avx.cvtt.pd2dq.256",
    SimdKind.CONVERT,
    ins.I_VCVTTPD2DQYrr,
    256,
    _AVX,
    VectorType(_I32, 4),
    VectorType(typ_double, 4),
)
_add(
    "avx.cvtt.ps2dq.256",
    SimdKind.CONVERT,
    ins.I_VCVTTPS2DQYrr,
    256,
    _AVX,
    VectorType(_I32, 8),
    VectorType(typ_float, 8),
)


# Conversions in the current rounding mode, also with the indefinite integer.
_add(
    "sse2.cvtps2dq",
    SimdKind.CONVERT,
    ins.I_CVTPS2DQrr,
    128,
    _SSE2,
    VectorType(_I32, 4),
    VectorType(typ_float, 4),
)
_add(
    "avx.cvt.ps2dq.256",
    SimdKind.CONVERT,
    ins.I_VCVTPS2DQYrr,
    256,
    _AVX,
    VectorType(_I32, 8),
    VectorType(typ_float, 8),
)


_add(
    "avx512.mask.cvtps2dq.512",
    SimdKind.CONVERT,
    ins.I_VCVTPS2DQZrr,
    512,
    _AVX512F,
    VectorType(_I32, 16),
    VectorType(typ_float, 16),
    VectorType(_I32, 16),
    IntegerType(16),
    _I32,
    narrower="avx.cvt.ps2dq.256",
)
# F16C: `half` bits to `float` lanes, the 128-bit form from the low four of
# eight (x86/isel/half_conversions.py names these, as LLVM once did).
for _bits, _op in ((128, ins.I_VCVTPH2PSrr), (256, ins.I_VCVTPH2PSYrr)):
    _add(
        f"vcvtph2ps.{_bits}",
        SimdKind.CONVERT,
        _op,
        _bits,
        _F16C,
        _vector(typ_float, _bits),
        VectorType(_I16, 8),
    )
_add(
    "avx512.mask.vcvtph2ps.512",
    SimdKind.CONVERT,
    ins.I_VCVTPH2PSZrr,
    512,
    _AVX512F,
    VectorType(typ_float, 16),
    VectorType(_I16, 16),
    VectorType(typ_float, 16),
    IntegerType(16),
    _I32,
    narrower="vcvtph2ps.256",
)
# F16C: `float` lanes to `half` bits, the upper half of a 128-bit result zero.
for _bits, _op in ((128, ins.I_VCVTPS2PHrr), (256, ins.I_VCVTPS2PHYrr)):
    _add(
        f"vcvtps2ph.{_bits}",
        SimdKind.CONVERT_IMMEDIATE,
        _op,
        _bits,
        _F16C,
        VectorType(_I16, 8),
        _vector(typ_float, _bits),
        _I32,
    )


# Packs: signed words to signed or unsigned bytes, dwords to words.
for _stem, _op, _from, _to, _feature in (
    ("packsswb", ins.I_PACKSSWBrr, _I16, _I8, _SSE2),
    ("packssdw", ins.I_PACKSSDWrr, _I32, _I16, _SSE2),
    ("packuswb", ins.I_PACKUSWBrr, _I16, _I8, _SSE2),
    ("packusdw", ins.I_PACKUSDWrr, _I32, _I16, _SSE41),
):
    _binary(
        f"sse41.{_stem}" if _feature is _SSE41 else f"sse2.{_stem}.128",
        f"avx2.{_stem}",
        _op,
        _feature,
        _AVX2,
        _to,
        _from,
    )
_binary("sse2.psad.bw", "avx2.psad.bw", ins.I_PSADBWrr, _SSE2, _AVX2, _I64, _I8)
for _direction, _suffix, _op, _element, _feature in (
    ("min", "ps", ins.I_MINPSrr, typ_float, (X86Feature.FeatureSSE1, "sse")),
    ("max", "ps", ins.I_MAXPSrr, typ_float, (X86Feature.FeatureSSE1, "sse")),
    ("min", "pd", ins.I_MINPDrr, typ_double, _SSE2),
    ("max", "pd", ins.I_MAXPDrr, typ_double, _SSE2),
):
    _family = "sse" if _suffix == "ps" else "sse2"
    _binary(
        f"{_family}.{_direction}.{_suffix}",
        f"avx.{_direction}.{_suffix}.256",
        _op,
        _feature,
        _AVX,
        _element,
        _element,
    )
_binary("ssse3.pshuf.b.128", "avx2.pshuf.b", ins.I_PSHUFBrr, _SSSE3, _AVX2, _I8, _I8)
# Unsigned bytes times signed bytes, pairs added with signed saturation;
# x86/isel/pmaddubsw.py folds literal lanes.
_binary(
    "ssse3.pmadd.ub.sw.128",
    "avx2.pmadd.ub.sw",
    ins.I_PMADDUBSWrr,
    _SSSE3,
    _AVX2,
    _I16,
    _I8,
)
_binary(
    "ssse3.pmul.hr.sw.128",
    "avx2.pmul.hr.sw",
    ins.I_PMULHRSWrr,
    _SSSE3,
    _AVX2,
    _I16,
    _I16,
)
for _letter, _ops in (
    ("b", (ins.I_PAVGBrr, ins.I_PSIGNBrr)),
    ("w", (ins.I_PAVGWrr, ins.I_PSIGNWrr)),
    ("d", (None, ins.I_PSIGNDrr)),
):
    _element = _ELEMENTS[_letter]
    if _ops[0] is not None:
        _binary(
            f"sse2.pavg.{_letter}",
            f"avx2.pavg.{_letter}",
            _ops[0],
            _SSE2,
            _AVX2,
            _element,
            _element,
        )
    _binary(
        f"ssse3.psign.{_letter}.128",
        f"avx2.psign.{_letter}",
        _ops[1],
        _SSSE3,
        _AVX2,
        _element,
        _element,
    )
# Horizontal additions and subtractions, of integers with or without
# signed saturation and of floating point.
for _kind, _letter, _op in (
    ("add.w", "w", ins.I_PHADDWrr),
    ("add.d", "d", ins.I_PHADDDrr),
    ("add.sw", "w", ins.I_PHADDSWrr),
    ("sub.w", "w", ins.I_PHSUBWrr),
    ("sub.d", "d", ins.I_PHSUBDrr),
    ("sub.sw", "w", ins.I_PHSUBSWrr),
):
    _element = _ELEMENTS[_letter]
    _binary(
        f"ssse3.ph{_kind}.128",
        f"avx2.ph{_kind}",
        _op,
        _SSSE3,
        _AVX2,
        _element,
        _element,
    )
for _kind, _precision, _op in (
    ("hadd", "ps", ins.I_HADDPSrr),
    ("hadd", "pd", ins.I_HADDPDrr),
    ("hsub", "ps", ins.I_HSUBPSrr),
    ("hsub", "pd", ins.I_HSUBPDrr),
):
    _element = _FLOATS[_precision]
    _binary(
        f"sse3.{_kind}.{_precision}",
        f"avx.{_kind}.{_precision}.256",
        _op,
        _SSE3,
        _AVX,
        _element,
        _element,
    )
# The per-lane shifts of AVX2; out-of-range counts give zero, or the sign
# for `psrav`, unlike LLVM's shifts.
for _kind, _letter, _op in (
    ("psllv", "d", ins.I_VPSLLVDrr),
    ("psllv", "q", ins.I_VPSLLVQrr),
    ("psrlv", "d", ins.I_VPSRLVDrr),
    ("psrlv", "q", ins.I_VPSRLVQrr),
    ("psrav", "d", ins.I_VPSRAVDrr),
):
    _element = _ELEMENTS[_letter]
    _binary(
        f"avx2.{_kind}.{_letter}",
        f"avx2.{_kind}.{_letter}.256",
        _op,
        _AVX2,
        _AVX2,
        _element,
        _element,
    )
# Permutes by a variable control: in each 128-bit lane (VPERMILPS/PD), or
# across the register (VPERMD/PS).
for _precision, _index, _op in (
    ("ps", _I32, ins.I_VPERMILPSrr),
    ("pd", _I64, ins.I_VPERMILPDrr),
):
    for _bits, _suffix in ((128, ""), (256, ".256")):
        _data = _vector(_FLOATS[_precision], _bits)
        _add(
            f"avx.vpermilvar.{_precision}{_suffix}",
            SimdKind.BINARY,
            _op,
            _bits,
            _AVX,
            _data,
            _data,
            _vector(_index, _bits),
            narrower=f"avx.vpermilvar.{_precision}" if _bits == 256 else None,
        )
_add(
    "avx2.permd",
    SimdKind.PERMUTE,
    ins.I_VPERMDYrr,
    256,
    _AVX2,
    _vector(_I32, 256),
    _vector(_I32, 256),
    _vector(_I32, 256),
)
_add(
    "avx2.permps",
    SimdKind.PERMUTE,
    ins.I_VPERMPSYrr,
    256,
    _AVX2,
    _vector(typ_float, 256),
    _vector(typ_float, 256),
    _vector(_I32, 256),
)
# Lanes from anywhere in the whole vector, chosen by the indices of the
# second operand: AVX-512's of 512 bits, bytes with VBMI.
for _suffix, _op, _element, _index, _feature in (
    ("qi", ins.I_VPERMBZrr, _I8, _I8, (X86Feature.FeatureVBMI, "avx512vbmi")),
    ("hi", ins.I_VPERMWZrr, _I16, _I16, _AVX512BW),
    ("si", ins.I_VPERMDZrr, _I32, _I32, _AVX512F),
    ("sf", ins.I_VPERMPSZrr, typ_float, _I32, _AVX512F),
    ("di", ins.I_VPERMQZrr, _I64, _I64, _AVX512F),
    ("df", ins.I_VPERMPDZrr, typ_double, _I64, _AVX512F),
):
    _add(
        f"avx512.permvar.{_suffix}.512",
        SimdKind.PERMUTE,
        _op,
        512,
        _feature,
        _vector(_element, 512),
        _vector(_element, 512),
        _vector(_index, 512),
    )
# Bytes of each qword of the second operand from the bit offsets the first
# gives: `vpmultishiftqb`, which needs VBMI. The EVEX instruction of 128
# bits, whose ZMM form selection takes.
_add(
    "avx512.pmultishift.qb.512",
    SimdKind.BINARY,
    ins.I_VPMULTISHIFTQBZ128rr,
    512,
    (X86Feature.FeatureVBMI, "avx512vbmi"),
    _vector(_I8, 512),
    _vector(_I8, 512),
    _vector(_I8, 512),
)
# Shifts of all lanes by one count.
for _kind, _letters, _ops in (
    ("psll", "wdq", (ins.I_PSLLWrr, ins.I_PSLLDrr, ins.I_PSLLQrr)),
    ("psrl", "wdq", (ins.I_PSRLWrr, ins.I_PSRLDrr, ins.I_PSRLQrr)),
    ("psra", "wd", (ins.I_PSRAWrr, ins.I_PSRADrr)),
):
    for _letter, _op in zip(_letters, _ops, strict=True):
        _element = _ELEMENTS[_letter]
        for _bits, _prefix, _feature in ((128, "sse2", _SSE2), (256, "avx2", _AVX2)):
            _data = _vector(_element, _bits)
            _add(
                f"{_prefix}.{_kind}.{_letter}",
                SimdKind.SHIFT,
                _op,
                _bits,
                _feature,
                _data,
                _data,
                _vector(_element, 128),
            )
            _add(
                f"{_prefix}.{_kind}i.{_letter}",
                SimdKind.SHIFT_IMMEDIATE,
                _op,
                _bits,
                _feature,
                _data,
                _data,
                _I32,
            )
# Variable blends of floating-point lanes; `pblendvb` is in
# TARGET_INSTRUCTIONS.
for _precision, _op in (("ps", ins.I_BLENDVPSrr0), ("pd", ins.I_BLENDVPDrr0)):
    for _bits, _name, _feature in (
        (128, f"sse41.blendv{_precision}", _SSE41),
        (256, f"avx.blendv.{_precision}.256", _AVX),
    ):
        _data = _vector(_FLOATS[_precision], _bits)
        _add(_name, SimdKind.BLEND, _op, _bits, _feature, _data, _data, _data, _data)
# Bit tests into flags.
for _test, _condition in (
    ("testz", CCODE.EQUAL),
    ("testc", CCODE.BELOW),
    ("testnzc", CCODE.ABOVE),
):
    for _bits, _name, _feature in (
        (128, f"sse41.p{_test}", _SSE41),
        (256, f"avx.p{_test}.256", _AVX),
    ):
        _data = _vector(_I64, _bits)
        _add(
            _name,
            SimdKind.TEST,
            ins.I_PTESTrr,
            _bits,
            _feature,
            _I32,
            _data,
            _data,
            condition=_condition,
        )
    for _precision, _op in (("ps", ins.I_VTESTPSrr), ("pd", ins.I_VTESTPDrr)):
        for _bits, _suffix in ((128, ""), (256, ".256")):
            _data = _vector(_FLOATS[_precision], _bits)
            _add(
                f"avx.v{_test}.{_precision}{_suffix}",
                SimdKind.TEST,
                _op,
                _bits,
                _AVX,
                _I32,
                _data,
                _data,
                condition=_condition,
            )


def _zmm(name: str, narrower: str, feature: tuple[X86Feature, str]) -> None:
    """The 512-bit intrinsic `name` of the instruction of the 256-bit
    `narrower`, with twice its lanes: one that works within 128-bit lanes."""
    half = SIMD_INTRINSICS[f"llvm.x86.{narrower}"]
    assert half.kind is SimdKind.BINARY and half.bits == 256
    SIMD_INTRINSICS[f"llvm.x86.{name}"] = SimdIntrinsic(
        half.kind,
        half.op,
        512,
        feature[0],
        feature[1],
        _double(half.result),
        tuple(_double(argument) for argument in half.arguments),
        narrower=f"llvm.x86.{narrower}",
    )


def _double(typ: Type) -> VectorType:
    assert isinstance(typ, VectorType)
    return VectorType(typ.element_type, typ.num_elements * 2)


# The AVX-512 forms of those that work within 128-bit lanes: bytes and
# words need BW.
for _stem in ("packsswb", "packssdw", "packuswb", "packusdw"):
    _zmm(f"avx512.{_stem}.512", f"avx2.{_stem}", _AVX512BW)
_zmm("avx512.pshuf.b.512", "avx2.pshuf.b", _AVX512BW)
_zmm("avx512.pmaddubs.w.512", "avx2.pmadd.ub.sw", _AVX512BW)
_zmm("avx512.psad.bw.512", "avx2.psad.bw", _AVX512BW)
_zmm("avx512.pmul.hr.sw.512", "avx2.pmul.hr.sw", _AVX512BW)
_zmm("avx512.pavg.b.512", "avx2.pavg.b", _AVX512BW)
_zmm("avx512.pavg.w.512", "avx2.pavg.w", _AVX512BW)
for _kind in ("psllv", "psrlv"):
    for _letter in "dq":
        _zmm(f"avx512.{_kind}.{_letter}.512", f"avx2.{_kind}.{_letter}.256", _AVX512F)
_zmm("avx512.psrav.d.512", "avx2.psrav.d.256", _AVX512F)
for _precision in ("ps", "pd"):
    _zmm(
        f"avx512.vpermilvar.{_precision}.512",
        f"avx.vpermilvar.{_precision}.256",
        _AVX512F,
    )
