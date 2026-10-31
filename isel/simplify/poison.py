"""Poison, after LLVM's ValueTracking: which operations can create it, and
whether one value being poison makes another poison (impliesPoison)."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import (
    I_Alloca,
    I_AShr,
    I_BuiltinCall,
    I_Call,
    I_ExtractValue,
    I_Freeze,
    I_ICmp,
    I_InlineAsmCall,
    I_Load,
    I_LShr,
    I_SDiv,
    I_Select,
    I_Shl,
    I_UDiv,
)
from llvm_ir.constants import (
    Constant,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    PoisonValue,
    UndefValue,
)
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NNEG,
    FLAG_NSW,
    FLAG_NUW,
    FLAG_SAMESIGN,
)
from mir.mistate import type_state

from .context import (
    Term,
    as_constant,
    constant_elements,
    intrinsic,
    is_zero,
    property_flags,
    same,
)

# The flags that make an operation poison on some inputs (LLVM's
# hasPoisonGeneratingFlags): a value carrying them is not a replacement for
# an operation without them.
POISON_FLAGS = FLAG_NUW | FLAG_NSW | FLAG_EXACT | FLAG_DISJOINT | FLAG_NNEG


def guaranteed_not_poison(term: Term, depth: int = 0) -> bool:
    """LLVM's isGuaranteedNotToBePoison: fully defined constants, `noundef`
    arguments (g.noundef_argument()), `freeze`, and operations
    that cannot create poison of operands that are not poison."""
    constant = as_constant(term)
    if constant is not None:
        # Undef is not poison.
        if isinstance(constant, UndefValue):
            return not isinstance(constant, PoisonValue)
        lanes = constant_elements(constant)
        return lanes is not None and all(
            isinstance(lane, _DEFINED)
            or (isinstance(lane, UndefValue) and not isinstance(lane, PoisonValue))
            for lane in lanes
        )
    if isinstance(term, Constant):
        return False
    if g.noundef_argument(term):
        return True
    if depth >= 6:
        return False
    owner = term.owner
    if owner.name is I_Freeze:
        return True
    if not isinstance(owner, Operation) or owner.name in _OPAQUE:
        return False
    if can_create_poison(owner):
        return False
    return all(
        guaranteed_not_poison(operand.value, depth + 1)
        for operand in owner.operands
        if operand.value.type is not type_state
    )


_DEFINED = (ConstantInt, ConstantPointerNull, ConstantFP, GlobalValue)
# What may hold poison without creating it: memory, calls, block arguments.
_OPAQUE = frozenset(
    (I_Call, I_BuiltinCall, I_InlineAsmCall, I_Load, I_Alloca, I_ExtractValue)
)


def _propagating_operands(operation: Operation) -> list[Value]:
    """The operands poison in which makes the result poison."""
    name = operation.name
    if name is I_Select:
        return [operation.operands[0].value]
    if name in (I_Call, I_BuiltinCall, I_InlineAsmCall, I_Alloca):
        return []
    return [o.value for o in operation.operands if o.value.type is not type_state]


def directly_implies_poison(assumed: Term, term: Term, depth: int = 0) -> bool:
    """LLVM's directlyImpliesPoison."""
    if same(assumed, term):
        return True
    if depth >= 2 or isinstance(term, Constant):
        return False
    operation = term.owner
    if not isinstance(operation, Operation):
        return False
    return any(
        directly_implies_poison(assumed, value, depth + 1)
        for value in _propagating_operands(operation)
    )


def can_create_poison(operation: Operation, *, consider_flags: bool = True) -> bool:
    """LLVM's canCreatePoison; without `consider_flags` the poison flags of
    an operation and the poison arguments of ctlz, cttz and abs are left
    out."""
    name = operation.name
    flags = property_flags(operation)
    if name is I_ICmp:
        return bool(flags & FLAG_SAMESIGN)
    if name in (I_Call, I_InlineAsmCall):
        return True
    if name is I_BuiltinCall:
        return _call_can_create_poison(operation, consider_flags)
    if name in (I_Shl, I_LShr, I_AShr, I_UDiv, I_SDiv):
        return True
    return bool(flags & POISON_FLAGS)


# Intrinsics defined on every input that is not poison (canCreatePoison).
_TOTAL_INTRINSICS = frozenset(
    (
        "llvm.ctpop",
        "llvm.bswap",
        "llvm.bitreverse",
        "llvm.fshl",
        "llvm.fshr",
        "llvm.smax",
        "llvm.smin",
        "llvm.umax",
        "llvm.umin",
        "llvm.scmp",
        "llvm.ucmp",
        "llvm.sadd.with.overflow",
        "llvm.uadd.with.overflow",
        "llvm.ssub.with.overflow",
        "llvm.usub.with.overflow",
        "llvm.smul.with.overflow",
        "llvm.umul.with.overflow",
        "llvm.sadd.sat",
        "llvm.uadd.sat",
        "llvm.ssub.sat",
        "llvm.usub.sat",
    )
)


def _call_can_create_poison(call: Operation, consider_flags: bool) -> bool:
    found = intrinsic(call.results[0]) if call.results else None
    if found is None:
        return True
    name, arguments = found[0], found[1]
    if name in ("llvm.ctlz", "llvm.cttz", "llvm.abs"):
        if not consider_flags:
            return False
        return len(arguments) < 2 or not is_zero(arguments[1])
    return name not in _TOTAL_INTRINSICS


def implies_poison(assumed: Term, term: Term, depth: int = 0) -> bool:
    """LLVM's impliesPoison: whether `assumed` being poison makes `term`
    poison."""
    if guaranteed_not_poison(assumed):
        return True
    if directly_implies_poison(assumed, term):
        return True
    if depth >= 2 or isinstance(assumed, Constant):
        return False
    operation = assumed.owner
    if not isinstance(operation, Operation) or can_create_poison(operation):
        return False
    return all(
        implies_poison(value, term, depth + 1)
        for value in _propagating_operands(operation)
    )
