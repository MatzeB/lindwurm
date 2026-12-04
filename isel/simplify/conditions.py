"""Conditions: what one comparison or Boolean implies of another, and what
dominating branches and assumptions imply where an operation is.

`implied_comparison()` and `implied_value()` are LLVM's isImpliedCondition
for a comparison and for a Boolean value; they return True if the premise
(true, or false) implies the conclusion, False if it implies its inverse,
None if neither. `dominating_condition()` is getDomPredecessorCondition,
`implied_by_dominating_condition()` isImpliedByDomCondition, and
`implied_by_assumption()` what simplifyICmpWithDominatingAssume finds in an
`llvm.assume` that dominates the operation.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation, OperationName, Value
from isel.generic_ops import (
    BuiltinCallProperties,
    I_Add,
    I_And,
    I_Br,
    I_BuiltinCall,
    I_ICmp,
    I_LShr,
    I_Or,
    I_Select,
    I_UDiv,
)
from llvm_ir.constants import Constant
from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.types import IntegerType
from mir.mistate import type_state

from .constant_range import allowed_icmp_region, constant_range
from .context import (
    RECURSION_LIMIT,
    SimplifyContext,
    Term,
    as_constant,
    dominator_tree,
    intrinsic,
    intrinsic_base,
    is_zero,
    not_operand,
    producer,
    property_flags,
    property_predicate,
    same,
    scalar,
    splat,
    term_type,
)
from .predicates import (
    implied_by_matching,
    inverse,
    is_signed,
    swapped,
    true_when_equal,
)

MAX_DEPTH = 6


def dominating_condition(ctx: SimplifyContext) -> tuple[Value, bool] | None:
    """The condition the only way into the context block branched on, and
    whether it was true there; None without such a branch."""
    block = ctx.block
    if block is None or len(block.ins) != 1:
        return None
    edge = block.ins[0]
    source = edge.source
    branch = source.terminator()
    if branch.name is not I_Br or len(source.outs) != 2:
        return None
    true_edge, false_edge = source.outs
    if true_edge.dest is false_edge.dest:
        return None
    return branch.operands[0].value, edge is true_edge


def dominating_equal(ctx: SimplifyContext, left: Term, right: Term) -> bool:
    """Whether a dominating condition proves `left == right`, at the top
    level only: as LLVM's simplifyByDomEq, a recursive query gains nothing
    from it."""
    if ctx.recurse != RECURSION_LIMIT:
        return False
    return implied_by_dominating_condition(ctx, Predicate.EQ, left, right) is True


def comparison(
    term: Term, name: OperationName = I_ICmp
) -> tuple[Predicate, Value, Value] | None:
    """The predicate and operands of an `icmp` (or of the comparison
    `name`)."""
    operation = producer(term, name)
    if operation is None:
        return None
    predicate = property_predicate(operation)
    if predicate is None:
        return None
    first, second = (operand.value for operand in operation.operands)
    return predicate, first, second


def _logical(term: Term, conjunction: bool) -> tuple[Term, Term] | None:
    """The operands of an `and`/`or`, or of its select spelling."""
    name = I_And if conjunction else I_Or
    operation = producer(term, name)
    if operation is not None:
        first, second = (operand.value for operand in operation.operands)
        return first, second
    select = producer(term, I_Select)
    if select is None:
        return None
    condition, true_value, false_value = (operand.value for operand in select.operands)
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    if not isinstance(element, IntegerType) or element.bits != 1:
        return None
    if conjunction and is_zero(false_value):
        return condition, true_value
    if not conjunction and splat(true_value) == 1:
        return condition, false_value
    return None


def _is_true_predicate(predicate: Predicate, left: Term, right: Term) -> bool:
    """LLVM's isTruePredicate for SLE and ULE: structural facts."""
    if term_type(left) != term_type(right):
        return False
    if same(left, right):
        return true_when_equal(predicate)
    if predicate is Predicate.SLE:
        for name in (I_Add, I_Or):
            operation = producer(right, name)
            if operation is not None and same(operation.operands[0].value, left):
                constant = splat(operation.operands[1].value)
                typ = term_type(left)
                element = None if typ is None else scalar(typ)
                if constant is None or not isinstance(element, IntegerType):
                    continue
                if name is I_Add and not property_flags(operation) & FLAG_NSW:
                    continue
                return not constant >> (element.bits - 1)
        maximum = intrinsic(right)
        if (
            maximum is not None
            and maximum[0] == "llvm.smax"
            and same(maximum[1][0], left)
        ):
            return True
        minimum = intrinsic(left)
        return (
            minimum is not None
            and minimum[0] == "llvm.smin"
            and same(minimum[1][0], right)
        )
    assert predicate is Predicate.ULE
    addition = producer(right, I_Add)
    if (
        addition is not None
        and property_flags(addition) & FLAG_NUW
        and any(same(operand.value, left) for operand in addition.operands)
    ):
        return True
    disjunction = producer(right, I_Or)
    if disjunction is not None and any(
        same(operand.value, left) for operand in disjunction.operands
    ):
        return True
    maximum = intrinsic(right)
    if maximum is not None and maximum[0] == "llvm.umax" and same(maximum[1][0], left):
        return True
    shift = producer(left, I_LShr)
    if shift is not None and same(shift.operands[0].value, right):
        return True
    division = producer(left, I_UDiv)
    if division is not None and same(division.operands[0].value, right):
        divisor = splat(division.operands[1].value)
        if divisor is not None and divisor > 1:
            return True
    conjunction = producer(left, I_And)
    if conjunction is not None and any(
        same(operand.value, right) for operand in conjunction.operands
    ):
        return True
    minimum = intrinsic(left)
    if minimum is not None and minimum[0] == "llvm.umin" and same(minimum[1][0], right):
        return True
    left_add, right_add = producer(left, I_Add), producer(right, I_Add)
    if (
        left_add is not None
        and right_add is not None
        and property_flags(left_add) & FLAG_NUW
        and property_flags(right_add) & FLAG_NUW
        and same(left_add.operands[0].value, right_add.operands[0].value)
    ):
        first, second = (
            splat(left_add.operands[1].value),
            splat(right_add.operands[1].value),
        )
        return first is not None and second is not None and first <= second
    return False


def _implied_operands(
    predicate: Predicate, left: Term, right: Term, other_left: Term, other_right: Term
) -> bool | None:
    """LLVM's isImpliedCondOperands: `predicate left right` implies
    `predicate other_left other_right`."""
    if predicate in (Predicate.SLT, Predicate.SLE):
        if _is_true_predicate(Predicate.SLE, other_left, left) and _is_true_predicate(
            Predicate.SLE, right, other_right
        ):
            return True
    elif predicate in (Predicate.SGT, Predicate.SGE):
        if _is_true_predicate(Predicate.SLE, left, other_left) and _is_true_predicate(
            Predicate.SLE, other_right, right
        ):
            return True
    elif predicate in (Predicate.ULT, Predicate.ULE):
        if _is_true_predicate(Predicate.ULE, other_left, left) and _is_true_predicate(
            Predicate.ULE, right, other_right
        ):
            return True
    elif predicate in (Predicate.UGT, Predicate.UGE) and (
        _is_true_predicate(Predicate.ULE, left, other_left)
        and _is_true_predicate(Predicate.ULE, other_right, right)
    ):
        return True
    return None


def _implied_comparisons(
    ctx: SimplifyContext,
    premise: tuple[Predicate, Term, Term],
    conclusion: tuple[Predicate, Term, Term],
    premise_true: bool,
) -> bool | None:
    """LLVM's isImpliedCondICmps."""
    left_predicate, l0, l1 = premise
    right_predicate, r0, r1 = conclusion
    if not premise_true:
        left_predicate = inverse(left_predicate)
    # Normalize a common operand to l0/r0.
    if same(l0, r1):
        r0, r1 = r1, r0
        right_predicate = swapped(right_predicate)
    if same(r0, l1):
        l0, l1 = l1, l0
        left_predicate = swapped(left_predicate)
    if same(l1, r1) and (not same(l0, r0) or as_constant(l0) is not None):
        l0, l1 = l1, l0
        left_predicate = swapped(left_predicate)
        r0, r1 = r1, r0
        right_predicate = swapped(right_predicate)
    if same(l0, r0) and (splat(l1) is not None or splat(r1) is not None):
        typ = term_type(l1)
        element = None if typ is None else scalar(typ)
        if isinstance(element, IntegerType):
            left_range = constant_range(
                ctx, l1, is_signed(left_predicate), MAX_DEPTH - 1
            )
            right_range = constant_range(
                ctx, r1, is_signed(right_predicate), MAX_DEPTH - 1
            )
            region = allowed_icmp_region(left_predicate, left_range)
            if region.icmp(right_predicate, right_range):
                return True
            if region.icmp(inverse(right_predicate), right_range):
                return False
            if splat(l1) is not None and splat(r1) is not None:
                return None
    if same(l0, r0) and same(l1, r1):
        return implied_by_matching(left_predicate, right_predicate)
    # L0 = R0 = L1 + R1: L0 >=u L1 implies R0 >=u R1, L0 <u L1 R0 <u R1
    if (
        same(l0, r0)
        and left_predicate in (Predicate.ULT, Predicate.UGE)
        and right_predicate in (Predicate.ULT, Predicate.UGE)
    ):
        addition = producer(l0, I_Add)
        if addition is not None:
            first, second = (operand.value for operand in addition.operands)
            if (same(first, l1) and same(second, r1)) or (
                same(first, r1) and same(second, l1)
            ):
                return left_predicate is right_predicate
    if left_predicate is right_predicate:
        return _implied_operands(left_predicate, l0, l1, r0, r1)
    return None


def implied_comparison(
    ctx: SimplifyContext,
    premise: Term,
    predicate: Predicate,
    left: Term,
    right: Term,
    premise_true: bool,
    depth: int = 0,
) -> bool | None:
    """Whether `premise` (true if `premise_true`, else false) implies
    `icmp predicate left, right`; LLVM's isImpliedCondition."""
    if depth >= MAX_DEPTH:
        return None
    premise_comparison = comparison(premise)
    if premise_comparison is not None:
        return _implied_comparisons(
            ctx, premise_comparison, (predicate, left, right), premise_true
        )
    # A true and, or a false or, has both of its operands so.
    parts = _logical(premise, conjunction=premise_true)
    if parts is not None:
        for part in parts:
            result = implied_comparison(
                ctx, part, predicate, left, right, premise_true, depth + 1
            )
            if result is not None:
                return result
    return None


def implied_value(
    ctx: SimplifyContext,
    premise: Term,
    conclusion: Term,
    premise_true: bool = True,
    depth: int = 0,
) -> bool | None:
    """Whether `premise` implies the Boolean `conclusion`; LLVM's
    isImpliedCondition of two values."""
    if same(premise, conclusion):
        return premise_true
    invert = False
    negated = not_operand(conclusion)
    if negated is not None:
        if same(premise, negated):
            return not premise_true
        conclusion, invert = negated, True
    conclusion_comparison = comparison(conclusion)
    if conclusion_comparison is not None:
        result = implied_comparison(
            ctx, premise, *conclusion_comparison, premise_true, depth
        )
        return None if result is None else result != invert
    if depth >= MAX_DEPTH:
        return None
    parts = _logical(conclusion, conjunction=False)
    if parts is not None:
        for part in parts:
            if implied_value(ctx, premise, part, premise_true, depth + 1) is True:
                return not invert
    parts = _logical(conclusion, conjunction=True)
    if parts is not None:
        for part in parts:
            if implied_value(ctx, premise, part, premise_true, depth + 1) is False:
                return invert
    return None


def implied_by_dominating_condition(
    ctx: SimplifyContext, predicate: Predicate, left: Term, right: Term
) -> bool | None:
    """LLVM's isImpliedByDomCondition."""
    condition = dominating_condition(ctx)
    if condition is None:
        return None
    value, is_true = condition
    return implied_comparison(ctx, value, predicate, left, right, is_true)


# The operations whose operands `_is_true_predicate()` looks through: what
# relates two compared values other than their being the same.
_RELATING = (I_Add, I_Or, I_And, I_LShr, I_UDiv)
_RELATING_INTRINSICS = ("llvm.smax", "llvm.smin", "llvm.umax", "llvm.umin")


def _relating_operands(term: Term) -> list[Value] | None:
    """The operands of the operation defining `term` through which it can be
    related to another value, None if it has no such operation."""
    if isinstance(term, Constant):
        return None
    owner = term.owner
    if owner.name in _RELATING:
        assert isinstance(owner, Operation)
        return [operand.value for operand in owner.operands]
    found = intrinsic(term)
    if found is not None and found[0] in _RELATING_INTRINSICS:
        return list(found[1])
    return None


def _keys(term: Term) -> list[Value]:
    """The values that relate `term` to a compared value of another
    comparison, constants left out: itself and the operands of what defines
    it (`_relating_operands()`)."""
    if as_constant(term) is not None:
        return []
    keys = [term] if isinstance(term, Value) else []
    keys.extend(
        operand
        for operand in _relating_operands(term) or ()
        if as_constant(operand) is None
    )
    return keys


@dataclass(slots=True)
class AssumptionIndex:
    """The result-less assume calls of a function, in function order, and
    for each value what assumption compares it, so that a comparison looks
    only at the assumptions that can imply something of it
    (`implied_by_assumption()`).

    A premise implies a conclusion only through compared values that are
    the same, or related by `_is_true_predicate()` through the operands of
    what defines one of them, and through two such relations at once if
    only constants relate them. So an assumption is a candidate for a
    comparison if one of its comparisons shares a non-constant key
    (`_keys()`) with it; or always, if one of its comparisons is of two
    constants, or compares a value whose relating operation has a constant
    operand. For example `assume(icmp ult %n, 16)` is filed under `%n`
    only, and `icmp ult %m, 16` does not look at it.

    The keys are read from the MIR, which the simplification changes: it
    calls `assumption_replaced()` with each value it replaces, and an
    assumption whose keys were read through that value is filed again.
    The assume calls themselves are never replaced."""

    assumptions: tuple[Operation, ...]
    # Per assumption, by its number: the keys it is filed under, and the
    # values its keys were read through.
    keys: list[list[Value]] = field(default_factory=list)
    reads: list[list[Value]] = field(default_factory=list)
    by_key: dict[Value, set[int]] = field(default_factory=dict)
    always: set[int] = field(default_factory=set)
    readers: dict[Value, set[int]] = field(default_factory=dict)

    def __post_init__(self) -> None:
        for number in range(len(self.assumptions)):
            self.keys.append([])
            self.reads.append([])
            self._file(number)

    def _file(self, number: int) -> None:
        keys, reads = self.keys[number], self.reads[number]
        always = False
        for leaf in _premise_leaves(_condition(self.assumptions[number]), reads):
            constants = 0
            for operand in leaf:
                reads.append(operand)
                if as_constant(operand) is not None:
                    constants += 1
                    continue
                relating = _relating_operands(operand)
                if relating is not None:
                    reads.extend(relating)
                    always |= any(as_constant(value) is not None for value in relating)
                keys.extend(_keys(operand))
            always |= constants == 2
        for key in keys:
            self.by_key.setdefault(key, set()).add(number)
        for value in reads:
            self.readers.setdefault(value, set()).add(number)
        if always:
            self.always.add(number)

    def replaced(self, value: Value) -> None:
        """File again the assumptions whose keys were read through
        `value`, which the simplification replaced."""
        numbers = self.readers.pop(value, None)
        if numbers is None:
            return
        for number in sorted(numbers):
            for key in self.keys[number]:
                filed = self.by_key.get(key)
                if filed is not None:
                    filed.discard(number)
            for read in self.reads[number]:
                readers = self.readers.get(read)
                if readers is not None:
                    readers.discard(number)
            self.always.discard(number)
            self.keys[number] = []
            self.reads[number] = []
            self._file(number)

    def candidates(self, left: Term, right: Term) -> list[Operation]:
        """The assumptions that may imply something of a comparison of
        `left` and `right`, in function order."""
        numbers = set(self.always)
        for key in (*_keys(left), *_keys(right)):
            numbers.update(self.by_key.get(key, ()))
        return [self.assumptions[number] for number in sorted(numbers)]


def _condition(assumption: Operation) -> Value:
    """The condition of an assume call; the call may thread state or not."""
    return next(
        operand.value
        for operand in assumption.operands
        if operand.value.type is not type_state
    )


def _premise_leaves(
    term: Term, reads: list[Value], depth: int = 0
) -> list[tuple[Value, Value]]:
    """The compared values of the comparisons `implied_comparison()` reaches
    in `term` when it is true, and in `reads` the values it reads on the
    way there."""
    if depth >= MAX_DEPTH:
        return []
    if isinstance(term, Value):
        reads.append(term)
        owner = term.owner
        if isinstance(owner, Operation) and owner.name is not I_ICmp:
            reads.extend(operand.value for operand in owner.operands)
    found = comparison(term)
    if found is not None:
        return [found[1:]]
    parts = _logical(term, conjunction=True)
    if parts is None:
        return []
    return [leaf for part in parts for leaf in _premise_leaves(part, reads, depth + 1)]


def assumption_index(ctx: SimplifyContext) -> AssumptionIndex:
    """Index the result-less assume calls once, in function order."""
    if ctx.assumptions is None:
        ctx.assumptions = AssumptionIndex(
            tuple(
                operation
                for block in ctx.function
                for operation in block.operations
                if operation.name is I_BuiltinCall
                and not operation.results
                and intrinsic_base(operation.props(BuiltinCallProperties).callee_name)
                == "llvm.assume"
            )
            if ctx.function is not None
            else ()
        )
    return ctx.assumptions


def assumption_replaced(ctx: SimplifyContext, value: Value) -> None:
    """Tell the assumption index, if there is one, that the simplification
    replaced `value`."""
    if ctx.assumptions is not None:
        ctx.assumptions.replaced(value)


def _valid_for_context(ctx: SimplifyContext, assumption: Operation) -> bool:
    """LLVM's isValidAssumeForContext, as far as the MIR knows positions:
    the assumption comes before the operation in its block, or its block
    strictly dominates the operation's."""
    block = ctx.block
    if block is None:
        return False
    if assumption.block is block:
        position = ctx.position
        if position is None or position.block is not block:
            return False
        operations = block.operations
        return operations.index(assumption) < operations.index(position)
    tree = dominator_tree(ctx)
    if tree is None or not tree.is_reachable(block):
        return False
    return tree.strictly_dominates(assumption.block, block)


def implied_by_assumption(
    ctx: SimplifyContext, predicate: Predicate, left: Term, right: Term
) -> bool | None:
    """What a dominating `llvm.assume` implies of `icmp predicate left,
    right` (simplifyICmpWithDominatingAssume)."""
    if as_constant(left) is not None and as_constant(right) is not None:
        return None
    for assumption in assumption_index(ctx).candidates(left, right):
        if not _valid_for_context(ctx, assumption):
            continue
        condition = _condition(assumption)
        result = implied_comparison(ctx, condition, predicate, left, right, True)
        if result is not None:
            return result
    return None
