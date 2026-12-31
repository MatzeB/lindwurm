"""Narrow word loads whose readers see only the low byte or halfword.

`narrow_aarch64_loads()` runs on legalized generic MIR, before selection.
A plain load of i32 or i64 whose users together tell apart only the low 8
or 16 bits (`demanded_low_bits()`: a truncation, an AND with a mask in
those bits, an extension of such a truncation, a compare of the masked
value) becomes LDRB or LDRH of the same address: the same operation, its
memory width narrowed and the loaded bits extended. An AND whose mask
keeps every loaded bit then reads its input unchanged and goes. The word
stays for an address that adds an index scaled by its size, which LDRB
and LDRH cannot scale, for an offset only the word's immediate reaches,
and for a word that can pair with a load of its neighbour into LDP.
Little-endian puts the low bytes first, so the address and its alignment
stay; a range or nonnull fact speaks about the old width and is dropped.
Volatile and atomic loads keep their width.
See doc/aarch64_isel.md, "Narrow loads".
"""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.extensions import ExtensionKind
from isel.generic_analysis.demanded_bits import demanded_low_bits
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import I_And, I_Load, I_SExt, I_Trunc, I_ZExt, LoadProperties
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction

from .isel.matchers import left_shift


def narrow_aarch64_loads(function: MIFunction) -> None:
    for block in function.blocks:
        for op in list(block.operations):
            if op.name is I_Load:
                _narrow(op)


def _narrow(load: Operation) -> None:
    access = load.props(LoadProperties)
    value = load.results[0]
    typ = g.value_type(value)
    if (
        not isinstance(typ, IntegerType)
        or typ.bits not in (32, 64)
        or access.volatile
        or access.ordering is not None
        or access.elementwise
        or access.keep_constant
        or access.extension is not None
        or access.memory_bits not in (None, typ.bits)
    ):
        return
    if _scaled_index(load.operands[0].value, typ.bits // 8) or _pairs(load, typ):
        return
    demanded = demanded_low_bits(value)
    bits = next((b for b in (8, 16) if demanded <= b), None)
    if bits is None:
        return
    if _reaches(load, typ.bits // 8) and not _reaches(load, bits // 8):
        return
    mask = (1 << bits) - 1
    # ANDs that keep every loaded bit; zeros above make them copies.
    covering = [
        use.owner
        for use in value.uses
        if isinstance(use, OpOperand)
        and use.owner.name is I_And
        and (constant := _other_constant(use.owner, value)) is not None
        and constant & mask == mask
    ]
    kind = ExtensionKind.ZERO
    if not covering and _sign_extended_only(value, bits):
        kind = ExtensionKind.SIGN
    load.properties = replace(
        access, memory_bits=bits, extension=kind, range=None, nonnull=False
    )
    for user in covering:
        replace_uses_with(user.results[0], value)
        invalidate_operation(user)
    # An extension of the low bits back to the loaded width, of the kind
    # the load made, is the loaded value.
    extension = I_SExt if kind is ExtensionKind.SIGN else I_ZExt
    for use in list(value.uses):
        if not isinstance(use, OpOperand):
            continue
        trunc = use.owner
        if trunc.name is not I_Trunc or g.integer_bits(trunc.results[0]) != bits:
            continue
        for inner in list(trunc.results[0].uses):
            if not isinstance(inner, OpOperand):
                continue
            user = inner.owner
            if user.name is extension and g.value_type(user.results[0]) == typ:
                replace_uses_with(user.results[0], value)
                invalidate_operation(user)


def _scaled_index(pointer: Value, size: int) -> bool:
    """Whether the address adds an index scaled by the loaded size, which
    LDR folds and LDRB or LDRH cannot, as llc's shouldReduceLoadWidth."""
    if not g.matches(pointer, I_PtrAdd):
        return False
    _, index = g.data_inputs(g.operation(pointer))
    scaled = left_shift(index)
    return scaled is not None and 1 << scaled[1] == size


def _base_offset(pointer: Value) -> tuple[Value, int]:
    if g.matches(pointer, I_PtrAdd):
        base, index = g.data_inputs(g.operation(pointer))
        offset = g.int_constant(index)
        if offset is not None:
            return base, offset
    return pointer, 0


def _reaches(load: Operation, size: int) -> bool:
    """Whether a load of `size` bytes takes the constant offset of its
    address as an immediate, scaled or unscaled."""
    _, offset = _base_offset(load.operands[0].value)
    return (0 <= offset < 4096 * size and offset % size == 0) or (-256 <= offset <= 255)


def _pairs(load: Operation, typ: IntegerType) -> bool:
    """Whether a load of the same width reads the neighbouring word of the
    same base: once placed beside this one, the two can pair into LDP."""
    size = typ.bits // 8
    base, offset = _base_offset(load.operands[0].value)
    pointers = [base] + [
        use.owner.results[0]
        for use in base.uses
        if isinstance(use, OpOperand) and use.owner.name is I_PtrAdd
    ]
    for pointer in pointers:
        _, other = _base_offset(pointer)
        if abs(other - offset) != size:
            continue
        for use in pointer.uses:
            if not isinstance(use, OpOperand):
                continue
            user = use.owner
            if (
                user is not load
                and user.name is I_Load
                and g.value_type(user.results[0]) == typ
            ):
                return True
    return False


def _other_constant(op: Operation, value: Value) -> int | None:
    first, second = g.data_inputs(op)
    return g.int_constant(second if first is value else first)


def _sign_extended_only(value: Value, bits: int) -> bool:
    """Whether every user is a truncation to `bits` that only sign
    extensions read, as in `sext (trunc x to i8)`: LDRSB gives that."""
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name is not I_Trunc or g.integer_bits(user.results[0]) != bits:
            return False
        if not all(
            isinstance(u, OpOperand) and u.owner.name is I_SExt
            for u in user.results[0].uses
        ):
            return False
    return True
