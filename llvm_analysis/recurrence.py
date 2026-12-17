"""Add recurrences of one loop, the part of ScalarEvolution that loop strength
reduction needs.

`Recurrences(header, blocks)` describes integer and pointer values of the loop
with header `header` and blocks `blocks` (nested loops included) as

    {start,+,step}      the value start + k * step in iteration k,

where `start` and `step` are `Linear` forms `constant + sum(factor * term)`
over loop-invariant terms. `LoopRecurrences` holds the analyses of all loops
of a function; a recurrence of an enclosing loop is a `Rec` term there, and
forms are kept in SCEV's canonical shape: a sum with such a recurrence is
that recurrence with the rest folded into its start, as far as the rest does
not vary in its loop. A step of zero describes an invariant value. All
arithmetic is modulo 2^bits of the value's width, so every description is
exact for every input without reasoning about overflow. The analysis opens:

- header phis whose values on entry agree and whose back-edge values add an
  invariant to the phi, and a phi that takes on another recurrence one
  iteration late;
- `add`, `sub`, `or disjoint`, `PtrAdd`, and `mul`/`shl` by a constant;
- `smax`/`umax`/`smin`/`umin` of invariants, from the intrinsics and from
  `select`s of compares, as `MinMax` terms;
- `mul` of an invariant with anything: a recurrence takes the invariant
  into its start and step, and a product of invariants is a `Product` term,
  a sum among its factors staying whole, the way SCEV builds them; sums
  take common factors out of products as SCEV's do;
- a phi that is no header phi, where all its incoming values have the
  same description;
- `trunc`, and `ptrtoint` unless the pointer is non-integral; `xor` with all
  ones (-1, `true` for `i1`) as a negation;
- `udiv` and `lshr` by a constant and `and` with a run of ones, of
  invariants, as `Quotient` terms the way SCEV builds them;
- `sext`/`zext` where the operand is computed with `nsw`/`nuw` arithmetic
  from counters whose updates carry the same flag: a wrapped value is then
  poison, and anything may replace poison. A counter the exit test keeps
  below the sign bit sign-extends as it zero-extends. The extension of an
  invariant is an `Extended` term;
- a constant byte offset from a pointer constant, the `PtrAddConstantExpr`
  of GEP lowering: the pointer plus the offset, as SCEV folds a constant
  `getelementptr`.

Instructions outside the loop are described by their operands as well, as
SCEV folds them: before the loop that makes invariant expressions of the
values they compute from, after it the recurrence at the exit. Extending
such an instruction extends what it computes, the extension of a sum where
no flag lets it distribute.

A pointer value has a `base`, the one pointer term that is not scaled, as
SCEV's pointer base: pointer arithmetic adds integers to it, and only the
difference of two pointers with the same base is an integer. Other terms are
integers: values defined outside the loop, constants other than integers,
and `Extended` values; a pointer among them stands for its `ptrtoint`, and a
term wider than its form is read truncated.

Any other instruction of the loop is opaque, as SCEV's `SCEVUnknown`: a term
of its own, or the base of a pointer, that stands for its value in the
current iteration. `describe_any()` gives such sums, `x + {0,+,1}` with `x`
a load of the loop, as SCEV has them; `describe()` returns None for them and
for what the analysis cannot express, and `varies()` tells them apart. A
step never takes such a term. The design is in doc/strength_reduction.md.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field

from llvm_analysis.loops import LoopBlocks
from llvm_analysis.poison import may_be_poison
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt, ConstantPointerNull, PtrAddConstantExpr
from llvm_ir.identity import IdentityKey, identity_key
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NSW,
    FLAG_NUW,
    Add,
    And,
    Call,
    ICmp,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrAdd,
    PtrToInt,
    Select,
    SExt,
    Shl,
    Sub,
    Trunc,
    UDiv,
    Xor,
    ZExt,
)
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_ir.values import Value

POINTER_BITS = 64


def wrap(value: int, bits: int) -> int:
    """`value` modulo 2^bits as a signed number, as `ConstantInt` holds it
    for widths above 1; `i1 true` is -1 here and 1 in a `ConstantInt`."""
    mask = (1 << bits) - 1
    value &= mask
    return value - (1 << bits) if value >> (bits - 1) else value


# The forms below nest and share subterms, so a long chain of arithmetic is a
# DAG whose tree is exponential in its depth. Each class therefore caches its
# hash, the value the generated `__hash__` gives: that one walks the whole
# tree on every call before Python 3.14, which caches tuple hashes. Equality
# stays generated; tuple comparison skips identical shared subterms.


@dataclass(slots=True, frozen=True)
class Extended:
    """`value` sign- or zero-extended to `bits`: a term of its own. The
    value may be a `Linear` form, an extension SCEV cannot push into a sum;
    only strength reduction makes those."""

    value: Value | Linear
    signed: bool
    bits: int
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.value, self.signed, self.bits))
            object.__setattr__(self, "_hash", value)
        return value


@dataclass(slots=True, frozen=True)
class Rec:
    """`{start,+,step}` of the loop with header `header`, as a term of the
    forms of a loop nested in it."""

    header: BasicBlock
    start: Linear
    step: Linear
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.header, self.start, self.step))
            object.__setattr__(self, "_hash", value)
        return value


@dataclass(slots=True, frozen=True)
class Quotient:
    """`numerator /u divisor`, an invariant quotient by a constant: SCEV's
    `SCEVUDivExpr`, made from `udiv`, `lshr` and masks."""

    numerator: Linear
    divisor: int
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.numerator, self.divisor))
            object.__setattr__(self, "_hash", value)
        return value


@dataclass(slots=True, frozen=True)
class MinMax:
    """The maximum or minimum of two or more invariant `operands` of width
    `bits`: `kind` is "smax", "umax", "smin" or "umin", SCEV's
    `SCEVMinMaxExpr`, from the intrinsics and from `select`s of compares."""

    kind: str
    bits: int
    operands: tuple[Linear, ...]
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.kind, self.bits, self.operands))
            object.__setattr__(self, "_hash", value)
        return value


type Factor = Value | Extended | Quotient | MinMax | Linear


@dataclass(slots=True, frozen=True)
class Product:
    """The product of two or more `factors` of width `bits`, none of them a
    constant: SCEV's `SCEVMulExpr` of opaque operands. A sum stays one
    factor, as SCEV multiplies out a sum only by a constant; a factor of
    another width is a one-term `Linear` of this one."""

    bits: int
    factors: tuple[Factor, ...]
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.bits, self.factors))
            object.__setattr__(self, "_hash", value)
        return value


type Term = Value | Extended | Rec | Quotient | Product | MinMax


@dataclass(slots=True, frozen=True)
class Linear:
    """`constant + sum(factor * term)` modulo 2^bits.

    Terms are in the order of the `Recurrences` that made the form, without
    zero factors, so equal forms of one analysis compare equal."""

    bits: int
    constant: int = 0
    terms: tuple[tuple[Term, int], ...] = ()
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.bits, self.constant, self.terms))
            object.__setattr__(self, "_hash", value)
        return value

    def is_constant(self) -> bool:
        return not self.terms

    def is_zero(self) -> bool:
        return not self.terms and self.constant == 0


@dataclass(slots=True, frozen=True)
class Expression:
    """`{base + start,+,step}` of `type`: base + start + k * step in
    iteration k. Only a pointer has a base; it may lack one, as `null` does."""

    type: Type
    start: Linear
    step: Linear
    base: Value | None = None
    _hash: int | None = field(default=None, init=False, repr=False, compare=False)

    def __hash__(self) -> int:
        value = self._hash
        if value is None:
            value = hash((self.type, self.start, self.step, self.base))
            object.__setattr__(self, "_hash", value)
        return value

    def is_invariant(self) -> bool:
        return self.step.is_zero()

    def is_constant(self) -> bool:
        return self.is_invariant() and self.start.is_constant()


def _all_ones(value: Value) -> bool:
    return isinstance(value, ConstantInt) and value.is_all_ones()


type Guards = dict[Value, tuple[int, int]]
type _RangeKey = tuple[IdentityKey[Term], bool, IdentityKey[Guards] | None]


def _unsigned_maximum(
    value: Value, guards: Guards | None = None, depth: int = 0
) -> int | None:
    """An upper bound of `value` read as unsigned, where the instructions
    computing it say so (a constant, a mask, an or, a zero extension, a
    shift or quotient to the right) or `guards` do."""
    if isinstance(value, ConstantInt):
        bits = type_bits(value.type)
        assert bits is not None
        return value.value % (1 << bits)
    guarded = guards.get(value) if guards else None
    own = _instruction_maximum(value, guards, depth)
    if guarded is None:
        return own
    return guarded[1] if own is None else min(own, guarded[1])


def _instruction_maximum(value: Value, guards: Guards | None, depth: int) -> int | None:
    if depth > 8 or not isinstance(value, Instruction):
        return None
    bits = type_bits(value.type)
    if bits is None:
        return None
    if isinstance(value, ZExt):
        inner = type_bits(value.operands[0].type)
        assert inner is not None
        return (1 << inner) - 1
    if isinstance(value, And):
        bounds = [_unsigned_maximum(op, guards, depth + 1) for op in value.operands]
        known = [bound for bound in bounds if bound is not None]
        return min(known) if known else None
    if isinstance(value, Or):
        # No bit above the highest of either operand gets set.
        ranges = [_own_range(op, False, guards, depth + 1) for op in value.operands]
        if any(known is None or known[1] == (1 << bits) - 1 for known in ranges):
            return None
        return (1 << max(known[1].bit_length() for known in ranges if known)) - 1
    rhs = value.operands[1] if len(value.operands) == 2 else None
    if isinstance(value, (LShr, UDiv)) and isinstance(rhs, ConstantInt):
        divisor = rhs.value % (1 << bits)
        if isinstance(value, LShr):
            if divisor >= bits:
                return None
            divisor = 1 << divisor
        if divisor == 0:
            return None
        inner_maximum = _unsigned_maximum(value.operands[0], guards, depth + 1)
        if inner_maximum is None:
            inner_maximum = (1 << bits) - 1
        return inner_maximum // divisor
    return None


def _fits(low: int, high: int, bits: int, signed: bool) -> bool:
    if signed:
        return -(1 << (bits - 1)) <= low and high < 1 << (bits - 1)
    return low >= 0 and high < 1 << bits


def _full_range(bits: int, signed: bool) -> tuple[int, int]:
    if signed:
        return -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    return 0, (1 << bits) - 1


def _own_range(
    value: Value, signed: bool, guards: Guards | None = None, depth: int = 0
) -> tuple[int, int] | None:
    """The values an opaque value can have, as its own type, where the
    instruction computing it or `guards` narrow them: masks, extensions,
    shifts and quotients, and a phi the union of its inputs."""
    bits = type_bits(value.type)
    if bits is None or isinstance(value.type, PointerType):
        return None
    if isinstance(value, ConstantInt):
        number = wrap(value.value, bits) if signed else value.value % (1 << bits)
        return number, number
    if isinstance(value, Phi) and depth < 4 and value.operands:
        # Guards hold for values as they are where the loop is entered; an
        # incoming value may be one of an earlier iteration of a loop the
        # phi heads, which they say nothing about.
        ranges = [
            _own_range(incoming, signed, None, depth + 1)
            for incoming in value.operands[0::2]
            if incoming is not value
        ]
        if ranges and all(r is not None for r in ranges):
            low = min(r[0] for r in ranges if r is not None)
            high = max(r[1] for r in ranges if r is not None)
            # Guards hold unsigned intervals.
            guarded = guards.get(value) if guards else None
            if guarded is not None and (not signed or low >= 0):
                low, high = max(low, guarded[0]), min(high, guarded[1])
                if low > high:
                    return guarded
            return low, high
    if (
        signed
        and isinstance(value, And)
        and isinstance(value.operands[1], ConstantInt)
        and value.operands[1].value < 0
    ):
        # Known zero low bits keep the largest value below the sign bit.
        mask = value.operands[1].value % (1 << bits)
        low_zeros = (mask & -mask).bit_length() - 1
        return -(1 << (bits - 1)), (1 << (bits - 1)) - (1 << low_zeros)
    guarded = guards.get(value) if guards else None
    maximum = _unsigned_maximum(value, guards, depth)
    if maximum is not None and maximum < 1 << (bits - 1):
        return (guarded[0] if guarded else 0), maximum
    if guarded is not None and not signed:
        return guarded
    if isinstance(value, SExt):
        inner = type_bits(value.operands[0].type)
        assert inner is not None
        if signed:
            return _full_range(inner, True)
    return _full_range(bits, signed)


def _apply_guard(guards: Guards, condition: ICmp, holds: bool) -> None:
    """Narrow `guards` by `condition`, which holds or not: a compare of an
    opaque value plus a constant with a constant."""
    predicate = condition.pred if holds else _INVERSE[condition.pred]
    lhs, rhs = condition.operands
    if isinstance(lhs, ConstantInt) and not isinstance(rhs, ConstantInt):
        lhs, rhs = rhs, lhs
        predicate = _SWAPPED[predicate]
    if not isinstance(rhs, ConstantInt) or isinstance(lhs, ConstantInt):
        return
    bits = type_bits(lhs.type)
    if bits is None or isinstance(lhs.type, PointerType):
        return
    offset = 0
    value = lhs
    if isinstance(value, Add) and isinstance(value.operands[1], ConstantInt):
        offset = value.operands[1].value
        value = value.operands[0]
    modulus = 1 << bits
    signed = predicate in (Predicate.SLT, Predicate.SLE, Predicate.SGT, Predicate.SGE)
    bound = wrap(rhs.value, bits) if signed else rhs.value % modulus
    low, high = _full_range(bits, signed)
    if predicate in (Predicate.ULT, Predicate.SLT):
        high = bound - 1
    elif predicate in (Predicate.ULE, Predicate.SLE):
        high = bound
    elif predicate in (Predicate.UGT, Predicate.SGT):
        low = bound + 1
    elif predicate in (Predicate.UGE, Predicate.SGE):
        low = bound
    elif predicate is Predicate.EQ:
        low = high = bound
    elif predicate is Predicate.NE and offset == 0 and not signed:
        # Only narrows an interval that ends at the constant.
        known = guards.get(value)
        if known is None:
            maximum = _unsigned_maximum(value)
            if maximum is None:
                return
            known = (0, maximum)
        first, last = known
        if bound == first:
            first += 1
        elif bound == last:
            last -= 1
        if first <= last:
            guards[value] = (first, last)
        return
    else:
        return
    if low > high:
        return
    # The interval of `value + offset`, shifted back, as unsigned.
    first = (low - offset) % modulus
    last = (high - offset) % modulus
    if high - low >= modulus - 1 or first > last:
        return
    known = guards.get(value)
    if known is not None:
        first, last = max(first, known[0]), min(last, known[1])
        if first > last:
            return
    guards[value] = (first, last)


def _exit_count(
    analysis: Recurrences, block: BasicBlock, blocks: set[BasicBlock]
) -> int | None:
    """How often the loop can go on before the exit test of `block` leaves
    it, where the test compares a counter with a constant step against a
    bound of known range."""
    branch = block.terminator()
    if len(branch.operands) != 3:
        return None
    condition, if_true, if_false = branch.operands
    if not isinstance(condition, ICmp):
        return None
    exits_if_true = if_true not in blocks
    if exits_if_true == (if_false not in blocks):
        return None
    lhs, rhs = condition.operands
    predicate = condition.pred
    left = analysis.describe(lhs)
    right = analysis.describe(rhs)
    if left is None or right is None:
        return None
    if left.is_invariant() and not right.is_invariant():
        left, right = right, left
        lhs, rhs = rhs, lhs
        predicate = _SWAPPED[predicate]
    if left.is_invariant() or not right.is_invariant():
        return None
    if left.base is not None or right.base is not None:
        return None
    if left.start.terms or left.step.terms:
        return None
    # The condition under which the loop goes on.
    if exits_if_true:
        predicate = _INVERSE[predicate]
    bits = left.start.bits
    signed = predicate in (Predicate.SLT, Predicate.SLE, Predicate.SGT, Predicate.SGE)
    manager = analysis.manager
    bound = manager.value_range(right.start, signed, analysis.header)
    # A guard on the bound itself narrows it further.
    guarded = manager.guards(analysis.header).get(rhs)
    if guarded is not None and not signed:
        if bound is None:
            bound = guarded
        else:
            bound = (max(bound[0], guarded[0]), min(bound[1], guarded[1]))
    if bound is None or bound[0] > bound[1]:
        return None
    start = left.start.constant
    step = left.step.constant
    if not signed:
        start %= 1 << bits
    if predicate is Predicate.NE:
        # Goes on until the counter meets the bound; exact only with unit
        # steps, which cannot pass it.
        if step not in (1, -1):
            if bound[0] != bound[1] or (bound[0] - start) % step:
                return None
            count = (bound[0] - start) // step
            return count if count >= 0 else None
        distances = [(b - start) * step for b in bound]
        if min(distances) < 0:
            return None
        return max(distances)
    rising = predicate in (Predicate.SLT, Predicate.SLE, Predicate.ULT, Predicate.ULE)
    falling = predicate in (Predicate.SGT, Predicate.SGE, Predicate.UGT, Predicate.UGE)
    inclusive = predicate in (
        Predicate.SLE,
        Predicate.ULE,
        Predicate.SGE,
        Predicate.UGE,
    )
    if rising and step > 0:
        limit = bound[1] + (1 if inclusive else 0)
        count = -((start - limit) // step)
    elif falling and step < 0:
        limit = bound[0] - (1 if inclusive else 0)
        count = -((limit - start) // -step)
    else:
        return None
    count = max(count, 0)
    # The counter must not wrap on the way to the first value that fails
    # the test, which a step other than one may take past the bound.
    end = start + count * step
    if not _fits(min(start, end), max(start, end), bits, signed):
        return None
    return count


def _dominates_latches(
    block: BasicBlock,
    header: BasicBlock,
    latches: list[BasicBlock],
    blocks: set[BasicBlock],
) -> bool:
    """Whether every path through the loop from `header` to one of its
    `latches` passes `block`."""
    if block is header:
        return True
    seen = {header, block}
    stack = [header]
    while stack:
        current = stack.pop()
        for successor in current.successors():
            if successor in blocks and successor not in seen:
                if successor in latches:
                    return False
                seen.add(successor)
                stack.append(successor)
    return True


_SWAPPED = {
    Predicate.EQ: Predicate.EQ,
    Predicate.NE: Predicate.NE,
    Predicate.SLT: Predicate.SGT,
    Predicate.SGT: Predicate.SLT,
    Predicate.SLE: Predicate.SGE,
    Predicate.SGE: Predicate.SLE,
    Predicate.ULT: Predicate.UGT,
    Predicate.UGT: Predicate.ULT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}
_INVERSE = {
    Predicate.EQ: Predicate.NE,
    Predicate.NE: Predicate.EQ,
    Predicate.SLT: Predicate.SGE,
    Predicate.SGE: Predicate.SLT,
    Predicate.SGT: Predicate.SLE,
    Predicate.SLE: Predicate.SGT,
    Predicate.ULT: Predicate.UGE,
    Predicate.UGE: Predicate.ULT,
    Predicate.UGT: Predicate.ULE,
    Predicate.ULE: Predicate.UGT,
}


def type_bits(type: Type) -> int | None:
    if isinstance(type, IntegerType):
        return type.bits
    if isinstance(type, PointerType):
        return POINTER_BITS
    return None


def _factor_order(factor: Factor) -> int:
    """SCEV's order of complexity among the operands of a product:
    extensions, sums, quotients, recurrences, opaque values."""
    if isinstance(factor, Extended):
        return 0
    if isinstance(factor, Linear):
        return 3 if any(isinstance(term, Rec) for term, _ in factor.terms) else 1
    if isinstance(factor, Quotient):
        return 2
    return 4


_MIN_MAX_INTRINSICS = ("llvm.smax.", "llvm.umax.", "llvm.smin.", "llvm.umin.")

_MIN_MAX_PREDICATES = {
    Predicate.SGT: "smax",
    Predicate.SGE: "smax",
    Predicate.UGT: "umax",
    Predicate.UGE: "umax",
    Predicate.SLT: "smin",
    Predicate.SLE: "smin",
    Predicate.ULT: "umin",
    Predicate.ULE: "umin",
}

_OPPOSITE = {"smax": "smin", "smin": "smax", "umax": "umin", "umin": "umax"}


def _min_max(value: Instruction) -> tuple[str, Value, Value] | None:
    """A minimum or maximum: a call of the intrinsics, or `select` of a
    compare of the two values, as SCEV recognizes them."""
    if isinstance(value, Call) and len(value.operands) == 3:
        name = getattr(value.operands[0], "name", None)
        if isinstance(name, str) and name.startswith(_MIN_MAX_INTRINSICS):
            return name[5:9], value.operands[1], value.operands[2]
        return None
    if not isinstance(value, Select):
        return None
    compare, if_true, if_false = value.operands
    if not isinstance(compare, ICmp):
        return None
    kind = _MIN_MAX_PREDICATES.get(compare.pred)
    if kind is None:
        return None
    lhs, rhs = compare.operands
    if if_true is lhs and if_false is rhs:
        return kind, lhs, rhs
    if if_true is rhs and if_false is lhs:
        return _OPPOSITE[kind], lhs, rhs
    return None


def _mentions(linear: Linear, wanted: Term | Value) -> bool:
    """Whether `wanted` occurs in `linear`, nested in other terms too."""
    for term, _ in linear.terms:
        if term == wanted:
            return True
        inner: list[Linear] = []
        if isinstance(term, Rec):
            inner = [term.start, term.step]
        elif isinstance(term, Quotient):
            inner = [term.numerator]
        elif isinstance(term, MinMax):
            inner = list(term.operands)
        elif isinstance(term, Extended):
            if isinstance(term.value, Linear):
                inner = [term.value]
            elif term.value == wanted:
                return True
        elif isinstance(term, Product):
            for factor in term.factors:
                if isinstance(factor, Linear):
                    inner.append(factor)
                elif factor == wanted:
                    return True
                elif isinstance(factor, (Extended, Quotient, MinMax)):
                    inner.append(Linear(linear.bits, 0, ((factor, 1),)))
        if any(_mentions(nested, wanted) for nested in inner):
            return True
    return False


def _collect_values(
    linear: Linear, found: dict[Value, None], steps: bool = True
) -> None:
    for term, _ in linear.terms:
        if isinstance(term, Rec):
            _collect_values(term.start, found, steps)
            if steps:
                _collect_values(term.step, found)
        elif isinstance(term, Quotient):
            _collect_values(term.numerator, found, steps)
        elif isinstance(term, MinMax):
            for operand in term.operands:
                _collect_values(operand, found, steps)
        elif isinstance(term, Extended):
            if isinstance(term.value, Linear):
                _collect_values(term.value, found, steps)
            else:
                found[term.value] = None
        elif isinstance(term, Product):
            for factor in term.factors:
                if isinstance(factor, Linear):
                    _collect_values(factor, found, steps)
                elif isinstance(factor, (Extended, Quotient, MinMax)):
                    nested = Linear(linear.bits, 0, ((factor, 1),))
                    _collect_values(nested, found, steps)
                else:
                    found[factor] = None
        else:
            found[term] = None


def expression_values(expression: Expression) -> dict[Value, None]:
    """The values an expansion of `expression` reads: its base and those
    of its start and step, nested in their terms too."""
    found: dict[Value, None] = {}
    if expression.base is not None:
        found[expression.base] = None
    _collect_values(expression.start, found)
    _collect_values(expression.step, found)
    return found


def poison_inputs(linear: Linear, always: bool = False) -> dict[Value, None]:
    """The values `linear` reads, nested in its terms too, that may be
    poison (llvm_analysis/poison.py), in the order of its terms. Arithmetic
    on the form without poison-generating flags is poison only where one of
    them is: a rewrite that turns a form into another adds poison unless
    the new form's inputs are among the old one's inputs that it `always`
    reads. Those leave out the steps of enclosing recurrences, which are
    multiplied by a count that is 0 in their first iteration."""
    found: dict[Value, None] = {}
    _collect_values(linear, found, not always)
    return {value: None for value in found if may_be_poison(value)}


def _term_width(term: Term) -> int:
    """The width a term is computed in, before a form truncates it."""
    if isinstance(term, Extended):
        return term.bits
    if isinstance(term, (Rec,)):
        return term.start.bits
    if isinstance(term, Quotient):
        return term.numerator.bits
    if isinstance(term, (Product, MinMax)):
        return term.bits
    bits = type_bits(term.type)
    assert bits is not None
    return bits


def _format_term(term: Term, name: Callable[[Value], str]) -> str:
    if isinstance(term, MinMax):
        joined = f" {term.kind} ".join(
            f"({format_linear(operand, name)})"
            if len(operand.terms) + bool(operand.constant) > 1
            else format_linear(operand, name)
            for operand in term.operands
        )
        return f"({joined})"
    if isinstance(term, Product):
        return (
            "("
            + " * ".join(
                f"({format_linear(factor, name)})"
                if isinstance(factor, Linear)
                else _format_term(factor, name)
                for factor in term.factors
            )
            + ")"
        )
    if isinstance(term, Quotient):
        return f"({format_linear(term.numerator, name)} /u {term.divisor})"
    if isinstance(term, Rec):
        start = format_linear(term.start, name)
        step = format_linear(term.step, name)
        return f"{{{start},+,{step}}}<%{term.header.name}>"
    if isinstance(term, Extended):
        kind = "sext" if term.signed else "zext"
        value = term.value
        text = (
            f"({format_linear(value, name)})"
            if isinstance(value, Linear)
            else name(value)
        )
        return f"({kind} {text} to i{term.bits})"
    return name(term)


def format_linear(linear: Linear, name: Callable[[Value], str]) -> str:
    parts: list[str] = []
    for term, factor in linear.terms:
        text = _format_term(term, name)
        parts.append(text if factor == 1 else f"{factor} * {text}")
    if linear.constant or not parts:
        parts.append(str(linear.constant))
    return " + ".join(parts)


def format_expression(expression: Expression, name: Callable[[Value], str]) -> str:
    start = format_linear(expression.start, name)
    if expression.base is not None:
        base = name(expression.base)
        start = base if expression.start.is_zero() else f"{base} + {start}"
    if expression.is_invariant():
        return start
    return f"{{{start},+,{format_linear(expression.step, name)}}}"


# How many computations of one description may be under way at a time
# (doc/strength_reduction.md, Stage 1). A description may need itself once
# or twice while it is computed, and the inner computation ends, as the
# header phi stands for itself then; more only repeat a cycle that would
# not end.
_MAX_NESTING = 8

# The bit of `LoopRecurrences.reads` for a description cut short that way; the
# phis under analysis have the bits above it.
_CUT_SHORT = 1


@dataclass(slots=True, frozen=True)
class _Extension:
    """How a value is read: extended to `bits`, signed or not."""

    signed: bool
    bits: int


class LoopRecurrences:
    """The analyses of the loops of a function, with one order of terms, so
    that the forms of all of them compare equal where they are."""

    def __init__(self, loops: Iterable[LoopBlocks]) -> None:
        self.loops: dict[BasicBlock, LoopBlocks] = {loop.header: loop for loop in loops}
        self._additions: dict[tuple[Linear, Linear, int], Linear] | None = None
        self._ranks: dict[Term | Linear, int] = {}
        self._analyses: dict[BasicBlock, Recurrences] = {}
        self._counts: dict[BasicBlock, int | None] = {}
        self._guards: dict[BasicBlock, Guards] = {}
        self._non_integral: frozenset[int] | None = None
        # invariant_in() by term and loop. Terms share subterms, and a
        # product of products, as unrolled field arithmetic makes, would
        # otherwise be walked once per path through it. Keyed by identity:
        # hashing a term walks it too.
        self._invariant: dict[tuple[IdentityKey[Term], BasicBlock], bool] = {}
        # _term_range() by term, reading and guards, for the same reason.
        # The guards of a loop are made once, so their identity names them.
        self._ranges: dict[_RangeKey, tuple[int, int] | None] = {}
        # The phis under analysis in all loops nest: each has the bit of its
        # depth. `reads` are the bits of those that the description being
        # computed has read, `_CUT_SHORT` if it rests on a cut.
        self.pending_depth = 0
        self.reads = 0

    def of(self, header: BasicBlock) -> Recurrences:
        analysis = self._analyses.get(header)
        if analysis is None:
            loop = self.loops[header]
            analysis = Recurrences(header, loop.blocks, self)
        return analysis

    def _register(self, analysis: Recurrences) -> None:
        self._analyses.setdefault(analysis.header, analysis)

    def non_integral(self, instruction: Instruction, type: PointerType) -> bool:
        """Whether pointers of `type` are non-integral in the module of
        `instruction`: two `ptrtoint`s of one such pointer may differ."""
        address_spaces = self._non_integral
        if address_spaces is None:
            module = instruction.parent.parent.parent
            address_spaces = module.data_layout.non_integral_address_spaces
            self._non_integral = address_spaces
        return type.address_space_id in address_spaces

    def encloses(self, outer: BasicBlock, inner: BasicBlock) -> bool:
        """Whether the loop of header `outer` contains that of `inner`."""
        loop = self.loops.get(outer)
        return loop is not None and outer is not inner and inner in loop.blocks

    def depth(self, header: BasicBlock) -> int:
        return sum(1 for other in self.loops if self.encloses(other, header))

    def invariant_in(self, term: Term, header: BasicBlock) -> bool:
        """Whether `term` has one value throughout the loop of `header`."""
        loop = self.loops.get(header)
        if loop is None:
            return True
        key = (identity_key(term), header)
        known = self._invariant.get(key)
        if known is None:
            known = self._invariant_in(term, header, loop)
            self._invariant[key] = known
        return known

    def _invariant_in(self, term: Term, header: BasicBlock, loop: LoopBlocks) -> bool:
        if isinstance(term, Rec):
            return self.encloses(term.header, header)
        if isinstance(term, Quotient):
            return all(self.invariant_in(t, header) for t, _ in term.numerator.terms)
        if isinstance(term, MinMax):
            return all(
                self.invariant_in(t, header)
                for operand in term.operands
                for t, _ in operand.terms
            )
        if isinstance(term, Product):
            return all(
                all(self.invariant_in(t, header) for t, _ in factor.terms)
                if isinstance(factor, Linear)
                else self.invariant_in(factor, header)
                for factor in term.factors
            )
        if isinstance(term, Extended):
            value = term.value
            if isinstance(value, Linear):
                return all(self.invariant_in(t, header) for t, _ in value.terms)
            term = value
        return not (isinstance(term, Instruction) and term.parent in loop.blocks)

    def max_backedge_count(self, header: BasicBlock) -> int | None:
        """The most times the loop can take its back edge, where an exit test
        at its header or latch compares a counter with a constant step with
        a bound of known range, as SCEV's `getConstantMaxBackedgeTakenCount`
        finds it for such loops; the smallest over those exits. An exit test
        counts only where every iteration runs it: its block dominates all
        latches."""
        if header in self._counts:
            return self._counts[header]
        self._counts[header] = None
        loop = self.loops[header]
        analysis = self.of(header)
        latches = [p for p in header.predecessors() if p in loop.blocks]
        best: int | None = None
        for block in dict.fromkeys([header, *latches]):
            if not _dominates_latches(block, header, latches, loop.blocks):
                continue
            count = _exit_count(analysis, block, loop.blocks)
            if count is not None and (best is None or count < best):
                best = count
        self._counts[header] = best
        return best

    def guards(self, header: BasicBlock) -> Guards:
        """What the conditions on the way into the loop say about opaque
        values, SCEV's `applyLoopGuards` for single predecessors: going up
        from the preheader while a block has one predecessor, each compare of
        `value + c` with a constant that the branch into the block decided
        bounds `value` as an unsigned interval."""
        known = self._guards.get(header)
        if known is not None:
            return known
        guards: Guards = {}
        loop = self.loops[header]
        outside = [
            p for p in dict.fromkeys(header.predecessors()) if p not in loop.blocks
        ]
        block = outside[0] if len(outside) == 1 else None
        for _ in range(32):
            if block is None:
                break
            predecessors = list(dict.fromkeys(block.predecessors()))
            if len(predecessors) != 1:
                break
            (predecessor,) = predecessors
            branch = predecessor.terminator()
            if len(branch.operands) == 3:
                condition, if_true, if_false = branch.operands
                if isinstance(condition, ICmp) and (if_true is block) != (
                    if_false is block
                ):
                    _apply_guard(guards, condition, if_true is block)
            block = predecessor
        self._guards[header] = guards
        return guards

    def value_range(
        self, linear: Linear, signed: bool, header: BasicBlock | None = None
    ) -> tuple[int, int] | None:
        """The values `linear` takes, read signed or unsigned, where they are
        known and do not wrap its width; within the loop of `header`, whose
        guards narrow opaque values."""
        guards = self.guards(header) if header is not None else None
        return self._range(linear, signed, guards)

    def _range(
        self, linear: Linear, signed: bool, guards: Guards | None
    ) -> tuple[int, int] | None:
        bits = linear.bits
        low = high = linear.constant if signed else linear.constant % (1 << bits)
        if linear.terms and not signed:
            low = high = wrap(linear.constant, bits)
        for term, factor in linear.terms:
            term_range = self._term_range(term, signed, guards)
            if term_range is None:
                return None
            a, b = term_range[0] * factor, term_range[1] * factor
            low += min(a, b)
            high += max(a, b)
        if not _fits(low, high, bits, signed):
            return None
        return low, high

    def _term_range(
        self, term: Term, signed: bool, guards: Guards | None
    ) -> tuple[int, int] | None:
        key = (
            identity_key(term),
            signed,
            None if guards is None else identity_key(guards),
        )
        if key in self._ranges:
            return self._ranges[key]
        known = self._compute_term_range(term, signed, guards)
        self._ranges[key] = known
        return known

    def _compute_term_range(
        self, term: Term, signed: bool, guards: Guards | None
    ) -> tuple[int, int] | None:
        if isinstance(term, Rec):
            count = self.max_backedge_count(term.header)
            start = self._range(term.start, signed, guards)
            step = self._range(term.step, True, guards)
            if count is None or start is None or step is None:
                return None
            ends = [start[0], start[1], start[0] + step[0] * count]
            ends += [start[1] + step[1] * count]
            return min(ends), max(ends)
        if isinstance(term, Extended):
            value = term.value
            if isinstance(value, Linear):
                inner = self._range(value, term.signed, guards)
                width = value.bits
            else:
                inner = _own_range(value, term.signed, guards)
                bits = type_bits(value.type)
                assert bits is not None
                width = bits
            if inner is None:
                return _full_range(width, term.signed)
            return inner
        if isinstance(term, MinMax):
            return self._min_max_range(term, signed, guards)
        if isinstance(term, Product):
            low = high = 1
            for factor in term.factors:
                known = (
                    self._range(factor, signed, guards)
                    if isinstance(factor, Linear)
                    else self._term_range(factor, signed, guards)
                )
                if known is None:
                    return None
                corners = [low * known[0], low * known[1]]
                corners += [high * known[0], high * known[1]]
                low, high = min(corners), max(corners)
            if not _fits(low, high, term.bits, signed):
                return None
            return low, high
        if isinstance(term, Quotient):
            numerator = self._range(term.numerator, False, guards)
            if numerator is None:
                numerator = _full_range(term.numerator.bits, False)
            return numerator[0] // term.divisor, numerator[1] // term.divisor
        return _own_range(term, signed, guards)

    def _min_max_range(
        self, term: MinMax, signed: bool, guards: Guards | None
    ) -> tuple[int, int] | None:
        """The range of a minimum or maximum, from its operands' ranges in
        its own signedness; read the other way where it cannot be negative."""
        own = term.kind[0] == "s"
        ranges = [
            self._range(operand, own, guards) or _full_range(term.bits, own)
            for operand in term.operands
        ]
        pick = max if term.kind.endswith("max") else min
        low = pick(known[0] for known in ranges)
        high = pick(known[1] for known in ranges)
        if own == signed or (low >= 0 and high < 1 << (term.bits - 1)):
            return low, high
        return None

    def min_max(self, kind: str, bits: int, operands: Iterable[Linear]) -> Linear:
        """The maximum or minimum of `operands`, as SCEV folds it: nested ones
        of the same kind and width flatten, constants combine, duplicates
        go. A wider one is read truncated, which does not commute with it."""
        signed = kind[0] == "s"
        pick = max if kind.endswith("max") else min
        flat: list[Linear] = []
        constant: int | None = None
        for operand in operands:
            nested = operand.terms[0][0] if len(operand.terms) == 1 else None
            if (
                isinstance(nested, MinMax)
                and nested.kind == kind
                and nested.bits == bits
                and not operand.constant
                and operand.terms[0][1] == 1
            ):
                pending = list(nested.operands)
            else:
                pending = [operand]
            for item in pending:
                if item.terms:
                    if item not in flat:
                        flat.append(item)
                    continue
                number = item.constant if signed else item.constant % (1 << bits)
                constant = number if constant is None else pick(constant, number)
        if constant is not None:
            flat.insert(0, self.linear(bits, constant))
        if len(flat) == 1:
            return flat[0]
        ordered = flat[:1] if constant is not None else []
        ordered += sorted(flat[len(ordered) :], key=self.rank)
        return self.linear(bits, 0, [(MinMax(kind, bits, tuple(ordered)), 1)])

    def extend_linear(self, linear: Linear, signed: bool, bits: int) -> Linear:
        """`linear`, which does not wrap as `signed` says, extended to `bits`:
        a constant or single term extends itself, a recurrence of an
        enclosing loop its start and step, anything else as a whole."""
        if not linear.terms:
            number = linear.constant if signed else linear.constant % (1 << linear.bits)
            return self.linear(bits, number)
        if not linear.constant and len(linear.terms) == 1 and linear.terms[0][1] == 1:
            term = linear.terms[0][0]
            if isinstance(term, Rec):
                step_range = self.value_range(term.step, True)
                if step_range is not None and (signed or step_range[0] >= 0):
                    start = self.extend_linear(term.start, signed, bits)
                    step = self.extend_linear(term.step, True, bits)
                    return self.linear(bits, 0, [(Rec(term.header, start, step), 1)])
            elif (
                isinstance(term, Value)
                and not isinstance(term.type, PointerType)
                and type_bits(term.type) == linear.bits
            ):
                return self.linear(bits, 0, [(Extended(term, signed, bits), 1)])
        # A wider value in a narrower form stands for its truncation, which
        # only the form as a whole keeps (JM's decoder: an i64 phi in an i32
        # form, whose extension to i64 is not the phi).
        return self.linear(bits, 0, [(Extended(linear, signed, bits), 1)])

    def rank(self, term: Term | Linear) -> int:
        rank = self._ranks.get(term)
        if rank is None:
            rank = self._ranks[term] = len(self._ranks)
        return rank

    def linear(
        self, bits: int, constant: int = 0, terms: Iterable[tuple[Term, int]] = ()
    ) -> Linear:
        """The form `constant + sum(factor * term)`, in canonical shape."""
        factors: dict[Term, int] = {}
        recs: dict[BasicBlock, tuple[Linear, Linear]] = {}
        for term, factor in terms:
            if isinstance(term, Rec):
                if not wrap(factor, bits):
                    continue
                start, step = term.start, term.step
                if start.bits != bits:
                    start = self.linear(bits, start.constant, start.terms)
                    step = self.linear(bits, step.constant, step.terms)
                start = self.scale(start, factor)
                step = self.scale(step, factor)
                known = recs.get(term.header)
                if known is not None:
                    start = self.add(known[0], start)
                    step = self.add(known[1], step)
                recs[term.header] = (start, step)
                continue
            factors[term] = factors.get(term, 0) + factor
        if any(isinstance(term, Product) for term in factors):
            factors = self._factorize(bits, factors)
        # A recurrence whose steps cancelled is its start.
        cancelled = [header for header, (_, step) in recs.items() if step.is_zero()]
        if cancelled:
            rest: list[tuple[Term, int]] = [*factors.items()]
            for header, (start, step) in recs.items():
                if header in cancelled:
                    constant += start.constant
                    rest.extend(start.terms)
                else:
                    rest.append((Rec(header, start, step), 1))
            return self.linear(bits, constant, rest)
        if recs:
            # The innermost recurrence takes in the outer ones, and whatever
            # else does not vary in its loop.
            inner = max(recs, key=self.depth)
            start, step = recs.pop(inner)
            folded: list[tuple[Term, int]] = []
            for header, (outer_start, outer_step) in recs.items():
                outer = Rec(header, outer_start, outer_step)
                if self.encloses(header, inner):
                    folded.append((outer, 1))
                else:
                    factors[outer] = factors.get(outer, 0) + 1
            for term, factor in list(factors.items()):
                if not isinstance(term, Rec) and self.invariant_in(term, inner):
                    folded.append((term, factor))
                    del factors[term]
            start = self.linear(
                bits, start.constant + constant, [*start.terms, *folded]
            )
            constant = 0
            rec = Rec(inner, start, step)
            factors[rec] = factors.get(rec, 0) + 1
        normalized = sorted(
            (
                (term, wrap(factor, bits))
                for term, factor in factors.items()
                if wrap(factor, bits)
            ),
            key=lambda item: self.rank(item[0]),
        )
        return Linear(bits, wrap(constant, bits), tuple(normalized))

    def _factorize(self, bits: int, factors: dict[Term, int]) -> dict[Term, int]:
        """SCEV's folds of products in a sum: `x + x*y` is `x*(1 + y)`, and
        `a*b + a*c` is `a*(b + c)`, a common factor taken out."""
        factors = {term: f for term, f in factors.items() if wrap(f, bits)}
        while len(factors) > 1:
            products = [
                (term, f)
                for term, f in factors.items()
                if isinstance(term, Product) and term.bits == bits
            ]
            folded = None
            for product, coefficient in products:
                for common in dict.fromkeys(product.factors):
                    if isinstance(common, Linear):
                        continue
                    # Find a partner first: the remainders are products
                    # themselves, and normalizing them factorizes again.
                    if common in factors and not isinstance(common, Product):
                        other: Term = common
                        other_rest = self.linear(bits, 1)
                    else:
                        partner = next(
                            (
                                other
                                for other, _ in products
                                if other != product and common in other.factors
                            ),
                            None,
                        )
                        if partner is None:
                            continue
                        other = partner
                        other_rest = self._without(partner, common)
                    rest = self._without(product, common)
                    inner = self.add(
                        self.scale(rest, coefficient),
                        self.scale(other_rest, factors[other]),
                    )
                    if any(isinstance(term, Rec) for term, _ in inner.terms):
                        continue
                    folded = (product, other, common, inner)
                    break
                if folded is not None:
                    break
            if folded is None:
                return factors
            product, other, common, inner = folded
            del factors[product]
            del factors[other]
            single = self.linear(bits, 0, [(common, 1)])
            result = self.multiply(single, inner)
            for term, f in result.terms:
                factors[term] = factors.get(term, 0) + f
            factors = {term: f for term, f in factors.items() if wrap(f, bits)}
        return factors

    def _without(self, product: Product, factor: Factor) -> Linear:
        """`product` with one `factor` taken out, as a form."""
        rest = list(product.factors)
        rest.remove(factor)
        bits = product.bits
        if len(rest) == 1:
            (only,) = rest
            if isinstance(only, Linear):
                return only
            return self.linear(bits, 0, [(only, 1)])
        return self.linear(bits, 0, [(Product(bits, tuple(rest)), 1)])

    @contextmanager
    def memoize_additions(self) -> Iterator[None]:
        """Share intermediate sums during a walk over unchanged IR."""
        previous = self._additions
        self._additions = {}
        try:
            yield
        finally:
            self._additions = previous

    def add(self, a: Linear, b: Linear, factor: int = 1) -> Linear:
        """`a + factor * b`."""
        cache = self._additions
        if cache is None:
            return self._add(a, b, factor)
        key = (a, b, factor)
        result = cache.get(key)
        if result is None:
            result = self._add(a, b, factor)
            if len(cache) == 16_384:
                cache.clear()
            cache[key] = result
        return result

    def _add(self, a: Linear, b: Linear, factor: int) -> Linear:
        assert a.bits == b.bits
        return self.linear(
            a.bits,
            a.constant + factor * b.constant,
            [*a.terms, *((term, factor * f) for term, f in b.terms)],
        )

    def scale(self, a: Linear, factor: int) -> Linear:
        if factor == 1:
            return a
        return self.linear(
            a.bits, a.constant * factor, [(term, f * factor) for term, f in a.terms]
        )

    def multiply(self, a: Linear, b: Linear) -> Linear:
        """`a * b`, as SCEV's `getMulExpr` has it: a constant scales, a
        recurrence takes a factor invariant in its loop into its start and
        step, and anything else becomes a `Product`."""
        assert a.bits == b.bits
        bits = a.bits
        if not a.terms:
            return self.scale(b, a.constant)
        if not b.terms:
            return self.scale(a, b.constant)
        if any(isinstance(term, Rec) for term, _ in b.terms):
            a, b = b, a
        rec = a.terms[0][0] if len(a.terms) == 1 and not a.constant else None
        if (
            isinstance(rec, Rec)
            and not any(isinstance(term, Rec) for term, _ in b.terms)
            and all(self.invariant_in(term, rec.header) for term, _ in b.terms)
        ):
            start = self.multiply(rec.start, b)
            step = self.multiply(rec.step, b)
            return self.linear(bits, 0, [(Rec(rec.header, start, step), 1)])
        coefficient_a, factors_a = self._factors(a)
        coefficient_b, factors_b = self._factors(b)
        factors = sorted(
            [*factors_a, *factors_b],
            key=lambda factor: (_factor_order(factor), self.rank(factor)),
        )
        product = Product(bits, tuple(factors))
        return self.linear(bits, 0, [(product, coefficient_a * coefficient_b)])

    def _factors(self, linear: Linear) -> tuple[int, list[Factor]]:
        """`linear` as a constant times factors of a `Product`."""
        if linear.constant or len(linear.terms) != 1:
            return 1, [linear]
        term, coefficient = linear.terms[0]
        if isinstance(term, Product) and term.bits == linear.bits:
            return coefficient, list(term.factors)
        if isinstance(term, (Rec, Product)) or _term_width(term) != linear.bits:
            return coefficient, [self.linear(linear.bits, 0, [(term, 1)])]
        return coefficient, [term]


class Recurrences:
    """The descriptions of one loop's values, computed on demand."""

    def __init__(
        self,
        header: BasicBlock,
        blocks: set[BasicBlock],
        manager: LoopRecurrences | None = None,
    ) -> None:
        self.header = header
        self.blocks = blocks
        if manager is None:
            manager = LoopRecurrences([LoopBlocks(header, blocks, True)])
        self.manager = manager
        manager._register(self)
        self._cache: dict[tuple[Value, _Extension | None], Expression | None] = {}
        # Phis being analysed, as the terms that stand for them meanwhile,
        # and their bits; the cache entries made since, and which phis under
        # analysis those have read.
        self._pending: dict[tuple[Value, _Extension | None], Term] = {}
        self._pending_bits: dict[tuple[Value, _Extension | None], int] = {}
        self._provisional: list[tuple[Value, _Extension | None]] = []
        self._reads: dict[tuple[Value, _Extension | None], int] = {}
        # How many computations of each description are under way, how
        # often one was cut short (`_MAX_NESTING`), and every cache entry
        # in the order it was made.
        self._computing: dict[tuple[Value, _Extension | None], int] = {}
        self._cut_short = 0
        self._made: list[tuple[Value, _Extension | None]] = []

    # Linear forms.

    def linear(
        self, bits: int, constant: int = 0, terms: Iterable[tuple[Term, int]] = ()
    ) -> Linear:
        return self.manager.linear(bits, constant, terms)

    def add(self, a: Linear, b: Linear, factor: int = 1) -> Linear:
        return self.manager.add(a, b, factor)

    def scale(self, a: Linear, factor: int) -> Linear:
        return self.manager.scale(a, factor)

    def truncate(self, a: Linear, bits: int) -> Linear:
        return self.manager.linear(bits, a.constant, a.terms)

    def combine(
        self, type: Type, a: Expression, b: Expression, factor: int = 1
    ) -> Expression | None:
        """`a + factor * b` as a value of `type`, or None where that would
        scale a pointer base or add two."""
        base = a.base
        if b.base is not None:
            if factor == -1 and b.base is a.base:
                base = None
            elif factor != 1 or a.base is not None:
                return None
            else:
                base = b.base
        return Expression(
            type,
            self.add(a.start, b.start, factor),
            self.add(a.step, b.step, factor),
            base,
        )

    # The analysis.

    def is_invariant_value(self, value: Value) -> bool:
        return not (isinstance(value, Instruction) and value.parent in self.blocks)

    def describe(self, value: Value) -> Expression | None:
        """`value` as a recurrence of the loop, or None; None as well where
        it adds values that vary in the loop, see `describe_any()`."""
        described = self._describe(value, None)
        if described is None or self.varies(described):
            return None
        return described

    def describe_any(self, value: Value) -> Expression | None:
        """`value` as SCEV sees it: a recurrence of the loop, plus values
        computed in the loop that are no recurrence, as terms of the start
        that stand for their value in the current iteration. Every integer
        and pointer value of the loop has such a description."""
        return self._describe(value, None)

    def describe_extended(
        self, value: Value, signed: bool, bits: int
    ) -> Expression | None:
        """`value` sign- or zero-extended to `bits`, or None."""
        described = self._describe(value, _Extension(signed, bits))
        if described is None or self.varies(described):
            return None
        return described

    def varies(self, expression: Expression) -> bool:
        """Whether `expression` adds values that vary in the loop, other than
        by its step."""
        base = expression.base
        if isinstance(base, Instruction) and base.parent in self.blocks:
            return True
        return self.linear_varies(expression.start) or self.linear_varies(
            expression.step
        )

    def linear_varies(self, linear: Linear) -> bool:
        return not all(
            self.manager.invariant_in(term, self.header) for term, _ in linear.terms
        )

    def _describe(
        self, value: Value, extension: _Extension | None
    ) -> Expression | None:
        key = (value, extension)
        manager = self.manager
        if key in self._cache:
            manager.reads |= self._reads.get(key, 0)
            return self._cache[key]
        if (
            extension is None
            and isinstance(value, Instruction)
            and not isinstance(value, Phi)
        ):
            self._warm_up(value)
        if key in self._pending:
            # A phi being analysed stands for itself for now.
            manager.reads |= self._pending_bits[key]
            return self._term_expression(value, extension)
        nesting = self._computing.get(key, 0)
        if nesting >= _MAX_NESTING:
            # Describing the value needs its description again and again:
            # the sign extension of a counter is proved through the latch's
            # comparison, whose operand the extension computes. As SCEV
            # does with a cycle, take it as unknown, a term of its own,
            # which is never wrong.
            self._cut_short += 1
            manager.reads |= _CUT_SHORT
            return self._term_expression(value, extension)
        self._computing[key] = nesting + 1
        cut_short, made = self._cut_short, len(self._made)
        outer_reads, manager.reads = manager.reads, 0
        try:
            result = self._compute(value, extension)
        finally:
            reads = manager.reads
            manager.reads |= outer_reads
            if nesting:
                self._computing[key] = nesting
            else:
                del self._computing[key]
        if self._cut_short != cut_short:
            # What was described meanwhile may rest on the unknown term;
            # it is described again when asked.
            for entry in self._made[made:]:
                self._cache.pop(entry, None)
                self._reads.pop(entry, None)
            del self._made[made:]
        self._cache[key] = result
        self._made.append(key)
        if self._pending and reads:
            # One that read no phi under analysis stays, whatever they become.
            self._provisional.append(key)
            self._reads[key] = reads
        return result

    def _begin(
        self, key: tuple[Value, _Extension | None], itself: Expression
    ) -> list[tuple[Value, _Extension | None]]:
        """Let the phi of `key` stand for `itself` until `_end()`, which takes
        the result."""
        self._pending[key] = itself.start.terms[0][0] if itself.base is None else key[0]
        self._pending_bits[key] = _CUT_SHORT << 1 << self.manager.pending_depth
        self.manager.pending_depth += 1
        outer, self._provisional = self._provisional, []
        return outer

    def _end(
        self,
        key: tuple[Value, _Extension | None],
        outer: list[tuple[Value, _Extension | None]],
    ) -> None:
        """Forget the descriptions that read the phi while it stood for
        itself, and those that rest on a cut or on a phi of another loop
        under analysis. The others stay, for the analyses around this one to
        judge: a sum in a chain of nested merges is an operand at each level,
        and would be described twice as often at every further level."""
        del self._pending[key]
        manager = self.manager
        manager.pending_depth -= 1
        manager.reads &= ~self._pending_bits.pop(key)
        keep = 0
        for bit in self._pending_bits.values():
            keep |= bit
        for provisional in self._provisional:
            if self._reads.get(provisional, 0) & ~keep:
                self._reads.pop(provisional, None)
                self._cache.pop(provisional, None)
            else:
                outer.append(provisional)
        self._provisional = outer

    def _warm_up(self, value: Instruction) -> None:
        """Describe the operands of `value` bottom-up, so that long chains of
        them do not recurse deeply. Phis are left out: describing a header
        phi describes its back-edge values, which warm up in turn while the
        phi stands for itself."""
        stack: list[tuple[Instruction, bool]] = [(value, False)]
        seen: set[Instruction] = {value}
        cache = self._cache
        while stack:
            current, expanded = stack.pop()
            if expanded:
                if current is not value and (current, None) not in cache:
                    self._describe(current, None)
                continue
            stack.append((current, True))
            for operand in current.operands:
                if (
                    isinstance(operand, Instruction)
                    and not isinstance(operand, Phi)
                    and operand not in seen
                    and (operand, None) not in cache
                ):
                    seen.add(operand)
                    stack.append((operand, False))

    def _term_expression(
        self, value: Value, extension: _Extension | None
    ) -> Expression:
        if extension is None:
            bits = type_bits(value.type)
            assert bits is not None
            term: Term = value
            type = value.type
        else:
            bits = extension.bits
            term = Extended(value, extension.signed, bits)
            type = IntegerType(bits)
        zero = self.linear(bits)
        if extension is None and isinstance(type, PointerType):
            return Expression(type, zero, zero, value)
        return Expression(type, self.linear(bits, 0, [(term, 1)]), zero)

    def _constant(self, type: Type, bits: int, value: int) -> Expression:
        return Expression(type, self.linear(bits, value), self.linear(bits))

    def _compute(self, value: Value, extension: _Extension | None) -> Expression | None:
        bits = type_bits(value.type)
        if bits is None:
            return None
        if extension is not None:
            return self._compute_extended(value, extension)
        if isinstance(value, ConstantInt):
            return self._constant(value.type, bits, value.value)
        if isinstance(value, ConstantPointerNull):
            return self._constant(value.type, bits, 0)
        if isinstance(value, PtrAddConstantExpr):
            # As SCEV, a constant byte offset from a global is the global
            # plus the offset, so that addresses into one global share it.
            base = self._describe(value.operands[0], None)
            offset = value.operands[1]
            if base is not None and isinstance(offset, ConstantInt):
                combined = self.combine(
                    value.type, base, self._constant(offset.type, bits, offset.value)
                )
                if combined is not None:
                    return combined
            return self._term_expression(value, None)
        if self.is_invariant_value(value):
            if isinstance(value, Phi):
                outer = self._enclosing_recurrence(value, None)
                if outer is not None:
                    return outer
                merged = self._merge(value, None)
                if merged is not None:
                    return merged
            if isinstance(value, Instruction) and not isinstance(value, Phi):
                # As SCEV, arithmetic outside the loop is described by its
                # operands: before the loop that folds invariants, after it
                # it is the recurrence at the exit.
                structural = self._structural(value)
                if structural is not None:
                    return structural
            return self._term_expression(value, None)
        assert isinstance(value, Instruction)
        if isinstance(value, Phi):
            result = self._phi(value, None)
        else:
            result = self._structural(value)
        if result is None:
            # As SCEV, an opaque value: it varies in the loop.
            return self._term_expression(value, None)
        return result

    def _enclosing_recurrence(
        self, phi: Phi, extension: _Extension | None
    ) -> Expression | None:
        """A header phi of a loop around this one, as a `Rec` term, where it is
        a recurrence there."""
        header = phi.parent
        manager = self.manager
        if not manager.encloses(header, self.header):
            return None
        outer = manager.of(header)
        if extension is None:
            described = outer.describe(phi)
        else:
            described = outer.describe_extended(phi, extension.signed, extension.bits)
        if described is None or described.is_invariant():
            return None
        bits = described.start.bits
        rec = Rec(header, described.start, described.step)
        zero = self.linear(bits)
        return Expression(
            described.type, self.linear(bits, 0, [(rec, 1)]), zero, described.base
        )

    def _structural(self, value: Instruction) -> Expression | None:
        """`value` computed from its operands' descriptions."""
        bits = type_bits(value.type)
        assert bits is not None
        if isinstance(value, Trunc):
            operand = self.describe_any(value.operands[0])
            if operand is None:
                return None
            return Expression(
                value.type,
                self.truncate(operand.start, bits),
                self.truncate(operand.step, bits),
            )
        if isinstance(value, PtrToInt):
            pointer_type = value.operands[0].type
            if isinstance(pointer_type, PointerType) and self.manager.non_integral(
                value, pointer_type
            ):
                # Its integer value is a value of its own, as for SCEV.
                return None
            operand = self.describe_any(value.operands[0])
            if operand is None:
                return None
            start = operand.start
            if operand.base is not None:
                start = self.add(start, self.linear(start.bits, 0, [(operand.base, 1)]))
            return Expression(
                value.type,
                self.truncate(start, bits),
                self.truncate(operand.step, bits),
            )
        if isinstance(value, (SExt, ZExt)):
            return self._describe(
                value.operands[0], _Extension(isinstance(value, SExt), bits)
            )
        min_max = _min_max(value)
        if min_max is not None:
            kind, lhs, rhs = min_max
            a = self.describe(lhs)
            b = self.describe(rhs)
            if a is None or b is None or a.base is not None or b.base is not None:
                return None
            if not a.is_invariant() or not b.is_invariant():
                return None
            linear = self.manager.min_max(kind, bits, [a.start, b.start])
            return Expression(value.type, linear, self.linear(bits))
        return self._arithmetic(value, None)

    def _compute_extended(
        self, value: Value, extension: _Extension
    ) -> Expression | None:
        bits = extension.bits
        type = IntegerType(bits)
        own_bits = type_bits(value.type)
        if not isinstance(value.type, IntegerType) or own_bits is None:
            return None
        if own_bits == bits:
            return self._describe(value, None)
        if isinstance(value, ConstantInt):
            # The signed value of the width: `i1 true` is 1 in a ConstantInt.
            number = (
                wrap(value.value, own_bits)
                if extension.signed
                else value.value % (1 << own_bits)
            )
            return self._constant(type, bits, number)
        if self.is_invariant_value(value):
            if isinstance(value, Phi):
                outer = self._enclosing_recurrence(value, extension)
                if outer is not None:
                    return outer
            elif isinstance(value, Instruction):
                if isinstance(value, (SExt, ZExt)) and (
                    isinstance(value, ZExt) or extension.signed
                ):
                    return self._describe(
                        value.operands[0], _Extension(isinstance(value, SExt), bits)
                    )
                extended = self._arithmetic(value, extension)
                if extended is not None:
                    return extended
            ranged = self._invariant_extended_by_range(value, extension)
            if ranged is not None:
                return ranged
            described = self.describe(value)
            if (
                described is not None
                and described.base is None
                and described.is_invariant()
                and described.start != self.linear(own_bits, 0, [(value, 1)])
                and not any(isinstance(t, Rec) for t, _ in described.start.terms)
            ):
                # As SCEV, the extension of what the value computes.
                if not described.start.terms:
                    number = described.start.constant
                    if not extension.signed:
                        number %= 1 << own_bits
                    return self._constant(type, bits, number)
                term = Extended(described.start, extension.signed, bits)
                return Expression(
                    type, self.linear(bits, 0, [(term, 1)]), self.linear(bits)
                )
            return self._term_expression(value, extension)
        assert isinstance(value, Instruction)
        result = self._extended_in_loop(value, extension)
        if result is None:
            result = self._extended_by_range(value, extension)
        if result is None and extension.signed and self._known_non_negative(value):
            # As SCEV: the sign extension of a value known not to be
            # negative is its zero extension.
            return self._describe(value, _Extension(False, bits))
        if result is None:
            return self._term_expression(value, extension)
        return result

    def _invariant_extended_by_range(
        self, value: Value, extension: _Extension
    ) -> Expression | None:
        """An invariant whose range fits its type extends into its form,
        as a recurrence of an enclosing loop does by its trip count."""
        described = self.describe(value)
        if described is None or described.base is not None:
            return None
        if not described.is_invariant() or not described.start.terms:
            return None
        if (
            self.manager.value_range(described.start, extension.signed, self.header)
            is None
        ):
            return None
        start = self.manager.extend_linear(
            described.start, extension.signed, extension.bits
        )
        return Expression(
            IntegerType(extension.bits), start, self.linear(extension.bits)
        )

    def _extended_by_range(
        self, value: Instruction, extension: _Extension
    ) -> Expression | None:
        """A counter extended where its range over the loop's trip count
        fits the narrow type, SCEV's proof by the maximum backedge-taken
        count: then the extension of start + k * step is ext(start) + k *
        ext(step)."""
        described = self.describe(value)
        if described is None or described.base is not None:
            return None
        if described.is_invariant() or described.step.terms:
            return None
        count = self.manager.max_backedge_count(self.header)
        if count is None:
            return None
        signed = extension.signed
        start_range = self.manager.value_range(described.start, signed, self.header)
        if start_range is None:
            return None
        bits = described.start.bits
        step = described.step.constant
        if not signed:
            step = step % (1 << bits) if step >= 0 else step
        low, high = start_range
        last_low, last_high = low + step * count, high + step * count
        lowest, highest = min(low, last_low), max(high, last_high)
        if not _fits(lowest, highest, bits, signed):
            return None
        wide = extension.bits
        start = self.manager.extend_linear(described.start, signed, wide)
        step_value = described.step.constant
        if not signed:
            step_value %= 1 << bits
            if described.step.constant < 0:
                return None
        return Expression(IntegerType(wide), start, self.linear(wide, step_value))

    def _extended_in_loop(
        self, value: Instruction, extension: _Extension
    ) -> Expression | None:
        if isinstance(value, Phi):
            return self._phi(value, extension)
        if isinstance(value, (SExt, ZExt)):
            inner = value.operands[0]
            if isinstance(value, ZExt) or extension.signed:
                # sext(sext x) and zext(zext x) extend once; sext(zext x) is
                # zext x.
                return self._describe(
                    inner, _Extension(isinstance(value, SExt), extension.bits)
                )
            return None
        return self._arithmetic(value, extension)

    def _known_non_negative(self, value: Instruction) -> bool:
        """Whether a counter of the loop is never negative: it starts at a
        non-negative constant, rises without unsigned wrap, and the loop's
        latch leaves where the counter meets a bound that stays below the
        sign bit. With `nuw` the counter cannot pass the bound, so this is
        what SCEV's range of the recurrence proves."""
        described = self.describe(value)
        bits = type_bits(value.type)
        if described is None or described.base is not None or bits is None:
            return False
        start, step = described.start, described.step
        if start.terms or step.terms or start.constant < 0 or step.constant <= 0:
            return False
        if self._describe(value, _Extension(False, 2 * bits)) is None:
            return False
        for latch in self.header.predecessors():
            if latch not in self.blocks:
                continue
            branch = latch.terminator()
            condition = branch.operands[0] if len(branch.operands) == 3 else None
            if not isinstance(condition, ICmp) or condition.pred not in (
                Predicate.EQ,
                Predicate.NE,
            ):
                continue
            for counter, bound in (condition.operands, condition.operands[::-1]):
                counted = self.describe(counter)
                if counted is None or counted.step != step or counted.base is not None:
                    continue
                if (
                    counted.start.terms
                    or self._describe(counter, _Extension(False, 2 * bits)) is None
                ):
                    continue
                maximum = _unsigned_maximum(bound, self.manager.guards(self.header))
                if maximum is None:
                    continue
                # The counter reaches at most the bound; this value differs
                # from it by the difference of the starts.
                highest = maximum - counted.start.constant + start.constant
                if 0 <= highest < 1 << (bits - 1):
                    return True
        return False

    def _arithmetic(
        self, value: Instruction, extension: _Extension | None
    ) -> Expression | None:
        """Add, sub, mul, shl, disjoint or and PtrAdd, possibly extended:
        extending distributes over them where the flags rule out wrapping."""
        type = value.type if extension is None else IntegerType(extension.bits)
        if extension is not None:
            flag = FLAG_NSW if extension.signed else FLAG_NUW
            if not value.flags & flag or isinstance(value, (Or, PtrAdd)):
                return None
        if isinstance(value, PtrAdd):
            base = self.describe_any(value.operands[0])
            offset = self.describe_any(value.operands[1])
            if base is None or offset is None:
                return None
            if offset.start.bits != base.start.bits or offset.base is not None:
                return None
            return self.combine(type, base, offset)
        if isinstance(value, (Add, Sub)) or (
            isinstance(value, Or) and value.flags & FLAG_DISJOINT
        ):
            lhs = self._describe(value.operands[0], extension)
            rhs = self._describe(value.operands[1], extension)
            if lhs is None or rhs is None:
                return None
            return self.combine(type, lhs, rhs, -1 if isinstance(value, Sub) else 1)
        if isinstance(value, Xor) and _all_ones(value.operands[1]):
            # ~x is -1 - x, and commutes with sign extension.
            if extension is not None and not extension.signed:
                return None
            operand = self._describe(value.operands[0], extension)
            if operand is None or operand.base is not None:
                return None
            bits = operand.start.bits
            minus_one = self._constant(type, bits, -1)
            return self.combine(type, minus_one, operand, -1)
        if extension is None and isinstance(value, (UDiv, LShr, And)):
            return self._quotient(value)
        if isinstance(value, (Mul, Shl)):
            lhs, rhs = value.operands
            if isinstance(value, Mul) and isinstance(lhs, ConstantInt):
                lhs, rhs = rhs, lhs
            if isinstance(value, Mul) and not isinstance(rhs, ConstantInt):
                return self._product(type, lhs, rhs, extension)
            if not isinstance(rhs, ConstantInt):
                return None
            own_bits = type_bits(value.type)
            assert own_bits is not None
            if isinstance(value, Shl):
                if not 0 <= rhs.value < own_bits:
                    return None
                factor = 1 << rhs.value
            elif extension is None or extension.signed:
                factor = wrap(rhs.value, own_bits)
            else:
                factor = rhs.value % (1 << own_bits)
            operand = self._describe(lhs, extension)
            if operand is None:
                return None
            return Expression(
                type,
                self.scale(operand.start, factor),
                self.scale(operand.step, factor),
            )
        return None

    def _product(
        self, type: Type, lhs: Value, rhs: Value, extension: _Extension | None
    ) -> Expression | None:
        """`lhs * rhs` where at most one of them varies in the loop: the
        recurrence takes the invariant into its start and step."""
        a = self._describe(lhs, extension)
        b = self._describe(rhs, extension)
        if a is None or b is None or a.base is not None or b.base is not None:
            return None
        if not a.is_invariant():
            a, b = b, a
        if not a.is_invariant():
            return None
        if not b.is_invariant() and self.linear_varies(a.start):
            # A recurrence times a value that varies is none.
            return None
        start = self.manager.multiply(b.start, a.start)
        step = self.manager.multiply(b.step, a.start)
        return Expression(type, start, step)

    def _quotient(self, value: Instruction) -> Expression | None:
        """`udiv`/`lshr` by a constant, and `and` with a run of ones, as SCEV
        has them: `x /u c`, and `zext(trunc(x /u 2^tz)) * 2^tz`. Only of
        invariants: a quotient of a recurrence is no recurrence."""
        lhs, rhs = value.operands
        if not isinstance(rhs, ConstantInt):
            return None
        operand = self.describe(lhs)
        if operand is None or not operand.is_invariant() or operand.base is not None:
            return None
        bits = operand.start.bits
        type = value.type
        mask = rhs.value % (1 << bits)
        numerator = operand.start
        if isinstance(value, (UDiv, LShr)):
            if isinstance(value, LShr):
                if not 0 <= mask < bits:
                    return None
                divisor = 1 << mask
            else:
                divisor = mask
            if divisor == 0:
                return None
            if divisor == 1:
                return operand
            if not numerator.terms:
                quotient = (numerator.constant % (1 << bits)) // divisor
                return self._constant(type, bits, quotient)
            term = Quotient(numerator, divisor)
            return Expression(
                type, self.linear(bits, 0, [(term, 1)]), self.linear(bits)
            )
        # and
        if mask == 0:
            return self._constant(type, bits, 0)
        if mask == (1 << bits) - 1:
            return operand
        low = (mask & -mask).bit_length() - 1
        high = mask.bit_length()
        if mask != (1 << high) - (1 << low):
            return None
        if not numerator.terms:
            return self._constant(type, bits, numerator.constant & mask)
        shifted = numerator
        if low:
            shifted = self.linear(bits, 0, [(Quotient(numerator, 1 << low), 1)])
        width = high - low
        if width < bits:
            narrow = self.truncate(shifted, width)
            shifted = self.linear(bits, 0, [(Extended(narrow, False, bits), 1)])
        return Expression(type, self.scale(shifted, 1 << low), self.linear(bits))

    def _phi(self, phi: Phi, extension: _Extension | None) -> Expression | None:
        """A header phi `{start,+,step}`: the values on entry agree, and each
        back edge adds the same invariant `step`. Another phi is what all its
        incoming values are."""
        if phi.parent is not self.header:
            return self._merge(phi, extension)
        type = phi.type if extension is None else IntegerType(extension.bits)
        operands = phi.operands
        entry: list[Value] = []
        back: list[Value] = []
        for index in range(0, len(operands), 2):
            block = operands[index + 1]
            (back if block in self.blocks else entry).append(operands[index])
        if not entry or not back:
            return None
        first = entry[0]
        for other in entry[1:]:
            if other is not first:
                return None
        start = self._describe(first, extension)
        if start is None or not start.is_invariant():
            return None

        key = (phi, extension)
        itself = self._term_expression(phi, extension)
        outer = self._begin(key, itself)
        shifted: Expression | None = None
        try:
            step: Linear | None = None
            for value in back:
                update = self._describe(value, extension)
                if update is None:
                    return None
                difference = self.combine(type, update, itself, -1)
                # Neither this phi nor another under analysis may remain.
                pending = self._pending.values()
                if (
                    difference is None
                    or not difference.is_invariant()
                    or difference.base is not None
                    or any(term in pending for term, _ in difference.start.terms)
                    or self.linear_varies(difference.start)
                ):
                    if len(back) == 1:
                        shifted = self._shifted(type, start, update)
                    if shifted is None:
                        return None
                    break
                if step is not None and difference.start != step:
                    return None
                step = difference.start
        finally:
            self._end(key, outer)
        if shifted is not None:
            return shifted
        assert step is not None
        return Expression(type, start.start, step, start.base)

    def _merge(self, phi: Phi, extension: _Extension | None) -> Expression | None:
        """A phi that is no header phi of this loop, where its incoming
        values all have the same description, as SCEV describes a phi of
        identical instructions (`createNodeForPHIWithIdenticalOperands`).
        Descriptions that go through the phi itself, as those of another
        loop's header phi do, do not count."""
        if phi.parent in self.manager.loops:
            # The header phi of another loop.
            return None
        incoming = [value for value in phi.operands[0::2] if value is not phi]
        if not incoming:
            return None
        key = (phi, extension)
        itself = self._term_expression(phi, extension)
        outer = self._begin(key, itself)
        try:
            first: Expression | None = None
            for value in incoming:
                described = self._describe(value, extension)
                if described is None or (first is not None and described != first):
                    return None
                own = self._pending[key]
                if described.base is own or any(
                    _mentions(linear, own)
                    for linear in (described.start, described.step)
                ):
                    return None
                first = described
        finally:
            self._end(key, outer)
        return first

    def _shifted(
        self, type: Type, start: Expression, update: Expression
    ) -> Expression | None:
        """A phi that takes on another recurrence of the loop one iteration
        late, as SCEV's `createAddRecFromPHI` shifts it: `{s,+,x}` where the
        other one is `{s + x,+,x}` and `s` is the value on entry. Not where
        `s` may be poison through a value the other's start does not read:
        the phi reads the other's start in the second iteration, defined
        where `s` is poison, and `{s,+,x}` stays poison there (`s = %x` and
        `{0,+,-%x}`). SCEV shifts regardless."""
        if update.is_invariant() or update.base is not start.base:
            return None
        update_inputs = poison_inputs(update.start, always=True)
        if any(value not in update_inputs for value in poison_inputs(start.start)):
            return None
        pending = self._pending.values()
        for linear in (update.start, update.step):
            if any(term in pending for term, _ in linear.terms):
                return None
        if self.add(update.start, update.step, -1) != start.start:
            return None
        return Expression(type, start.start, update.step, start.base)
