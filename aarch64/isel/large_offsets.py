"""Split large constant displacements into a high and a low part.

`split_large_offsets(function)` runs on generic MIR right before
selection. A `ptr_add base, C` read only as the address of plain loads
and stores, with C out of reach of their displacements, becomes
`ptr_add (ptr_add base, H), L` with H = C & ~0xfff and L = C & 0xfff:
H is one `ADD #H>>12, lsl #12`, L goes into each access. The high
part depends only on the base and H, so placement CSE shares it between
the accesses of a structure that lie on one 4 KiB page, across blocks
where its profitability rule allows, as LLVM's CodeGenPrepare
(`splitLargeGEPOffsets()`, AArch64's `getPreferredLargeGEPBaseOffset()`)
shares a new base. An access alone keeps one ADD where it had a move of
the constant and an ADD, so no value is added for a single use.
"""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation, OpOperand
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import LegalizedScalarType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties


def _fits(offset: int, size: int) -> bool:
    """Whether a displacement fits an access of `size` bytes: scaled and
    unsigned, or unscaled within nine signed bits."""
    return (0 <= offset < 4096 * size and offset % size == 0) or -256 <= offset <= 255


def _access_sizes(op: Operation, function: MIFunction) -> list[int] | None:
    """The sizes of the plain loads and stores that read `op`'s result as
    their address, or None if anything else reads it."""
    sizes = []
    for use in op.results[0].uses:
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        if user.name is ops.I_Load:
            if use.number != 0:
                return None
        elif user.name is ops.I_Store:
            if use.number != 1:
                return None
        else:
            return None
        if user.props(ops.MemoryAccessProperties).ordering is not None or (
            user.name is ops.I_Load and user.props(ops.LoadProperties).elementwise
        ):
            return None
        sizes.append(g.memory_access_size(user, function.data_layout))
    return sizes


def split_large_offsets(function: MIFunction) -> None:
    for op in [op for block in function for op in block if op.name is I_PtrAdd]:
        base, index = g.data_inputs(op)
        offset = g.int_constant(index)
        if offset is None or not 4096 <= offset < 1 << 24:
            continue
        sizes = _access_sizes(op, function)
        if not sizes or all(_fits(offset, size) for size in sizes):
            continue
        low = offset & 4095
        # Without a low part the ADD of the high one is selected already.
        if not low or not all(_fits(low, size) for size in sizes):
            continue
        typ, carrier = op.results[0].type, index.type
        assert isinstance(typ, LegalizedScalarType)
        assert isinstance(carrier, LegalizedScalarType)
        properties = replace(op.props(MIOperationProperties))
        high = build_value(
            op.block,
            I_PtrAdd,
            typ,
            (base, build_iconst(function, carrier, offset - low)),
            properties,
        )
        op.operands[0].set(high)
        op.operands[1].set(build_iconst(function, carrier, low))
