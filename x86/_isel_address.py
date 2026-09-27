"""Match x86 base + index * scale + displacement expressions without rewriting IR.

Arithmetic LEAs and memory operands use the same matcher. Each accepted step
opens one LLVM expression while keeping a representable address; a step which
would need another register or an unencodable displacement leaves that value
to be computed separately. Matching is bounded and does not reassociate the
LLVM IR or transfer its overflow flags to different operations.
"""

from __future__ import annotations

from dataclasses import dataclass

from llvm_ir.basic_block import Instruction
from llvm_ir.constants import ConstantInt, ConstantPointerNull, PtrAddConstantExpr
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    Add,
    ICmp,
    IntToPtr,
    Load,
    Mul,
    PtrAdd,
    PtrToInt,
    Shl,
    Store,
    Sub,
)
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import Value

from .operands import ConstantAddress, RelocationType


@dataclass(slots=True)
class AddressMatch:
    address: ConstantAddress | None
    llvm_base: Value | None
    llvm_index: Value | None
    scale: int  # log2 of the index multiplier


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


def sub_has_comparison(sub: Sub) -> bool:
    """Keep SUB when CSE can share its flags with a local input comparison.

    This is independent of selection order and constant interning. Comparisons
    of the arithmetic result are intentionally outside this match: sharing
    those flags requires additional predicate and overflow reasoning.
    """
    lhs, rhs = sub.operands
    for use in lhs.uses:
        comparison = use.user
        if (
            not isinstance(comparison, ICmp)
            or comparison.parent is not sub.parent
            or not comparison.uses
        ):
            continue
        compare_lhs, compare_rhs = comparison.operands
        if compare_lhs is not lhs:
            continue
        if compare_rhs is rhs:
            return True
        if isinstance(rhs, ConstantInt) and isinstance(compare_rhs, ConstantInt):
            assert isinstance(rhs.type, IntegerType)
            if _signed(rhs.value, rhs.type.bits) == _signed(
                compare_rhs.value, rhs.type.bits
            ):
                return True
    return False


def _single_local_use(value: Instruction) -> bool:
    if len(value.uses) != 1:
        return False
    user = value.uses[0].user
    return isinstance(user, Instruction) and user.parent is value.parent


def _only_addressed(value: Instruction) -> bool:
    """Whether every use of `value` is the address of a load or store: then
    no instruction needs it as a value, and each access can compute it in
    its address mode, where it costs nothing. Its operands dominate it and
    so every access, in whichever block."""
    for use in value.uses:
        user = use.user
        if not isinstance(user, Instruction):
            return False
        if isinstance(user, Load) and use.index == Load.OP_ptr:
            continue
        if isinstance(user, Store) and use.index == Store.OP_ptr:
            continue
        return False
    return True


def _expand_multiple(
    value: Value, factor: int, scale: int
) -> tuple[list[tuple[Value, int]], int] | None:
    """`value * factor` as address terms: a power of two is a scale, and one
    more than that is the same register as base and scaled index."""
    if factor <= 0:
        return None
    if factor & (factor - 1) == 0:
        return [(value, scale + factor.bit_length() - 1)], 0
    rest = factor - 1
    if rest & (rest - 1) == 0:
        return [(value, scale), (value, scale + rest.bit_length() - 1)], 0
    return None


def _expand(
    value: Value, scale: int, bits: int, data_layout: DataLayout, *, force: bool
) -> tuple[list[tuple[Value, int]], int] | None:
    """Return replacement terms and a displacement, or keep this value intact."""
    value_type = value.type
    if not (
        (isinstance(value_type, IntegerType) and value_type.bits == bits)
        or (isinstance(value_type, PointerType) and bits == 64)
    ):
        return None

    if isinstance(value, (IntToPtr, PtrToInt)):
        source = value.operands[0]
        source_type = source.type
        # Only transparent, equal-width casts can disappear. In particular,
        # (i32 arithmetic) -> pointer must wrap before zero extension.
        if bits == 64 and (
            isinstance(source_type, PointerType)
            or (isinstance(source_type, IntegerType) and source_type.bits == 64)
        ):
            return [(source, scale)], 0
        return None

    if isinstance(value, (PtrAdd, PtrAddConstantExpr)):
        if (
            isinstance(value, PtrAdd)
            and not (force or _single_local_use(value))
            # A constant offset is a displacement, free in every address that
            # uses it: sharing it would take a LEA and a register.
            and not isinstance(value.operands[1], ConstantInt)
            and not _only_addressed(value)
        ):
            return None
        assert isinstance(value_type, PointerType)
        base, offset = value.operands
        if (
            value_type.address_space_id != 0
            or data_layout.index_size_bits(value_type.address_space_id) != 64
            or not isinstance(offset.type, IntegerType)
            or offset.type.bits != 64
        ):
            raise ValueError(
                "X86 PtrAdd requires address space zero and 64-bit indices"
            )
        return [(base, scale), (offset, scale)], 0

    if not isinstance(value, Instruction) or not (force or _single_local_use(value)):
        return None
    if isinstance(value, (Add, Sub)):
        lhs, rhs = value.operands
        # Keep an arithmetic operation which can consume a load directly.
        if isinstance(rhs, Load) and len(rhs.uses) == 1:
            return None
        if isinstance(value, Add):
            return [(lhs, scale), (rhs, scale)], 0
        if isinstance(rhs, ConstantInt) and not sub_has_comparison(value):
            return [(lhs, scale)], -_signed(rhs.value, bits) * (1 << scale)
    elif isinstance(value, Shl):
        lhs, rhs = value.operands
        if isinstance(rhs, ConstantInt) and 0 <= rhs.value < bits:
            return [(lhs, scale + rhs.value)], 0
    elif isinstance(value, Mul):
        lhs, rhs = value.operands
        if isinstance(lhs, ConstantInt):
            lhs, rhs = rhs, lhs
        if isinstance(rhs, ConstantInt) and not isinstance(lhs, ConstantInt):
            return _expand_multiple(lhs, rhs.value, scale)
    return None


def _normalize_terms(
    terms: list[tuple[Value, int]], offset: int, bits: int
) -> tuple[list[tuple[Value, int]], int]:
    """Collect constants when their sum fits; otherwise leave them as registers."""
    registers: list[tuple[Value, int]] = []
    total = offset
    for value, scale in terms:
        if isinstance(value, ConstantInt):
            total += value.value * (1 << scale)
        elif not isinstance(value, ConstantPointerNull):
            registers.append((value, scale))
    total = _signed(total, bits)
    if -(1 << 31) <= total < 1 << 31:
        return registers, total
    return terms, offset


def _encode_terms(terms: list[tuple[Value, int]], offset: int) -> AddressMatch | None:
    if not -(1 << 31) <= offset < 1 << 31:
        return None
    if len(terms) > 2 or any(scale > 3 for _, scale in terms):
        return None
    base: Value | None = None
    index: Value | None = None
    scale = 0
    for value, term_scale in terms:
        if term_scale == 0 and base is None:
            base = value
        elif index is None:
            index, scale = value, term_scale
        else:
            return None

    if base is None and index is not None and scale == 1:
        # x*2 as x+x: an index without a base needs a four byte displacement.
        base, scale = index, 0

    address = ConstantAddress(offset=offset) if offset else None
    if isinstance(base, GlobalValue) and base.dso_local and index is None:
        # RIP-relative addressing cannot have an index. With an index (or a
        # preemptable symbol), leave the symbol to be materialized separately.
        address = ConstantAddress(
            offset=offset,
            symbol_or_stackaddress=base.name,
            relocation=RelocationType.RIPREL,
        )
        base = None
    return AddressMatch(address, base, index, scale)


def match_address(
    value: Value, data_layout: DataLayout, *, bits: int = 64, fold_root: bool = False
) -> AddressMatch:
    """Cover a local expression with an address, retaining shared intermediates.

    Memory consumers use the default: shared address calculations stay as SSA
    values. Selecting the defining LEA itself passes fold_root=True so that its
    root is opened even when the result has multiple uses. Other computations
    are only opened when they have one use in the same block, except a
    pointer plus a constant, which is a displacement in any address, and a
    pointer only loads and stores use, as their address.
    Equal-width casts can always be bypassed: they need no instruction.

    With bits=32, arithmetic and displacements wrap modulo 2**32. Full register
    address inputs are safe for LEA64_32r because only its low result bits matter.
    A memory address uses bits=64 and must not absorb that narrower arithmetic.
    """
    assert bits in (32, 64)
    terms, offset = _normalize_terms([(value, 0)], 0, bits)
    result = _encode_terms(terms, offset)
    assert result is not None
    for _ in range(32):
        for index, (term, scale) in enumerate(terms):
            expanded = _expand(
                term, scale, bits, data_layout, force=fold_root and term is value
            )
            if expanded is None:
                continue
            replacements, displacement = expanded
            candidate_terms, candidate_offset = _normalize_terms(
                terms[:index] + replacements + terms[index + 1 :],
                _signed(offset + displacement, bits),
                bits,
            )
            candidate = _encode_terms(candidate_terms, candidate_offset)
            if candidate is None:
                continue
            terms, offset, result = candidate_terms, candidate_offset, candidate
            break
        else:
            break
    return result
