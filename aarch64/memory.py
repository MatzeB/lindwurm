"""Integer transfers with byte displacements or a scaled register index."""

from __future__ import annotations

from ir.ir import Block, Value, value_block
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from mir.mioperation import MIOperationName

from .instruction_lists import Forms
from .isel.matchers import left_shift


def _displacement(forms: Forms, size: int, offset: int) -> MIOperationName | None:
    if 0 <= offset < 4096 * size and offset % size == 0:
        return forms.scaled
    if -256 <= offset <= 255:
        return forms.unscaled
    return None


def _combined(
    base: Value, offset: int, forms: Forms, size: int
) -> tuple[MIOperationName, tuple[Value, ...], dict[str, int]] | None:
    """Fold a split access's piece offset into the original displacement."""
    if not g.matches(base, I_PtrAdd):
        return None
    root, index = g.data_inputs(g.operation(base))
    extra = g.int_constant(index)
    if extra is None:
        return None
    total = offset + extra
    form = _displacement(forms, size, total)
    if form is None:
        return None
    # Beyond the first two users, an unscaled offset can cost a pair.
    if len(base.uses) > 2 and total % size:
        return None
    # Keep the updated pointer as a possible post-index base.
    if isinstance(root.owner, Block) and any(
        edge.operands[root.number].value is base for edge in root.owner.ins
    ):
        return None
    return form, (root,), {"offset": total}


def address(
    pointer: Value, forms: Forms, size: int, block: Block
) -> tuple[MIOperationName, tuple[Value, ...], dict[str, int]]:
    """Prefer the unsigned scaled form when both displacements fit."""
    if g.matches(pointer, I_PtrAdd):
        base, index = g.data_inputs(g.operation(pointer))
        offset = g.int_constant(index)
        if offset is not None:
            # A split Q transfer can pair only if both halves still
            # name the same base, even for a pointer from a preheader.
            if value_block(pointer) is block and (
                size == 16 or value_block(base) is block
            ):
                combined = _combined(base, offset, forms, size)
                if combined is not None:
                    return combined
            if (form := _displacement(forms, size, offset)) is not None:
                return form, (base,), {"offset": offset}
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
