"""Whether an LLVM IR value may be poison or undef, for rewrites that must
not add either.

`may_be_poison(value)` answers conservatively: False only for values known
to be neither, which are integer, floating-point and null constants, the
addresses of globals, `noundef` arguments and call results, `freeze`, and
arithmetic, casts, compares, selects, min/max intrinsics and address
arithmetic of such values without poison-generating flags (shifts by a
constant within the width, divisions by a constant that cannot trap). For

    define void @f(i64 noundef %n, i64 %m)

`%n`, `add i64 %n, 1` and `freeze i64 %m` are not poison; `%m` and
`add nsw i64 %n, 1` may be. LLVM's `isGuaranteedNotToBeUndefOrPoison()`
knows more: loads with `!noundef`, assumptions, and so on.

`poison_sources(value)` gives the values that may make `value` poison;
`poison_only_without_flags(value)` says whether clearing the flags of one
of them would take it out.
`propagates_poison_of(value)` gives the values whose poison makes `value`
poison: a branch on it is undefined behaviour where any of them is poison,
so code that such a branch dominates may take them as not poison
(LLVM's `programUndefinedIfPoison()`). `assumed_not_poison(block, ...)`
collects such values from every instruction that must have run when
`block` ends: branches, `noundef` arguments, addresses and divisors.
"""

from __future__ import annotations

from collections.abc import Collection

from graph.dominance import DominatorTree
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import (
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.function import Argument
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NNEG,
    FLAG_NSW,
    FLAG_NUW,
    FLAG_SAMESIGN,
    Add,
    And,
    AShr,
    AtomicCmpXchg,
    AtomicRMW,
    Br,
    Call,
    CallBase,
    Freeze,
    GetElementPtr,
    ICmp,
    IntToPtr,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    PtrAdd,
    PtrToInt,
    SDiv,
    Select,
    SExt,
    Shl,
    SRem,
    Store,
    Sub,
    Switch,
    Trunc,
    UDiv,
    URem,
    Xor,
    ZExt,
)
from llvm_ir.values import Value

# The flags that make an instruction poison where they do not hold.
POISON_FLAGS = (
    FLAG_NSW | FLAG_NUW | FLAG_EXACT | FLAG_DISJOINT | FLAG_NNEG | FLAG_SAMESIGN
)
_PLAIN = (Add, Sub, Mul, And, Or, Xor, ZExt, SExt, Trunc, ICmp, Select)
_SHIFTS = (Shl, LShr, AShr)
_DEPTH = 6


def _noundef(attributes: tuple) -> bool:
    return any(a.name == "noundef" and not a.is_string for a in attributes)


def _poison_only_from_operands(value: Value) -> bool:
    """Whether `value` is an instruction that is poison only where an
    operand is: flag-free arithmetic, a cast, compare or select, or a shift
    by a constant within the width, and address arithmetic without
    `inbounds` and wrap flags."""
    if isinstance(value, GetElementPtr):
        return not (value.inbounds or value.nusw or value.nuw)
    if isinstance(value, (PtrAdd, PtrToInt, IntToPtr)):
        return True
    if isinstance(value, (UDiv, URem, SDiv, SRem)):
        # Only a constant divisor rules out undefined behaviour, which is
        # not poison but must not be speculated either; `exact` is a flag.
        divisor = value.operands[1]
        if value.flags & POISON_FLAGS or not isinstance(divisor, ConstantInt):
            return False
        signed = isinstance(value, (SDiv, SRem))
        return divisor.value != 0 and not (signed and divisor.is_all_ones())
    if isinstance(value, Call):
        name = getattr(value.operands[0], "name", None)
        return isinstance(name, str) and name.startswith(_MIN_MAX)
    if not isinstance(value, (*_PLAIN, *_SHIFTS)) or value.flags & POISON_FLAGS:
        return False
    if isinstance(value, _SHIFTS):
        amount = value.operands[1]
        bits = getattr(value.type, "bits", None)
        return (
            isinstance(amount, ConstantInt)
            and bits is not None
            and 0 <= amount.value < bits
        )
    return True


def may_be_poison(value: Value, depth: int = _DEPTH) -> bool:
    """Whether `value` may be poison or undef (see the module docstring)."""
    if isinstance(value, (ConstantInt, ConstantFP, ConstantPointerNull, GlobalValue)):
        return False
    if isinstance(value, Argument):
        return not _noundef(value.attributes)
    if not isinstance(value, Instruction):
        return True
    if isinstance(value, Freeze):
        return False
    if isinstance(value, CallBase) and not _poison_only_from_operands(value):
        return not _noundef(value.return_attributes)
    if depth == 0 or not _poison_only_from_operands(value):
        return True
    return any(may_be_poison(operand, depth - 1) for operand in value.operands)


_MIN_MAX = ("llvm.smax.", "llvm.umax.", "llvm.smin.", "llvm.umin.")

# Instructions that are poison where any operand is.
_PROPAGATING = (
    Add,
    Sub,
    Mul,
    And,
    Or,
    Xor,
    ZExt,
    SExt,
    Trunc,
    ICmp,
    *_SHIFTS,
    GetElementPtr,
    PtrAdd,
)


def propagates_poison_of(value: Value, depth: int = _DEPTH) -> dict[Value, None]:
    """`value` and the values whose poison makes it poison, through
    arithmetic, casts, compares, address arithmetic and the condition of a
    `select`, in a fixed order."""
    found: dict[Value, None] = {}
    pending = [(value, depth)]
    while pending:
        current, left = pending.pop()
        if current in found:
            continue
        found[current] = None
        if left == 0:
            continue
        if isinstance(current, _PROPAGATING):
            pending.extend((operand, left - 1) for operand in current.operands)
        elif isinstance(current, Select):
            pending.append((current.operands[0], left - 1))
    return found


def poison_sources(
    value: Value, known: Collection[Value] = (), depth: int = _DEPTH
) -> dict[Value, None]:
    """The values that may make `value` poison: none where it cannot be
    poison, the operands' sources for flag-free arithmetic, casts, compares
    and selects, those of the incoming values for a phi, and the value
    itself otherwise, with its operands' where it is poison where they are
    (flagged arithmetic); a value in `known` is a source of its own too. `sub
    i64 %x, %x` has the source `%x`, though it is 0 wherever it is not
    poison."""
    found: dict[Value, None] = {}
    phis: set[Phi] = set()
    pending = [(value, depth)]
    while pending:
        current, left = pending.pop()
        if current in found or not may_be_poison(current):
            continue
        if current in known:
            found[current] = None
            continue
        if isinstance(current, Phi) and left > 0:
            # A phi is poison where the value it takes is; a cycle adds
            # nothing.
            if current not in phis:
                phis.add(current)
                incoming = current.operands[0::2]
                pending.extend((value, left - 1) for value in incoming)
            continue
        if (
            left > 0
            and isinstance(current, Instruction)
            and _poison_only_from_operands(current)
        ):
            pending.extend((operand, left - 1) for operand in current.operands)
            continue
        found[current] = None
        if left > 0 and isinstance(current, _PROPAGATING):
            # Poison where a flag does not hold, and where an operand is.
            pending.extend((operand, left - 1) for operand in current.operands)
    return found


def poison_only_without_flags(value: Value) -> bool:
    """Whether `value` has poison-generating flags and would be poison only
    where an operand is without them: `add nsw i64 %x, 1` or `zext nneg
    i32 %x to i64`. A rewrite that clears them takes it out of
    `poison_sources()`, whose answer already holds its operands'."""
    if not isinstance(value, _PROPAGATING) or not isinstance(
        value, (*_PLAIN, *_SHIFTS)
    ):
        return False
    if not value.flags & POISON_FLAGS:
        return False
    if isinstance(value, _SHIFTS):
        amount = value.operands[1]
        bits = getattr(value.type, "bits", None)
        return (
            isinstance(amount, ConstantInt)
            and bits is not None
            and 0 <= amount.value < bits
        )
    return True


def undefined_if_poison(instruction: Instruction) -> list[Value]:
    """The operands of `instruction` that make it undefined behaviour where
    they are poison: a branch's or switch's condition, an argument for a
    `noundef` parameter and the callee of a call, the address of a memory
    access, and a divisor."""
    operands = instruction.operands
    if isinstance(instruction, Br):
        return [operands[0]] if len(operands) == 3 else []
    if isinstance(instruction, Switch):
        return [operands[0]]
    if isinstance(instruction, (Load, AtomicCmpXchg, AtomicRMW)):
        return [operands[0]]
    if isinstance(instruction, Store):
        return [operands[Store.OP_ptr]]
    if isinstance(instruction, (UDiv, SDiv, URem, SRem)):
        return [operands[1]]
    if isinstance(instruction, CallBase):
        found = [operands[0]]
        for argument, attributes in zip(
            instruction.arguments, instruction.argument_attributes, strict=False
        ):
            if _noundef(attributes):
                found.append(argument)
        return found
    return []


def assumed_not_poison(
    block: BasicBlock,
    dominators: DominatorTree[BasicBlock],
    cache: dict[BasicBlock, dict[Value, None]],
) -> dict[Value, None]:
    """The values that cannot be poison once `block` has run to its end:
    those whose poison makes an instruction of `block` or of a block that
    dominates it undefined behaviour (`undefined_if_poison()`), and what
    they propagate poison from. `cache` keeps the answer per block."""
    found = cache.get(block)
    if found is not None:
        return found
    chain: list[BasicBlock] = []
    current: BasicBlock | None = block
    while current is not None and current not in cache:
        chain.append(current)
        current = dominators.immediate_dominator(current)
    found = dict(cache[current]) if current is not None else {}
    for member in reversed(chain):
        for instruction in member.instructions:
            for operand in undefined_if_poison(instruction):
                found.update(propagates_poison_of(operand))
        cache[member] = dict(found)
    return cache[block]
