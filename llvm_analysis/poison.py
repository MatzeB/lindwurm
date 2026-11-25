"""Whether an LLVM IR value may be poison or undef, for rewrites that must
not add either.

`may_be_poison(value)` answers conservatively: False only for values known
to be neither, which are integer, floating-point and null constants, the
addresses of globals, `noundef` arguments and call results, `freeze`, and
arithmetic, casts, compares and selects of such values without
poison-generating flags (and shifts by a constant within the width). For

    define void @f(i64 noundef %n, i64 %m)

`%n`, `add i64 %n, 1` and `freeze i64 %m` are not poison; `%m` and
`add nsw i64 %n, 1` may be. LLVM's `isGuaranteedNotToBeUndefOrPoison()`
knows more: loads with `!noundef`, assumptions, and so on.

`poison_sources(value)` gives the values that may make `value` poison.
`propagates_poison_of(value)` gives the values whose poison makes `value`
poison: a branch on it is undefined behaviour where any of them is poison,
so code that such a branch dominates may take them as not poison
(LLVM's `programUndefinedIfPoison()`).
"""

from __future__ import annotations

from collections.abc import Collection

from llvm_ir.basic_block import Instruction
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
    CallBase,
    Freeze,
    GetElementPtr,
    ICmp,
    LShr,
    Mul,
    Or,
    Phi,
    PtrAdd,
    Select,
    SExt,
    Shl,
    Sub,
    Trunc,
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
    if isinstance(value, PtrAdd):
        return True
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
    if isinstance(value, CallBase):
        return not _noundef(value.return_attributes)
    if depth == 0 or not _poison_only_from_operands(value):
        return True
    return any(may_be_poison(operand, depth - 1) for operand in value.operands)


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
    itself otherwise; a value in `known` is a source of its own too. `sub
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
    return found
