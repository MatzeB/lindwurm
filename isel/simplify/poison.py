"""Poison, after LLVM's ValueTracking: which operations can create it, and
whether one value being poison makes another poison (impliesPoison)."""

from __future__ import annotations

from ir.ir import Operation, Value, value_block
from isel.generic_ops import (
    I_Alloca,
    I_AShr,
    I_Call,
    I_ICmp,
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
from mir.mifunction import MIFunction
from mir.mistate import type_state

from .context import Term, as_constant, constant_elements, property_flags, same

# The flags that make an operation poison on some inputs (LLVM's
# hasPoisonGeneratingFlags): a value carrying them is not a replacement for
# an operation without them.
POISON_FLAGS = FLAG_NUW | FLAG_NSW | FLAG_EXACT | FLAG_DISJOINT | FLAG_NNEG


def guaranteed_not_poison(term: Term) -> bool:
    """LLVM's isGuaranteedNotToBePoison as far as constants and `noundef`
    arguments go (the function's `defined_values`)."""
    constant = as_constant(term)
    if constant is None:
        if isinstance(term, Constant):
            return False
        function = value_block(term).parent
        return isinstance(function, MIFunction) and term in function.defined_values
    if isinstance(constant, UndefValue):
        return False
    lanes = constant_elements(constant)
    if lanes is None:
        return False
    return all(
        isinstance(lane, ConstantInt | ConstantPointerNull | ConstantFP | GlobalValue)
        for lane in lanes
    )


def _propagating_operands(operation: Operation) -> list[Value]:
    """The operands poison in which makes the result poison."""
    name = operation.name
    if name is I_Select:
        return [operation.operands[0].value]
    if name is I_Call or name is I_Alloca:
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


def can_create_poison(operation: Operation) -> bool:
    name = operation.name
    flags = property_flags(operation.properties)
    if name is I_ICmp:
        return bool(flags & FLAG_SAMESIGN)
    if name in (I_Shl, I_LShr, I_AShr, I_Call, I_UDiv, I_SDiv):
        return True
    return bool(flags & POISON_FLAGS)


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
