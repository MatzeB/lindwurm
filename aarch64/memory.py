"""Integer transfers with byte displacements or a scaled register index."""

from __future__ import annotations

from ir.ir import Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from mir.mioperation import MIOperationName

from .instruction_lists import Forms
from .isel.matchers import left_shift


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
