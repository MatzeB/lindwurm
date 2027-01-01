"""Global addresses that accesses take as a page and a low part.

An access of a direct global, at a constant offset, can take the low
twelve bits (`:lo12:`, `@PAGEOFF`) and read the page from an ADRP, if the
global's alignment covers the access size. The accesses of one global
fold together: when one ADRP serves every offset they use, and not where
a reader of the full address runs in their block or above it. Otherwise
ADRP and ADD build the address once, and the accesses carry their offsets
(doc/aarch64_isel.md, "Global addresses").
"""

from __future__ import annotations

from dataclasses import replace

from graph.dominance import compute_dominator_tree
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    I_Global,
    I_InlineAsmCall,
    I_InlineAsmCallBr,
    I_Load,
    I_Store,
    LLVMSourceProperties,
)
from llvm_ir.data_layout import LayoutError
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import IntegerType, PointerType

from ..operands import PageReference
from .context import Context, _reference
from .inline_asm import prints_symbol
from .vectors import vector_width


def _folds_low(use: OpOperand) -> bool:
    """Whether `use` of a global's address is an access that can take its
    low part, directly or through a constant offset."""
    owner = use.owner
    if owner.name in (I_Load, I_Store):
        return use.number == (0 if owner.name is I_Load else 1)
    if owner.name in (I_InlineAsmCall, I_InlineAsmCallBr):
        return prints_symbol(use)
    if owner.name is I_PtrAdd and use.number == 0:
        if g.int_constant(owner.operands[1].value) is None:
            return False
        return all(
            isinstance(u, OpOperand) and _folds_low(u) for u in owner.results[0].uses
        )
    return False


def _accesses(address: Value, base: int = 0) -> list[tuple[Operation, int]]:
    """The loads and stores of `address`, directly or through constant
    offsets, with their sum (a large offset split in two is two)."""
    found: list[tuple[Operation, int]] = []
    for use in address.uses:
        if not isinstance(use, OpOperand) or not _folds_low(use):
            continue
        owner = use.owner
        if owner.name is I_PtrAdd:
            offset = g.int_constant(owner.operands[1].value)
            assert offset is not None
            found.extend(_accesses(owner.results[0], base + offset))
        else:
            found.append((owner, base))
    return found


def _access_bytes(op: Operation) -> int:
    data = op.results[0] if op.name is I_Load else op.operands[0].value
    typ = g.value_type(data)
    if width := vector_width(data):
        return width // 8
    if isinstance(typ, PointerType):
        return 8
    return typ.bits // 8 if isinstance(typ, IntegerType) else 0


def _full_address_above(ctx: Context, address: Value, block: Block) -> bool:
    """Whether a reader of `address` that needs all of it runs in `block`
    or in one that dominates it: the address is built anyway."""
    if ctx.source_dominators is None:
        ctx.source_dominators = compute_dominator_tree(
            ctx.source.entry(), predecessor_blocks, successor_blocks
        )
    tree = ctx.source_dominators
    for use in address.uses:
        if not isinstance(use, OpOperand) or _folds_low(use):
            continue
        reader = use.owner.block
        if reader is block or tree.dominates(reader, block):
            return True
    return False


def offset_reference(ctx: Context, pointer: Value) -> PageReference | None:
    """The reference to a direct global plus the constant offset of the
    `ptr_add` `pointer`, for ADRP and ADD of symbol+offset, where the offset
    is positive, below the twenty-bit relocation limit and within the
    object (one past allowed), as llc's performGlobalAddressCombine; None
    for a GOT entry or anything else."""
    if not g.matches(pointer, I_PtrAdd):
        return None
    base, index = g.data_inputs(g.operation(pointer))
    offset = g.int_constant(index)
    if offset is None or not 0 < offset < 1 << 20 or not g.matches(base, I_Global):
        return None
    source = g.operation(base)
    ref = _reference(ctx, source)
    symbol = source.props(LLVMSourceProperties).value
    if ref.got or not isinstance(symbol, GlobalVariable):
        return None
    try:
        if offset > ctx.source.data_layout.alloc_size(symbol.value_type):
            return None
    except LayoutError:
        return None
    return replace(ref, addend=offset)


def direct_page(
    ctx: Context, pointer: Value, size: int, block: Block | None = None
) -> tuple[PageReference, PageReference] | None:
    """The page and the low part of a global's address plus a constant
    offset that an access of `size` bytes in `block` takes as `:lo12:`, or
    None. Without `block`, the address and the global may have no other use.

    The accesses of a global fold together or not at all: they fold when
    one ADRP serves every offset they use, and an access of `block` stays
    on the full address when a reader that needs it runs in `block` or
    above it (doc/aarch64_isel.md, "Global addresses").
    """
    if block is None and len(pointer.uses) != 1:
        return None
    offset = 0
    # At most two constant offsets: a large one split into a high part,
    # which only this address reads, and a low one
    # (split_large_offsets()).
    for _ in range(2):
        if not g.matches(pointer, I_PtrAdd) or (offset and len(pointer.uses) != 1):
            break
        pointer, index = g.data_inputs(g.operation(pointer))
        constant = g.int_constant(index)
        if constant is None:
            return None
        offset += constant
    if offset and (not 0 < offset < 1 << 20 or offset % size):
        return None
    if not g.matches(pointer, I_Global):
        return None
    if block is None and len(pointer.uses) != 1:
        return None
    source = g.operation(pointer)
    ref = _reference(ctx, source)
    symbol = source.props(LLVMSourceProperties).value
    if ref.got or not isinstance(symbol, GlobalVariable):
        return None
    # Like performGlobalAddressCombine, stay within the object's allocation
    # (one past is allowed) and the portable twenty-bit relocation limit.
    if offset:
        try:
            if offset > ctx.source.data_layout.alloc_size(symbol.value_type):
                return None
        except LayoutError:
            return None
    # Both symbol and addend must be aligned to the access size.
    alignment = symbol.alignment or ctx.source.data_layout.abi_alignment(
        symbol.value_type
    )
    if alignment < size:
        return None
    # Within its alignment, up to a page, an address is on the symbol's
    # page: the offsets there share its ADRP, the others need their own.
    limit = min(alignment, 4096)
    page_offset = 0 if offset + size <= limit else offset
    if block is not None:
        if _full_address_above(ctx, pointer, block):
            return None
        for other, other_offset in _accesses(pointer):
            other_size = _access_bytes(other)
            other_page = (
                0
                if other_size > 0 and other_offset + other_size <= limit
                else other_offset
            )
            if other_page != page_offset:
                return None
    return replace(ref, addend=page_offset), replace(ref, addend=offset)
