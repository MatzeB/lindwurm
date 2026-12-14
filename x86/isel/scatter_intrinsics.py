"""The AVX-512 scatter intrinsics: their shapes and instructions.

`llvm.x86.avx512.mask.scatter.dps.512(base, mask, index, data, scale)` stores
lane `i` of `data` to `base + sext(index[i]) * scale` where lane `i` of the
`<N x i1>` mask is set, lane 0 first: `vscatterdps` under a mask register,
which the instruction clears. The names say the index lanes (`d`, `q`) and
the data lanes (`s`, `d` floating-point, `i`, `q` integers) of 512 bits for
the wider of the two; those below 512 bits are `scattersiv4.df`, dword
indices (`siv`, qword ones are `div`) and data of two `double` (`df`, `sf`,
`di`, `si`). The narrower of index and data has more lanes than are stored
where it fills 128 bits: the low ones count.

The call stays as it is through vector legalization, which gives its graph
pieces that hold the index and the data (`_intrinsic_needs()` in
x86/isel/vector_legalize.py). Its mask becomes integer lanes
(`MaskTarget.mask_argument()`), whose sign bits selection moves to the mask
register.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties, I_BuiltinCall, I_Constant
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    VectorType,
    typ_double,
    typ_float,
    typ_void,
)
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.policy import X86Policy


@dataclass(slots=True, frozen=True)
class ScatterIntrinsic:
    """A scatter of `lanes` lanes: the instruction, the vectors the
    intrinsic takes, and the bits of the wider lanes, which with `lanes` are
    the register's."""

    op: MIOperationName
    lanes: int
    index: VectorType
    data: VectorType
    wide: int

    @property
    def bits(self) -> int:
        return self.lanes * self.wide


MASK_INDEX = 1

_DATA = {
    "s": ("PS", typ_float, 32),
    "i": ("D", IntegerType(32), 32),
    "d": ("PD", typ_double, 64),
    "q": ("Q", IntegerType(64), 64),
}
_SHORT = {"sf": "s", "si": "i", "df": "d", "di": "q"}


def _scatter(index_bits: int, data: str, bits: int) -> ScatterIntrinsic:
    letters, element, data_bits = _DATA[data]
    wide = max(index_bits, data_bits)
    lanes = bits // wide
    packed = "V" if data in "sd" else "VP"
    index_letter = "D" if index_bits == 32 else "Q"
    width = {128: "Z128", 256: "Z256", 512: "Z"}[bits]
    return ScatterIntrinsic(
        getattr(ins, f"I_{packed}SCATTER{index_letter}{letters}{width}mr"),
        lanes,
        VectorType(IntegerType(index_bits), max(lanes, 128 // index_bits)),
        VectorType(element, max(lanes, 128 // data_bits)),
        wide,
    )


def _scatters() -> dict[str, ScatterIntrinsic]:
    prefix = "llvm.x86.avx512.mask.scatter"
    result = {
        f"{prefix}.{letter}p{data}.512": _scatter(index_bits, data, 512)
        for letter, index_bits in (("d", 32), ("q", 64))
        for data in _DATA
    }
    for kind, index_bits in (("siv", 32), ("div", 64)):
        for short, data in _SHORT.items():
            for bits in (128, 256):
                # The lanes of a register of the narrower kind name it.
                count = bits // _DATA[data][2]
                result[f"{prefix}{kind}{count}.{short}"] = _scatter(
                    index_bits, data, bits
                )
    return result


SCATTER_INTRINSICS = _scatters()


def scatter_intrinsic(call: Operation) -> ScatterIntrinsic | None:
    """The shape of `call` if it is a scatter intrinsic, else None."""
    if call.name is not I_BuiltinCall:
        return None
    return SCATTER_INTRINSICS.get(call.props(BuiltinCallProperties).callee_name)


def require_scatters(function: MIFunction, policy: X86Policy) -> None:
    """Check the signatures of the scatter intrinsics, before their masks
    become integers, and refuse those whose features are missing."""
    for block in function:
        for call in block:
            scatter = scatter_intrinsic(call)
            if scatter is None:
                continue
            name = call.props(BuiltinCallProperties).callee_name
            if g.call_properties(call).function_type != FunctionType(
                typ_void,
                (
                    PointerType(0),
                    VectorType(IntegerType(1), scatter.lanes),
                    scatter.index,
                    scatter.data,
                    IntegerType(32),
                ),
                False,
            ):
                raise ValueError(f"Invalid signature for {name}")
            if g.int_constant(g.call_arguments(call)[4]) not in (1, 2, 4, 8):
                raise ValueError(f"{name} needs a constant scale of 1, 2, 4 or 8")
            if X86Feature.FeatureAVX512 not in policy.features:
                raise ValueError(f"{name} requires the avx512f target feature")
            if scatter.bits < 512 and X86Feature.FeatureVLX not in policy.features:
                raise ValueError(f"{name} requires the avx512vl target feature")
            # What moves a vector's sign bits into a mask register
            # (`_zmm_mask_lanes()` in x86/isel/vector_legalize.py).
            mask = g.call_arguments(call)[MASK_INDEX]
            if (
                not g.matches(mask, I_Constant)
                and (X86Feature.FeatureBWI | X86Feature.FeatureDQI)
                not in policy.features
            ):
                raise ValueError(
                    f"{name} under a variable mask requires the avx512bw and "
                    "avx512dq target features"
                )
