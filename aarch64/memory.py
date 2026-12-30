"""Integer transfers with byte displacements or a scaled register index."""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from mir.mioperation import MIOperationName

from .gen import instructions as i
from .matchers import left_shift


@dataclass(frozen=True, slots=True)
class Forms:
    scaled: MIOperationName
    unscaled: MIOperationName
    word: MIOperationName
    double: MIOperationName


LOADS = {
    8: Forms(i.I_LDRBBui, i.I_LDURBBi, i.I_LDRBBroW, i.I_LDRBBroX),
    16: Forms(i.I_LDRHHui, i.I_LDURHHi, i.I_LDRHHroW, i.I_LDRHHroX),
    32: Forms(i.I_LDRWui, i.I_LDURWi, i.I_LDRWroW, i.I_LDRWroX),
    64: Forms(i.I_LDRXui, i.I_LDURXi, i.I_LDRXroW, i.I_LDRXroX),
}
STORES = {
    8: Forms(i.I_STRBBui, i.I_STURBBi, i.I_STRBBroW, i.I_STRBBroX),
    16: Forms(i.I_STRHHui, i.I_STURHHi, i.I_STRHHroW, i.I_STRHHroX),
    32: Forms(i.I_STRWui, i.I_STURWi, i.I_STRWroW, i.I_STRWroX),
    64: Forms(i.I_STRXui, i.I_STURXi, i.I_STRXroW, i.I_STRXroX),
}
SIGNED_LOADS = {
    (8, 32): Forms(i.I_LDRSBWui, i.I_LDURSBWi, i.I_LDRSBWroW, i.I_LDRSBWroX),
    (8, 64): Forms(i.I_LDRSBXui, i.I_LDURSBXi, i.I_LDRSBXroW, i.I_LDRSBXroX),
    (16, 32): Forms(i.I_LDRSHWui, i.I_LDURSHWi, i.I_LDRSHWroW, i.I_LDRSHWroX),
    (16, 64): Forms(i.I_LDRSHXui, i.I_LDURSHXi, i.I_LDRSHXroW, i.I_LDRSHXroX),
    (32, 64): Forms(i.I_LDRSWui, i.I_LDURSWi, i.I_LDRSWroW, i.I_LDRSWroX),
}

# The scaled and unscaled base-plus-immediate forms share the same
# pre/post-indexed variants.
_WRITEBACK = (
    (LOADS[8], i.I_LDRBBpre, i.I_LDRBBpost),
    (LOADS[16], i.I_LDRHHpre, i.I_LDRHHpost),
    (LOADS[32], i.I_LDRWpre, i.I_LDRWpost),
    (LOADS[64], i.I_LDRXpre, i.I_LDRXpost),
    (STORES[8], i.I_STRBBpre, i.I_STRBBpost),
    (STORES[16], i.I_STRHHpre, i.I_STRHHpost),
    (STORES[32], i.I_STRWpre, i.I_STRWpost),
    (STORES[64], i.I_STRXpre, i.I_STRXpost),
    (SIGNED_LOADS[8, 32], i.I_LDRSBWpre, i.I_LDRSBWpost),
    (SIGNED_LOADS[8, 64], i.I_LDRSBXpre, i.I_LDRSBXpost),
    (SIGNED_LOADS[16, 32], i.I_LDRSHWpre, i.I_LDRSHWpost),
    (SIGNED_LOADS[16, 64], i.I_LDRSHXpre, i.I_LDRSHXpost),
    (SIGNED_LOADS[32, 64], i.I_LDRSWpre, i.I_LDRSWpost),
)
WRITEBACK_FORMS = {
    name: (pre, post)
    for forms, pre, post in _WRITEBACK
    for name in (forms.scaled, forms.unscaled)
}
WRITEBACK_FORMS.update(
    {
        i.I_LDPXi: (i.I_LDPXpre, i.I_LDPXpost),
        i.I_STPXi: (i.I_STPXpre, i.I_STPXpost),
        i.I_LDPWi: (i.I_LDPWpre, i.I_LDPWpost),
        i.I_LDPSWi: (i.I_LDPSWpre, i.I_LDPSWpost),
        i.I_STPWi: (i.I_STPWpre, i.I_STPWpost),
    }
)
POST_INDEXED = frozenset(post for _, post in WRITEBACK_FORMS.values())

# Assembly prints the shift in bits, the instruction stores one scale bit.
INDEX_SHIFT = {
    name: bits.bit_length() - 4
    for bits, forms in (
        *LOADS.items(),
        *STORES.items(),
        *((k[0], v) for k, v in SIGNED_LOADS.items()),
    )
    for name in (forms.word, forms.double)
}


def address(
    pointer: Value, forms: Forms, size: int
) -> tuple[MIOperationName, tuple[Value, ...], dict[str, int]]:
    """Prefer the unsigned scaled form when both displacements fit."""
    if g.matches(pointer, I_PtrAdd):
        base, index = g.data_inputs(g.operation(pointer))
        offset = g.int_constant(index)
        if offset is not None:
            if 0 <= offset < 4096 * size and offset % size == 0:
                return forms.scaled, (base,), {"offset": offset}
            if -256 <= offset <= 255:
                return forms.unscaled, (base,), {"offset": offset}
        else:
            shift = 0
            if size > 1 and (scaled := left_shift(index)):
                source, amount = scaled
                if 1 << amount == size:
                    shift = 1
                    index = source
            if g.matches(index, ops.I_SExt, ops.I_ZExt):
                (source,) = g.data_inputs(g.operation(index))
                if g.integer_bits(source) == 32:
                    return (
                        forms.word,
                        (base, source),
                        {
                            "signed": int(index.owner.name is ops.I_SExt),
                            "doshift": shift,
                        },
                    )
            return forms.double, (base, index), {"signed": 0, "doshift": shift}
    return forms.scaled, (pointer,), {"offset": 0}
