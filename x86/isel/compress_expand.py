"""AVX-512 compress and expand: `vpcompress*`/`vcompressp*` and
`vpexpand*`/`vexpandp*` under a mask register as write mask.

Four calls take this form, each with a mask of the data's lanes:

- `llvm.x86.avx512.mask.compress.*(data, passthru, mask)` packs the
  active lanes of `data` towards lane 0 and fills the rest from `passthru`;
- `llvm.x86.avx512.mask.expand.*(data, passthru, mask)` spreads the lanes
  of `data` from lane 0 on over the active lanes, `passthru` elsewhere;
- `llvm.masked.compressstore.*(data, pointer, mask)` stores the active
  lanes of `data` one after another from `pointer`;
- `llvm.masked.expandload.*(pointer, mask, passthru)` loads as many
  consecutive elements as the mask has active lanes into those lanes.

For example `llvm.x86.avx512.mask.compress.v64i8(%a, zeroinitializer, %m)`
is `vpcompressb %zmm0, %zmm0 {%k1} {z}`. Bytes and words need VBMI2, the
others AVX-512F, and those of 128 or 256 bits VL (`compress_expand_legal()`).
Mask lowering gives them an integer mask of the data's lane width
(`X86MaskTarget.mask_argument()` in x86/isel/vector_legalize.py), which
selection moves into a mask register (`_mask_register()` in
x86/isel/_isel_vectors.py); vector legalization keeps them on pieces of
their width. A zero or undefined `passthru` selects the zeroing form.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties, I_BuiltinCall
from llvm_ir.types import PointerType, VectorType
from mir.mifunction import MIFunction
from x86.gen.features import FEATURE_NAMES, X86Feature
from x86.policy import X86Policy

from .vector import element_bits, vector_bits, zmm_registers

_REGISTER_FORMS = {
    "llvm.x86.avx512.mask.compress.": False,
    "llvm.x86.avx512.mask.expand.": True,
}


@dataclass(frozen=True, slots=True)
class CompressExpand:
    """The parts of a compress or expand call: whether it expands, the
    vector it compresses or expands from a register (None for a load), its
    memory (None for one between registers), the pass-through (None for a
    store), the mask and its argument index, and the data's type."""

    expand: bool
    data: Value | None
    pointer: Value | None
    passthru: Value | None
    mask: Value
    mask_index: int
    typ: VectorType


def compress_expand(call: Operation) -> CompressExpand | None:
    """The parts of `call` if it compresses or expands, else None."""
    if call.name is not I_BuiltinCall:
        return None
    name = call.props(BuiltinCallProperties).callee_name
    arguments = g.call_arguments(call)
    if len(arguments) != 3:
        return None
    for prefix, expand in _REGISTER_FORMS.items():
        if name.startswith(prefix):
            data, passthru, mask = arguments
            typ = g.value_type(data)
            if not isinstance(typ, VectorType):
                return None
            return CompressExpand(expand, data, None, passthru, mask, 2, typ)
    if name.startswith("llvm.masked.expandload."):
        pointer, mask, passthru = arguments
        typ = g.value_type(passthru)
        if not isinstance(typ, VectorType):
            return None
        return CompressExpand(True, None, pointer, passthru, mask, 1, typ)
    if name.startswith("llvm.masked.compressstore."):
        data, pointer, mask = arguments
        typ = g.value_type(data)
        if not isinstance(typ, VectorType):
            return None
        return CompressExpand(False, data, pointer, None, mask, 2, typ)
    return None


def _needed_features(parts: CompressExpand) -> X86Feature | None:
    """The features of the instruction for `parts` and of the mask register
    moves its mask needs: `kmovq` and `vpmov*2m` of BW, those of dword and
    qword lanes also DQ (`_zmm_mask_lanes()` in x86/isel/vector_legalize.py).
    None where no CPU has it."""
    typ = parts.typ
    if isinstance(typ.element_type, PointerType) or typ.scalable:
        return None
    try:
        width = element_bits(typ)
    except ValueError:
        return None
    bits = width * typ.num_elements
    if bits not in (128, 256, 512):
        return None
    needed = X86Feature.FeatureAVX512 | X86Feature.FeatureBWI
    needed |= X86Feature.FeatureVBMI2 if width < 32 else X86Feature.FeatureDQI
    if bits < 512:
        needed |= X86Feature.FeatureVLX
    return needed


def compress_expand_legal(parts: CompressExpand, features: X86Feature) -> bool:
    """Whether the target has the instruction for `parts`, and the mask
    register moves its mask needs."""
    needed = _needed_features(parts)
    return needed is not None and needed in features


def require_compress_expand(function: MIFunction, policy: X86Policy) -> None:
    """Refuse the compress and expand calls that selection has no
    instruction for: nothing takes them apart. Those of 512 bits also need
    ZMM registers, which a function that prefers 256 bits has only where
    its `min-legal-vector-width` asks for them; LLVM stops there too."""
    for block in function:
        for operation in block:
            parts = compress_expand(operation)
            if parts is None:
                continue
            name = operation.props(BuiltinCallProperties).callee_name
            needed = _needed_features(parts)
            if needed is None:
                raise ValueError(f"X86 has no instruction for {name}")
            if needed not in policy.features:
                missing = needed & ~policy.features
                names = sorted(
                    name for name, member in FEATURE_NAMES.items() if member in missing
                )
                raise ValueError(f"{name} needs the {', '.join(names)} target features")
            if vector_bits(parts.typ) == 512 and not zmm_registers(policy):
                raise ValueError(
                    f"{name} needs ZMM registers in a function of a "
                    "min-legal-vector-width above 256"
                )
