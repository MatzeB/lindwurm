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
- `PERMUTE`: VPERMD, VPERMPS and AVX-512's of other lanes, which take the
  indices (the intrinsic's second argument) first.
- `TWO_TABLES`: VPERMT2B to VPERMT2PD, lanes of two vectors by the indices
  between them, or VPERMI2*, which overwrites the indices instead of the
  first vector.
- `DIRECT`: the instruction `op` itself on the arguments in their order:
  VFMADDSUB213, VDPBF16PS, VCVTNE2PS2BF16, VPMADD52LUQ, VPMULTISHIFTQB,
  VPCONFLICTD.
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
- `ROUNDED`: the instruction of the arguments before the last, an i32 that
  is 4 for the current rounding mode, or 8 or more for a form that
  suppresses exceptions and, where the instruction rounds, rounds as given.
- `MASKED_EVEX`: an operation of some sources and maybe an immediate, under
  a write mask with a pass-through, or none for a mask of all lanes.
- `CLASSIFY`: VFPCLASSPS/PD, an integer of one bit for each lane.
- `TEST`: PTEST and VTESTPS/PD, an i32 that is a condition of their flags:
  ZF for `testz`, CF for `testc`, neither for `testnzc`.

Clang 23 still emits all of these as target intrinsics; those it turns into
generic IR (constant shifts, `pmulh`, the blends of constant selectors) are
selected as such.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from enum import Enum, auto

from llvm_ir.types import (
    IntegerType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
)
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
    SCALAR_UNARY = auto()
    BINARY_IMMEDIATE = auto()
    ROUNDED = auto()
    MASKED_EVEX = auto()
    DIRECT = auto()
    TWO_TABLES = auto()
    CLASSIFY = auto()


@dataclass(slots=True, frozen=True)
class EvexForms:
    """The forms of an EVEX instruction: `plain`, under a write mask that
    keeps the pass-through (`merge`) or zeroes (`zero`), with suppressed
    exceptions or a rounding (`sae`), and with its last source in memory."""

    plain: MIOperationName
    merge: MIOperationName | None
    zero: MIOperationName | None
    sae: MIOperationName | None
    sae_merge: MIOperationName | None
    sae_zero: MIOperationName | None
    memory: MIOperationName | None
    merge_memory: MIOperationName | None
    zero_memory: MIOperationName | None


@dataclass(slots=True, frozen=True)
class SimdIntrinsic:
    """An intrinsic of `kind`: `op` is the 128-bit instruction, the YMM
    form of which selection takes for `bits` 256 (VPERMD and VPERMPS are
    their 256-bit instructions) and its ZMM form for `bits` 512;
    `condition` is a `TEST`'s. `narrower` names the intrinsic of half the
    width that does on each half what this one does on the whole, for one
    that works within 128-bit lanes. `vnni_vex` is the short VNNI form
    selected with AVX-VNNI. `legacy_arguments` gives a same-width spelling
    of the operands accepted at the register boundary. `evex` has the
    forms of a `MASKED_EVEX`."""

    kind: SimdKind
    op: MIOperationName
    bits: int
    feature: X86Feature
    spelling: str
    result: Type
    arguments: tuple[Type, ...]
    condition: CCODE | None = None
    narrower: str | None = None
    vnni_vex: MIOperationName | None = None
    legacy_arguments: tuple[Type, ...] = ()
    evex: EvexForms | None = None


_I8 = IntegerType(8)
_I16 = IntegerType(16)
_I32 = IntegerType(32)
_I64 = IntegerType(64)
_ELEMENTS = {"b": _I8, "w": _I16, "d": _I32, "q": _I64}
_FLOATS = {"ps": typ_float, "pd": typ_double, "ph": typ_half}
_SSE2 = (X86Feature.FeatureSSE2, "sse2")
_SSE3 = (X86Feature.FeatureSSE3, "sse3")
_SSSE3 = (X86Feature.FeatureSSSE3, "ssse3")
_SSE41 = (X86Feature.FeatureSSE41, "sse4.1")
_AVX = (X86Feature.FeatureAVX, "avx")
_AVX2 = (X86Feature.FeatureAVX2, "avx2")
_AVX512F = (X86Feature.FeatureAVX512, "avx512f")
_FP16 = (X86Feature.FeatureFP16, "avx512fp16")
_FP16_VL = (X86Feature.FeatureFP16 | X86Feature.FeatureVLX, "avx512fp16 and avx512vl")
_F16C = (X86Feature.FeatureF16C, "f16c")
_AVX512BW = (X86Feature.FeatureBWI, "avx512bw")
_VBMI = (X86Feature.FeatureVBMI, "avx512vbmi")
_IFMA = (X86Feature.FeatureIFMA, "avx512ifma")
_SSE = (X86Feature.FeatureSSE1, "sse")
_FLOAT4 = VectorType(typ_float, 4)
_DOUBLE2 = VectorType(typ_double, 2)


def _vector(element: Type, bits: int) -> VectorType:
    width = (
        element.bits
        if isinstance(element, IntegerType)
        else {typ_float: 32, typ_double: 64, typ_half: 16}[element]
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
    vnni_vex: MIOperationName | None = None,
    legacy_arguments: tuple[Type, ...] = (),
    evex: EvexForms | None = None,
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
        vnni_vex,
        legacy_arguments,
        evex,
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
    narrower="sse2.cvtps2dq",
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
        narrower="vcvtph2ps.128" if _bits == 256 else None,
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


# Approximate reciprocals and reciprocal square roots of float lanes.
for _stem, _op, _wide in (
    ("rcp", ins.I_RCPPSr, ins.I_VRCPPSYr),
    ("rsqrt", ins.I_RSQRTPSr, ins.I_VRSQRTPSYr),
):
    _add(f"sse.{_stem}.ps", SimdKind.CONVERT, _op, 128, _SSE, _FLOAT4, _FLOAT4)
    _add(
        f"avx.{_stem}.ps.256",
        SimdKind.CONVERT,
        _wide,
        256,
        _AVX,
        VectorType(typ_float, 8),
        VectorType(typ_float, 8),
    )
# Their scalar forms: lane 0 of the result, the others of the operand.
for _stem, _op in (("rcp", ins.I_RCPSSr_Int), ("rsqrt", ins.I_RSQRTSSr_Int)):
    _add(f"sse.{_stem}.ss", SimdKind.SCALAR_UNARY, _op, 128, _SSE, _FLOAT4, _FLOAT4)
# Lane conversions in the current rounding mode or truncating, the x86
# indefinite integer on overflow.
for _name, _op, _bits, _feature, _result, _source in (
    ("sse2.cvtpd2dq", ins.I_CVTPD2DQrr, 128, _SSE2, VectorType(_I32, 4), _DOUBLE2),
    ("sse2.cvttpd2dq", ins.I_CVTTPD2DQrr, 128, _SSE2, VectorType(_I32, 4), _DOUBLE2),
    ("sse2.cvttps2dq", ins.I_CVTTPS2DQrr, 128, _SSE2, VectorType(_I32, 4), _FLOAT4),
    ("sse2.cvtpd2ps", ins.I_CVTPD2PSrr, 128, _SSE2, _FLOAT4, _DOUBLE2),
    (
        "avx.cvt.pd2dq.256",
        ins.I_VCVTPD2DQYrr,
        256,
        _AVX,
        VectorType(_I32, 4),
        VectorType(typ_double, 4),
    ),
    (
        "avx.cvt.pd2.ps.256",
        ins.I_VCVTPD2PSYrr,
        256,
        _AVX,
        _FLOAT4,
        VectorType(typ_double, 4),
    ),
    (
        "sse41.phminposuw",
        ins.I_PHMINPOSUWrr,
        128,
        _SSE41,
        VectorType(_I16, 8),
        VectorType(_I16, 8),
    ),
):
    _add(_name, SimdKind.CONVERT, _op, _bits, _feature, _result, _source)
# Lane 0 to a general-purpose register.
for _family, _feature, _source, _precision in (
    ("sse", _SSE, _FLOAT4, "SS"),
    ("sse2", _SSE2, _DOUBLE2, "SD"),
):
    _p = _precision.lower()
    for _truncate in ("", "t"):
        for _suffix, _result in (("", _I32), ("64", _I64)):
            _add(
                f"{_family}.cvt{_truncate}{_p}2si{_suffix}",
                SimdKind.CONVERT,
                getattr(ins, f"I_CVT{_truncate.upper()}{_precision}2SI{_suffix}rr_Int"),
                128,
                _feature,
                _result,
                _source,
            )
# Lane 0 of two operands, the other lanes of the first.
for _name, _op, _feature, _type, _second in (
    ("sse.max.ss", ins.I_MAXSSrr_Int, _SSE, _FLOAT4, _FLOAT4),
    ("sse.min.ss", ins.I_MINSSrr_Int, _SSE, _FLOAT4, _FLOAT4),
    ("sse2.max.sd", ins.I_MAXSDrr_Int, _SSE2, _DOUBLE2, _DOUBLE2),
    ("sse2.min.sd", ins.I_MINSDrr_Int, _SSE2, _DOUBLE2, _DOUBLE2),
    ("sse2.cvtsd2ss", ins.I_CVTSD2SSrr_Int, _SSE2, _FLOAT4, _DOUBLE2),
):
    _add(_name, SimdKind.BINARY, _op, 128, _feature, _type, _type, _second)
# Subtract in even lanes, add in odd ones.
_binary(
    "sse3.addsub.ps",
    "avx.addsub.ps.256",
    ins.I_ADDSUBPSrr,
    _SSE3,
    _AVX,
    typ_float,
    typ_float,
)
_binary(
    "sse3.addsub.pd",
    "avx.addsub.pd.256",
    ins.I_ADDSUBPDrr,
    _SSE3,
    _AVX,
    typ_double,
    typ_double,
)
# Rounding by an immediate (the round modes of llvm.floor and its kin).
for _p, _op, _wide in (
    ("ps", ins.I_ROUNDPSri, ins.I_VROUNDPSYri),
    ("pd", ins.I_ROUNDPDri, ins.I_VROUNDPDYri),
):
    _element = _FLOATS[_p]
    for _name, _bits, _x, _feature in (
        (f"sse41.round.{_p}", 128, _op, _SSE41),
        (f"avx.round.{_p}.256", 256, _wide, _AVX),
    ):
        _v = _vector(_element, _bits)
        _add(_name, SimdKind.CONVERT_IMMEDIATE, _x, _bits, _feature, _v, _v, _I32)
# a * b - c in the even lanes, a * b + c in the odd ones, rounded once.
for _p, _element in (("ps", typ_float), ("pd", typ_double)):
    for _bits, _width in ((128, ""), (256, "Y")):
        _v = _vector(_element, _bits)
        _add(
            f"fma.vfmaddsub.{_p}" + (".256" if _bits == 256 else ""),
            SimdKind.DIRECT,
            getattr(ins, f"I_VFMADDSUB213{_p.upper()}{_width}r"),
            _bits,
            (X86Feature.FeatureFMA, "fma"),
            _v,
            _v,
            _v,
            _v,
        )
# Two operands and an immediate: scalar rounding, dot products, sums of
# absolute differences, scalar compares (whose immediate is a predicate).
_IMMEDIATE_BINARY = (
    ("sse41.round.ss", ins.I_ROUNDSSri_Int, 128, _SSE41, _FLOAT4, _FLOAT4, _I32, None),
    (
        "sse41.round.sd",
        ins.I_ROUNDSDri_Int,
        128,
        _SSE41,
        _DOUBLE2,
        _DOUBLE2,
        _I32,
        None,
    ),
    ("sse41.dpps", ins.I_DPPSrri, 128, _SSE41, _FLOAT4, _FLOAT4, _I8, None),
    ("sse41.dppd", ins.I_DPPDrri, 128, _SSE41, _DOUBLE2, _DOUBLE2, _I8, None),
    (
        "avx.dp.ps.256",
        ins.I_DPPSrri,
        256,
        _AVX,
        VectorType(typ_float, 8),
        VectorType(typ_float, 8),
        _I8,
        "sse41.dpps",
    ),
    (
        "sse41.mpsadbw",
        ins.I_MPSADBWrri,
        128,
        _SSE41,
        VectorType(_I16, 8),
        VectorType(_I8, 16),
        _I8,
        None,
    ),
    (
        "avx2.mpsadbw",
        ins.I_MPSADBWrri,
        256,
        _AVX2,
        VectorType(_I16, 16),
        VectorType(_I8, 32),
        _I8,
        "sse41.mpsadbw",
    ),
    ("sse.cmp.ss", ins.I_CMPSSrri_Int, 128, _SSE, _FLOAT4, _FLOAT4, _I8, None),
    ("sse2.cmp.sd", ins.I_CMPSDrri_Int, 128, _SSE2, _DOUBLE2, _DOUBLE2, _I8, None),
)
for (
    _name,
    _op,
    _bits,
    _feature,
    _result,
    _source,
    _immediate,
    _narrower,
) in _IMMEDIATE_BINARY:
    _add(
        _name,
        SimdKind.BINARY_IMMEDIATE,
        _op,
        _bits,
        _feature,
        _result,
        _source,
        _source,
        _immediate,
        narrower=_narrower,
    )


# Galois field products and affine transforms of bytes, eight to a qword.
for _bits, _wide in (
    (128, X86Feature.FeatureGFNI),
    (256, X86Feature.FeatureGFNI | X86Feature.FeatureAVX),
    (512, X86Feature.FeatureGFNI | X86Feature.FeatureAVX512),
):
    _spelling = {128: "gfni", 256: "gfni and avx", 512: "gfni and avx512f"}[_bits]
    _v = _vector(_I8, _bits)
    for _stem, _op, _immediate in (
        ("vgf2p8mulb", ins.I_GF2P8MULBrr, ()),
        ("vgf2p8affineqb", ins.I_GF2P8AFFINEQBrri, (_I8,)),
        ("vgf2p8affineinvqb", ins.I_GF2P8AFFINEINVQBrri, (_I8,)),
    ):
        _add(
            f"{_stem}.{_bits}",
            SimdKind.BINARY_IMMEDIATE if _immediate else SimdKind.BINARY,
            _op,
            _bits,
            (_wide, _spelling),
            _v,
            _v,
            _v,
            *_immediate,
            narrower=None if _bits == 128 else f"{_stem}.{_bits // 2}",
        )


# The masked AVX-512 lane conversions, all lanes of whose result come from
# the lanes of the source under the same bit of the mask:
# x86/isel/masked_conversions.py brings them to all lanes in the current
# rounding mode, `(source, passthru, -1[, 4])`, which these select. The
# 512-bit forms take a rounding: `ROUNDS` lists those of integer results,
# which round down, up or toward zero (9 to 11) by `llvm.floor` and its kin
# first; the others take 4 or 8 alone.
MASKED_CONVERSIONS_ROUND: set[str] = {"llvm.x86.avx512.mask.cvtps2dq.512"}
_AVX512VL = (X86Feature.FeatureVLX, "avx512vl")
_AVX512DQ = (X86Feature.FeatureDQI, "avx512dq")
_WIDTHS = {128: "Z128", 256: "Z256", 512: "Z"}


def _masked(
    name: str,
    op: str,
    bits: int,
    source: VectorType,
    result: VectorType,
    *,
    dq: bool = False,
    rounds: bool = False,
    prefix: str = "avx512.mask.",
    narrower: str | None = None,
) -> None:
    lanes = source.num_elements
    mask = IntegerType(max(8, lanes))
    feature = _AVX512DQ if dq else _AVX512VL if bits < 512 else _AVX512F
    tail = (_I32,) if bits == 512 else ()
    full = f"{prefix}{name}"
    _add(
        full,
        SimdKind.CONVERT,
        getattr(ins, f"I_{op}"),
        bits,
        feature,
        result,
        source,
        result,
        mask,
        *tail,
        narrower=narrower,
    )
    if rounds:
        MASKED_CONVERSIONS_ROUND.add(f"llvm.x86.{full}")


for _bits in (128, 256, 512):
    _w = _WIDTHS[_bits]
    _floats = _vector(typ_float, _bits)
    _doubles = _vector(typ_double, _bits)
    _suffix = f".{_bits}"
    for _t in ("", "t"):
        _T = _t.upper()
        # float to u32 lanes, double to i64 and u64 lanes, of one width.
        _masked(
            f"cvt{_t}ps2udq{_suffix}",
            f"VCVT{_T}PS2UDQ{_w}rr",
            _bits,
            _floats,
            _vector(_I32, _bits),
            rounds=not _t,
        )
        for _u in ("", "u"):
            _masked(
                f"cvt{_t}pd2{_u}qq{_suffix}",
                f"VCVT{_T}PD2{_u.upper()}QQ{_w}rr",
                _bits,
                _doubles,
                _vector(_I64, _bits),
                dq=True,
                rounds=not _t,
            )
        if _bits >= 256:
            # Half as many float lanes to i64 and u64, double to u32.
            _half = _vector(typ_float, _bits // 2)
            for _u in ("", "u"):
                _masked(
                    f"cvt{_t}ps2{_u}qq{_suffix}",
                    f"VCVT{_T}PS2{_u.upper()}QQ{_w}rr",
                    _bits,
                    _half,
                    _vector(_I64, _bits),
                    dq=True,
                    rounds=not _t,
                )
            _masked(
                f"cvt{_t}pd2udq{_suffix}",
                f"VCVT{_T}PD2UDQ{_w}rr",
                _bits,
                _doubles,
                VectorType(_I32, _doubles.num_elements),
                rounds=not _t,
            )
    # Approximate reciprocals and reciprocal square roots, 14 bits exact.
    for _stem in ("rcp14", "rsqrt14"):
        for _p, _vector_type in (("ps", _floats), ("pd", _doubles)):
            if _bits == 512:
                continue
            _masked(
                f"{_stem}.{_p}{_suffix}",
                f"V{_stem.upper()}{_p.upper()}{_w}r",
                _bits,
                _vector_type,
                _vector_type,
                prefix="avx512.",
            )
for _stem in ("rcp14", "rsqrt14"):
    for _p, _element in (("ps", typ_float), ("pd", typ_double)):
        _v = _vector(_element, 512)
        _add(
            f"avx512.{_stem}.{_p}.512",
            SimdKind.CONVERT,
            getattr(ins, f"I_V{_stem.upper()}{_p.upper()}Zr"),
            512,
            _AVX512F,
            _v,
            _v,
            _v,
            IntegerType(max(8, _v.num_elements)),
        )
# The 512-bit conversions of the SSE2 and AVX ones.
_masked(
    "cvttps2dq.512",
    "VCVTTPS2DQZrr",
    512,
    VectorType(typ_float, 16),
    VectorType(_I32, 16),
    narrower="avx.cvtt.ps2dq.256",
)
for _t in ("", "t"):
    _masked(
        f"cvt{_t}pd2dq.512",
        f"VCVT{_t.upper()}PD2DQZrr",
        512,
        VectorType(typ_double, 8),
        VectorType(_I32, 8),
        rounds=not _t,
        narrower=f"avx.cvt{_t}.pd2dq.256",
    )
_masked(
    "cvtpd2ps.512",
    "VCVTPD2PSZrr",
    512,
    VectorType(typ_double, 8),
    VectorType(typ_float, 8),
    narrower="avx.cvt.pd2.ps.256",
)
_masked(
    "cvtps2pd.512",
    "VCVTPS2PDZrr",
    512,
    VectorType(typ_float, 8),
    VectorType(typ_double, 8),
)


# Truncations, also with signed or unsigned saturation. The lanes of a
# 128-bit result above those of the source are zero, whatever the mask.
for _kind in ("", "s", "us"):
    for _from, _to in ("qb", "qw", "qd", "db", "dw", "wb"):
        for _bits in (128, 256, 512):
            _source = _vector(_ELEMENTS[_from], _bits)
            _lanes = _source.num_elements
            _narrow = _ELEMENTS[_to]
            _result = VectorType(_narrow, max(_lanes, 128 // _narrow.bits))
            _feature, _spelling = (
                _AVX512BW if _from == "w" else (X86Feature.FeatureAVX512, "avx512f")
            )
            if _bits < 512:
                _feature |= X86Feature.FeatureVLX
                _spelling += " and avx512vl"
            _add(
                f"avx512.mask.pmov{_kind}.{_from}{_to}.{_bits}",
                SimdKind.CONVERT,
                getattr(
                    ins,
                    f"I_VPMOV{_kind.upper()}{_from.upper()}{_to.upper()}"
                    f"{_WIDTHS[_bits]}rr",
                ),
                _bits,
                (_feature, _spelling),
                _result,
                _source,
                _result,
                IntegerType(max(8, _lanes)),
            )


def _half_vector(typ: Type) -> Type:
    assert isinstance(typ, VectorType)
    return VectorType(typ.element_type, typ.num_elements // 2)


# Each masked conversion splits into the one of half its width on the
# halves of its source and pass-through, where there is one
# (x86/isel/wide_intrinsics.py).
for _name, _intrinsic in list(SIMD_INTRINSICS.items()):
    if not _name.startswith("llvm.x86.avx512.") or _intrinsic.narrower is not None:
        continue
    if _intrinsic.kind is not SimdKind.CONVERT or len(_intrinsic.arguments) < 3:
        continue
    _candidate = SIMD_INTRINSICS.get(
        _name.replace(".512", ".256")
        if _intrinsic.bits == 512
        else _name.replace(".256", ".128")
    )
    if (
        _candidate is not None
        and _candidate.result == _half_vector(_intrinsic.result)
        and _candidate.arguments[:2]
        == (
            _half_vector(_intrinsic.arguments[0]),
            _half_vector(_intrinsic.arguments[1]),
        )
    ):
        SIMD_INTRINSICS[_name] = replace(
            _intrinsic,
            narrower=_name.replace(".512", ".256").replace(".256", ".128")
            if _intrinsic.bits == 256
            else _name.replace(".512", ".256"),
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
# second operand: AVX-512's, bytes with VBMI, the dwords of 256 bits being
# AVX2's above. The same from two vectors, the first and the third operand.
_EVEX_WIDTHS = ((128, "Z128"), (256, "Z256"), (512, "Z"))


def _evex_feature(feature: tuple[X86Feature, str], bits: int) -> tuple[X86Feature, str]:
    """`feature`, and VL below 512 bits."""
    if bits == 512:
        return feature
    return feature[0] | X86Feature.FeatureVLX, f"{feature[1]} and avx512vl"


for _bits, _width in _EVEX_WIDTHS:
    for _one, _two, _stem, _element, _index, _feature in (
        ("qi", "qi", "B", _I8, _I8, _VBMI),
        ("hi", "hi", "W", _I16, _I16, _AVX512BW),
        ("si", "d", "D", _I32, _I32, _AVX512F),
        ("sf", "ps", "PS", typ_float, _I32, _AVX512F),
        ("di", "q", "Q", _I64, _I64, _AVX512F),
        ("df", "pd", "PD", typ_double, _I64, _AVX512F),
    ):
        _data, _indices = _vector(_element, _bits), _vector(_index, _bits)
        _needed = _evex_feature(_feature, _bits)
        _add(
            f"avx512.vpermi2var.{_two}.{_bits}",
            SimdKind.TWO_TABLES,
            getattr(ins, f"I_VPERMT2{_stem}{_width}rr"),
            _bits,
            _needed,
            _data,
            _data,
            _indices,
            _data,
        )
        if (
            _stem in ("B", "W")
            or _bits == 512
            or (_bits == 256 and _stem in ("Q", "PD"))
        ):
            _add(
                f"avx512.permvar.{_one}.{_bits}",
                SimdKind.PERMUTE,
                getattr(ins, f"I_VPERM{_stem}{_width}rr"),
                _bits,
                _needed,
                _data,
                _data,
                _indices,
            )
# BF16: `float` lanes to `bfloat` ones, of one vector and of two, the
# second's in the lower half, and sums of products of pairs of them.
for _bits, _width in _EVEX_WIDTHS:
    _needed = _evex_feature((X86Feature.FeatureBF16, "avx512bf16"), _bits)
    _floats, _bfloats = _vector(typ_float, _bits), VectorType(typ_bfloat, _bits // 16)
    for _name, _widths in (
        # Either spelling of 256 bits; the masked one of 128
        # (x86/isel/masked_conversions.py) becomes the first.
        (f"vcvtneps2bf16{_bits}", (128, 256)),
        (f"avx512bf16.cvtneps2bf16.{_bits}", (256, 512)),
    ):
        if _bits in _widths:
            _add(
                _name,
                SimdKind.CONVERT,
                getattr(ins, f"I_VCVTNEPS2BF16{_width}rr"),
                _bits,
                _needed,
                VectorType(typ_bfloat, max(8, _bits // 32)),
                _floats,
            )
    _add(
        f"avx512bf16.cvtne2ps2bf16.{_bits}",
        SimdKind.DIRECT,
        getattr(ins, f"I_VCVTNE2PS2BF16{_width}rr"),
        _bits,
        _needed,
        _bfloats,
        _floats,
        _floats,
    )
    _add(
        f"avx512bf16.dpbf16ps.{_bits}",
        SimdKind.DIRECT,
        getattr(ins, f"I_VDPBF16PS{_width}r"),
        _bits,
        _needed,
        _floats,
        _floats,
        _bfloats,
        _bfloats,
    )
# Bytes of each qword of the second operand from the bit offsets the first
# gives: `vpmultishiftqb`, which needs VBMI. The EVEX instruction of 128
# bits, whose ZMM form selection takes.
_add(
    "avx512.pmultishift.qb.512",
    SimdKind.BINARY,
    ins.I_VPMULTISHIFTQBZ128rr,
    512,
    _VBMI,
    _vector(_I8, 512),
    _vector(_I8, 512),
    _vector(_I8, 512),
)
for _bits in (128, 256):
    _v = _vector(_I8, _bits)
    _add(
        f"avx512.pmultishift.qb.{_bits}",
        SimdKind.DIRECT,
        getattr(ins, f"I_VPMULTISHIFTQB{_WIDTHS[_bits]}rr"),
        _bits,
        _evex_feature(_VBMI, _bits),
        _v,
        _v,
        _v,
    )
for _bits in (128, 256, 512):
    _w = _WIDTHS[_bits]
    # The low or high half of 52-bit products added to the first operand.
    _v = _vector(_I64, _bits)
    for _half_name in "lh":
        _add(
            f"avx512.vpmadd52{_half_name}.uq.{_bits}",
            SimdKind.DIRECT,
            getattr(ins, f"I_VPMADD52{_half_name.upper()}UQ{_w}r"),
            _bits,
            _evex_feature(_IFMA, _bits),
            _v,
            _v,
            _v,
            _v,
        )
    # For each lane, which of those below it hold the same value.
    for _letter in "dq":
        _v = _vector(_ELEMENTS[_letter], _bits)
        _add(
            f"avx512.conflict.{_letter}.{_bits}",
            SimdKind.DIRECT,
            getattr(ins, f"I_VPCONFLICT{_letter.upper()}{_w}rr"),
            _bits,
            _evex_feature((X86Feature.FeatureCDI, "avx512cd"), _bits),
            _v,
            _v,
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
# EVEX packed shifts with a common count, either in an XMM register or
# an immediate. Qword arithmetic right shift has no VEX form.
for _kind, _forms in (
    ("psll", (ins.I_VPSLLWZrr, ins.I_VPSLLDZrr, ins.I_VPSLLQZrr)),
    ("psrl", (ins.I_VPSRLWZrr, ins.I_VPSRLDZrr, ins.I_VPSRLQZrr)),
    ("psra", (ins.I_VPSRAWZrr, ins.I_VPSRADZrr, ins.I_VPSRAQZrr)),
):
    for _letter, _op in zip("wdq", _forms, strict=True):
        _element = _ELEMENTS[_letter]
        _data = _vector(_element, 512)
        _feature = _AVX512BW if _letter == "w" else _AVX512F
        for _immediate in (False, True):
            _add(
                f"avx512.{_kind}{'i' if _immediate else ''}.{_letter}.512",
                SimdKind.SHIFT_IMMEDIATE if _immediate else SimdKind.SHIFT,
                _op,
                512,
                _feature,
                _data,
                _data,
                _I32 if _immediate else _vector(_element, 128),
            )

for _name, _op in (
    ("max.ps", ins.I_VMAXPSZrr),
    ("max.pd", ins.I_VMAXPDZrr),
    ("min.ps", ins.I_VMINPSZrr),
    ("min.pd", ins.I_VMINPDZrr),
    ("max.ph", ins.I_VMAXPHZrr),
    ("min.ph", ins.I_VMINPHZrr),
):
    _data = _vector(_FLOATS[_name[-2:]], 512)
    _family, _feature = (
        ("avx512fp16", _FP16) if _name.endswith("ph") else ("avx512", _AVX512F)
    )
    _add(
        f"{_family}.{_name}.512",
        SimdKind.ROUNDED,
        _op,
        512,
        _feature,
        _data,
        _data,
        _data,
        _I32,
    )


for _name, _bits, _op in (
    ("max", 128, ins.I_VMAXPHZ128rr),
    ("max", 256, ins.I_VMAXPHZ256rr),
    ("min", 128, ins.I_VMINPHZ128rr),
    ("min", 256, ins.I_VMINPHZ256rr),
):
    _data = _vector(typ_half, _bits)
    _add(
        f"avx512fp16.{_name}.ph.{_bits}",
        SimdKind.DIRECT,
        _op,
        _bits,
        _FP16_VL,
        _data,
        _data,
        _data,
    )


def _rounded(
    name: str, op: str, *operands: Type, feature: tuple[X86Feature, str]
) -> None:
    """A 512-bit instruction of `operands` and a rounding."""
    _add(
        name,
        SimdKind.ROUNDED,
        getattr(ins, f"I_{op}"),
        512,
        feature,
        operands[0],
        *operands,
        _I32,
    )


# Arithmetic with a rounding of its own; that in the current mode is generic
# IR.
for _p, _family, _feature in (
    ("ps", "avx512", _AVX512F),
    ("pd", "avx512", _AVX512F),
    ("ph", "avx512fp16", _FP16),
):
    _v = _vector(_FLOATS[_p], 512)
    for _name in ("add", "sub", "mul", "div"):
        _rounded(
            f"{_family}.{_name}.{_p}.512",
            f"V{_name.upper()}{_p.upper()}Zrr",
            _v,
            _v,
            feature=_feature,
        )
    _rounded(f"{_family}.sqrt.{_p}.512", f"VSQRT{_p.upper()}Zr", _v, feature=_feature)
    for _name in ("vfmadd", "vfmaddsub"):
        _rounded(
            f"{_family}.{_name}.{_p}.512",
            f"{_name.upper()}213{_p.upper()}Zr",
            _v,
            _v,
            _v,
            feature=_feature,
        )
for _from, _p, _lanes, _feature in (
    ("d", "ps", 16, _AVX512F),
    ("q", "ps", 8, _AVX512DQ),
    ("q", "pd", 8, _AVX512DQ),
    ("w", "ph", 32, _FP16),
    ("d", "ph", 16, _FP16),
    ("q", "ph", 8, _FP16),
):
    _integer = _ELEMENTS[_from]
    _integers = VectorType(_integer, _lanes)
    _converted = VectorType(_FLOATS[_p], _lanes)
    _source_name = {"w": "W", "d": "DQ", "q": "QQ"}[_from]
    _float_name = {"ps": "f32", "pd": "f64", "ph": "f16"}[_p]
    for _kind, _u in (("sitofp", ""), ("uitofp", "U")):
        _add(
            f"avx512.{_kind}.round.v{_lanes}{_float_name}.v{_lanes}i{_integer.bits}",
            SimdKind.ROUNDED,
            getattr(ins, f"I_VCVT{_u}{_source_name}2{_p.upper()}Zrr"),
            512,
            _feature,
            _converted,
            _integers,
            _I32,
        )


def _evex_forms(
    stem: str, operands: str, *, zeroes: bool = False, scalar: bool = False
) -> EvexForms:
    """The forms of the EVEX instruction `stem` on registers, whose plain one
    is `stem` and `operands`: `_evex_forms("VRNDSCALEPSZ", "rri")` has
    VRNDSCALEPSZrri, VRNDSCALEPSZrrik and the others there are. With
    `zeroes`, lanes the mask leaves out are zero whatever the pass-through."""

    suffix = "_Int" if scalar else ""
    memory = {"r": "m", "rr": "rm", "rri": "rmi"}[operands]
    if operands == "ri":
        memory = "mi"
    plain = _form(stem + operands + suffix)
    assert plain is not None
    zero = _form(f"{stem}{operands}kz{suffix}")
    sae_zero = _form(f"{stem}{operands}bkz{suffix}")
    return EvexForms(
        plain,
        zero if zeroes else _form(f"{stem}{operands}k{suffix}"),
        zero,
        _form(f"{stem}{operands}b{suffix}"),
        sae_zero if zeroes else _form(f"{stem}{operands}bk{suffix}"),
        sae_zero,
        None if scalar else _form(stem + memory),
        None if scalar else _form(f"{stem}{memory}{'kz' if zeroes else 'k'}"),
        None if scalar else _form(f"{stem}{memory}kz"),
    )


def _form(name: str) -> MIOperationName | None:
    return getattr(ins, f"I_{name}", None)


# Operations under a write mask, `(sources..., [immediate], pass-through,
# mask[, rounding])`: the stem, the operands of the plain register form, the
# lanes of sources and result, whether there is a rounding at 512 bits, the
# feature, and the widths.
_ALL = (128, 256, 512)
for _name, _stem, _operands, _type, _result, _rounding, _feature, _widths in (
    ("rndscale.ps", "VRNDSCALEPS", "rri", typ_float, typ_float, True, _AVX512F, _ALL),
    ("rndscale.pd", "VRNDSCALEPD", "rri", typ_double, typ_double, True, _AVX512F, _ALL),
    ("rndscale.ph", "VRNDSCALEPH", "rri", typ_half, typ_half, True, _FP16, (512,)),
    ("getexp.ps", "VGETEXPPS", "r", typ_float, typ_float, True, _AVX512F, _ALL),
    ("getexp.pd", "VGETEXPPD", "r", typ_double, typ_double, True, _AVX512F, _ALL),
    ("getmant.ps", "VGETMANTPS", "rri", typ_float, typ_float, True, _AVX512F, _ALL),
    ("getmant.pd", "VGETMANTPD", "rri", typ_double, typ_double, True, _AVX512F, _ALL),
    ("reduce.ps", "VREDUCEPS", "rri", typ_float, typ_float, True, _AVX512DQ, _ALL),
    ("reduce.pd", "VREDUCEPD", "rri", typ_double, typ_double, True, _AVX512DQ, _ALL),
    ("range.ps", "VRANGEPS", "rri", typ_float, typ_float, True, _AVX512DQ, _ALL),
    ("range.pd", "VRANGEPD", "rri", typ_double, typ_double, True, _AVX512DQ, _ALL),
    ("scalef.ps", "VSCALEFPS", "rr", typ_float, typ_float, True, _AVX512F, _ALL),
    ("scalef.pd", "VSCALEFPD", "rr", typ_double, typ_double, True, _AVX512F, _ALL),
    ("scalef.ph", "VSCALEFPH", "rr", typ_half, typ_half, True, _FP16, (512,)),
    ("vcvtps2ph", "VCVTPS2PH", "rr", typ_float, _I16, False, _AVX512F, _ALL),
    ("pmovs.db", "VPMOVSDB", "rr", _I32, _I8, False, _AVX512F, (512,)),
    ("vcvtph2psx", "VCVTPH2PSX", "rr", typ_half, typ_float, True, _FP16, (512,)),
    ("vcvtps2phx", "VCVTPS2PHX", "rr", typ_float, typ_half, True, _FP16, (512,)),
    ("rcp.ph", "VRCPPH", "r", typ_half, typ_half, False, _FP16, (512,)),
    ("rsqrt.ph", "VRSQRTPH", "r", typ_half, typ_half, False, _FP16, (512,)),
):
    _family = "avx512fp16" if _feature is _FP16 else "avx512"
    for _bits in _widths:
        _lanes = 16 if _name == "vcvtph2psx" else _vector(_type, _bits).num_elements
        _data = VectorType(_type, _lanes)
        # VCVTPS2PH of four lanes gives eight, the upper ones zero.
        _out = VectorType(_result, max(_lanes, 8) if _name == "vcvtps2ph" else _lanes)
        _add(
            f"{_family}.mask.{_name}.{_bits}",
            SimdKind.MASKED_EVEX,
            getattr(ins, f"I_{_stem}{_WIDTHS[_bits]}{_operands}"),
            _bits,
            _evex_feature(_feature, _bits),
            _out,
            _data,
            *((_data,) if _name[:5] in ("range", "scale") else ()),
            *((_I32,) if _operands == "rri" or _name == "vcvtps2ph" else ()),
            _out,
            IntegerType(max(8, _lanes)),
            *((_I32,) if _rounding and _bits == 512 else ()),
            evex=_evex_forms(f"{_stem}{_WIDTHS[_bits]}", _operands),
        )

# VFIXUPIMM: lanes of the second operand, or of the first, or constants, by
# the class of the second and the table in the third. The first is the
# pass-through of `mask`; `maskz` gives zeros.
for _p, _element, _table in (("ps", typ_float, _I32), ("pd", typ_double, _I64)):
    for _bits in _ALL:
        _data = _vector(_element, _bits)
        for _family in ("mask", "maskz"):
            _add(
                f"avx512.{_family}.fixupimm.{_p}.{_bits}",
                SimdKind.MASKED_EVEX,
                getattr(ins, f"I_VFIXUPIMM{_p.upper()}{_WIDTHS[_bits]}rri"),
                _bits,
                _evex_feature(_AVX512F, _bits),
                _data,
                _data,
                _data,
                _vector(_table, _bits),
                _I32,
                IntegerType(max(8, _data.num_elements)),
                *((_I32,) if _bits == 512 else ()),
                evex=_evex_forms(
                    f"VFIXUPIMM{_p.upper()}{_WIDTHS[_bits]}",
                    "rri",
                    zeroes=_family == "maskz",
                ),
            )
        # The classes of the lanes into a mask register. The intrinsic
        # `avx512.fpclass.*` of `<N x i1>` is a bitcast of this one's
        # integer, which is named as LLVM once did, without the mask it had
        # (x86/isel/masked_conversions.py).
        _add(
            f"avx512.mask.fpclass.{_p}.{_bits}",
            SimdKind.CLASSIFY,
            getattr(ins, f"I_VFPCLASS{_p.upper()}{_WIDTHS[_bits]}ri"),
            _bits,
            _evex_feature(_AVX512DQ, _bits),
            IntegerType(max(8, _data.num_elements)),
            _data,
            _I32,
        )

# Scalar-half min/max carry the upper lanes of the first source.
for _name in ("min", "max"):
    _data = _vector(typ_half, 128)
    _forms = _evex_forms(f"V{_name.upper()}SHZ", "rr", scalar=True)
    _add(
        f"avx512fp16.mask.{_name}.sh.round",
        SimdKind.MASKED_EVEX,
        _forms.plain,
        128,
        _FP16,
        _data,
        _data,
        _data,
        _data,
        _I8,
        _I32,
        evex=_forms,
    )

# Shifts of words by a count in each lane, and of qwords with the sign, the
# upper half of word products, and sums of absolute differences of four bytes
# at offsets the immediate chooses, all of them EVEX alone.
for _bits in _ALL:
    _w = _WIDTHS[_bits]
    for _name, _op, _element, _feature in (
        ("psllv.w", "VPSLLVW", _I16, _AVX512BW),
        ("psrlv.w", "VPSRLVW", _I16, _AVX512BW),
        ("psrav.w", "VPSRAVW", _I16, _AVX512BW),
        ("psrav.q", "VPSRAVQ", _I64, _AVX512F),
        ("pmulh.w", "VPMULHW", _I16, _AVX512BW),
        ("pmulhu.w", "VPMULHUW", _I16, _AVX512BW),
    ):
        if _name.startswith("pmulh") and _bits != 512:
            continue  # SSE2's and AVX2's, in TARGET_INSTRUCTIONS.
        _data = _vector(_element, _bits)
        _add(
            f"avx512.{_name}.{_bits}",
            SimdKind.DIRECT,
            getattr(ins, f"I_{_op}{_w}rr"),
            _bits,
            _evex_feature(_feature, _bits),
            _data,
            _data,
            _data,
            narrower=f"avx512.{_name}.{_bits // 2}"
            if _bits > 128 and not _name.startswith("pmulh")
            else None,
        )
    _add(
        f"avx512.dbpsadbw.{_bits}",
        SimdKind.BINARY_IMMEDIATE,
        getattr(ins, f"I_VDBPSADBW{_w}rri"),
        _bits,
        _evex_feature(_AVX512BW, _bits),
        _vector(_I16, _bits),
        _vector(_I8, _bits),
        _vector(_I8, _bits),
        _I32,
        narrower=f"avx512.dbpsadbw.{_bits // 2}" if _bits > 128 else None,
    )
    if _bits < 512:
        for _immediate in (False, True):
            _data = _vector(_I64, _bits)
            _add(
                f"avx512.psra{'i' if _immediate else ''}.q.{_bits}",
                SimdKind.SHIFT_IMMEDIATE if _immediate else SimdKind.SHIFT,
                getattr(ins, f"I_VPSRAQ{_w}rr"),
                _bits,
                _evex_feature(_AVX512F, _bits),
                _data,
                _data,
                _I32 if _immediate else _vector(_I64, 128),
            )

# LLVM 21 describes both multiplicands as dword vectors. LLVM 23
# describes their byte or word lanes. Both have the same register bits.
for _name, _lane, _vex128, _vex256, _evex128, _evex256, _evex512 in (
    (
        "vpdpbusd",
        _I8,
        ins.I_VPDPBUSDrr,
        ins.I_VPDPBUSDYrr,
        ins.I_VPDPBUSDZ128rr,
        ins.I_VPDPBUSDZ256rr,
        ins.I_VPDPBUSDZrr,
    ),
    (
        "vpdpbusds",
        _I8,
        ins.I_VPDPBUSDSrr,
        ins.I_VPDPBUSDSYrr,
        ins.I_VPDPBUSDSZ128rr,
        ins.I_VPDPBUSDSZ256rr,
        ins.I_VPDPBUSDSZrr,
    ),
    (
        "vpdpwssd",
        _I16,
        ins.I_VPDPWSSDrr,
        ins.I_VPDPWSSDYrr,
        ins.I_VPDPWSSDZ128rr,
        ins.I_VPDPWSSDZ256rr,
        ins.I_VPDPWSSDZrr,
    ),
    (
        "vpdpwssds",
        _I16,
        ins.I_VPDPWSSDSrr,
        ins.I_VPDPWSSDSYrr,
        ins.I_VPDPWSSDSZ128rr,
        ins.I_VPDPWSSDSZ256rr,
        ins.I_VPDPWSSDSZrr,
    ),
):
    for _bits, _evex, _vex in (
        (128, _evex128, _vex128),
        (256, _evex256, _vex256),
        (512, _evex512, None),
    ):
        _feature = X86Feature.FeatureAVX512 | X86Feature.FeatureVNNI
        _spelling = "avx512vnni"
        if _vex is not None:
            _feature |= X86Feature.FeatureVLX
            _spelling = "avxvnni or avx512vnni and avx512vl"
        _data = _vector(_I32, _bits)
        _input = _vector(_lane, _bits)
        _add(
            f"avx512.{_name}.{_bits}",
            SimdKind.DIRECT,
            _evex,
            _bits,
            (_feature, _spelling),
            _data,
            _data,
            _input,
            _input,
            vnni_vex=_vex,
            legacy_arguments=(_data, _data, _data),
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
