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
  invariant to the phi;
- `add`, `sub`, `or disjoint`, `PtrAdd`, and `mul`/`shl` by a constant;
- `trunc` and `ptrtoint`; `xor` with -1 as a negation;
- `udiv` and `lshr` by a constant and `and` with a run of ones, of
  invariants, as `Quotient` terms the way SCEV builds them;
- `sext`/`zext` where the operand is computed with `nsw`/`nuw` arithmetic
  from counters whose updates carry the same flag: a wrapped value is then
  poison, and anything may replace poison. A counter the exit test keeps
  below the sign bit sign-extends as it zero-extends. The extension of an
  invariant is an `Extended` term.

Instructions outside the loop are described by their operands as well, as
SCEV folds them: before the loop that makes invariant expressions of the
values they compute from, after it the recurrence at the exit.

A pointer value has a `base`, the one pointer term that is not scaled, as
SCEV's pointer base: pointer arithmetic adds integers to it, and only the
difference of two pointers with the same base is an integer. Other terms are
integers: values defined outside the loop, constants other than integers,
and `Extended` values; a pointer among them stands for its `ptrtoint`, and a
term wider than its form is read truncated. `describe()` returns None for
what the analysis cannot express, which includes any other instruction of
the loop. The design is in doc/strength_reduction.md.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass

from llvm_analysis.loops import LoopBlocks
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt, ConstantPointerNull
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NSW,
    FLAG_NUW,
    Add,
    And,
    ICmp,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrAdd,
    PtrToInt,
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
    """`value` modulo 2^bits as a signed number, as `ConstantInt` holds it."""
    mask = (1 << bits) - 1
    value &= mask
    return value - (1 << bits) if value >> (bits - 1) else value


@dataclass(slots=True, frozen=True)
class Extended:
    """`value` sign- or zero-extended to `bits`: a term of its own. The
    value may be a `Linear` form, an extension SCEV cannot push into a sum;
    only strength reduction makes those."""

    value: Value | Linear
    signed: bool
    bits: int


@dataclass(slots=True, frozen=True)
class Rec:
    """`{start,+,step}` of the loop with header `header`, as a term of the
    forms of a loop nested in it."""

    header: BasicBlock
    start: Linear
    step: Linear


@dataclass(slots=True, frozen=True)
class Quotient:
    """`numerator /u divisor`, an invariant quotient by a constant: SCEV's
    `SCEVUDivExpr`, made from `udiv`, `lshr` and masks."""

    numerator: Linear
    divisor: int


type Term = Value | Extended | Rec | Quotient


@dataclass(slots=True, frozen=True)
class Linear:
    """`constant + sum(factor * term)` modulo 2^bits.

    Terms are in the order of the `Recurrences` that made the form, without
    zero factors, so equal forms of one analysis compare equal."""

    bits: int
    constant: int = 0
    terms: tuple[tuple[Term, int], ...] = ()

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

    def is_invariant(self) -> bool:
        return self.step.is_zero()

    def is_constant(self) -> bool:
        return self.is_invariant() and self.start.is_constant()


def _all_ones(value: Value) -> bool:
    return isinstance(value, ConstantInt) and value.value == -1


def _unsigned_maximum(value: Value, depth: int = 0) -> int | None:
    """An upper bound of `value` read as unsigned, where the instructions
    computing it say so: a constant, a mask, a zero extension, a shift or
    quotient to the right."""
    if isinstance(value, ConstantInt):
        bits = type_bits(value.type)
        assert bits is not None
        return value.value % (1 << bits)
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
        bounds = [_unsigned_maximum(op, depth + 1) for op in value.operands]
        known = [bound for bound in bounds if bound is not None]
        return min(known) if known else None
    rhs = value.operands[1] if len(value.operands) == 2 else None
    if isinstance(value, (LShr, UDiv)) and isinstance(rhs, ConstantInt):
        divisor = rhs.value % (1 << bits)
        if isinstance(value, LShr):
            if divisor >= bits:
                return None
            divisor = 1 << divisor
        if divisor == 0:
            return None
        inner_maximum = _unsigned_maximum(value.operands[0], depth + 1)
        if inner_maximum is None:
            inner_maximum = (1 << bits) - 1
        return inner_maximum // divisor
    return None


def type_bits(type: Type) -> int | None:
    if isinstance(type, IntegerType):
        return type.bits
    if isinstance(type, PointerType):
        return POINTER_BITS
    return None


def _format_term(term: Term, name: Callable[[Value], str]) -> str:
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
        self._ranks: dict[Term, int] = {}
        self._analyses: dict[BasicBlock, Recurrences] = {}

    def of(self, header: BasicBlock) -> Recurrences:
        analysis = self._analyses.get(header)
        if analysis is None:
            loop = self.loops[header]
            analysis = Recurrences(header, loop.blocks, self)
        return analysis

    def _register(self, analysis: Recurrences) -> None:
        self._analyses.setdefault(analysis.header, analysis)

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
        if isinstance(term, Rec):
            return self.encloses(term.header, header)
        if isinstance(term, Quotient):
            return all(self.invariant_in(t, header) for t, _ in term.numerator.terms)
        if isinstance(term, Extended):
            value = term.value
            if isinstance(value, Linear):
                return all(self.invariant_in(t, header) for t, _ in value.terms)
            term = value
        return not (isinstance(term, Instruction) and term.parent in loop.blocks)

    def rank(self, term: Term) -> int:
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

    def add(self, a: Linear, b: Linear, factor: int = 1) -> Linear:
        """`a + factor * b`."""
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
        # Header phis being analysed, as the terms that stand for them
        # meanwhile, and the cache entries made since, which may depend on
        # those terms.
        self._pending: dict[tuple[Value, _Extension | None], Term] = {}
        self._provisional: list[tuple[Value, _Extension | None]] = []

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
        """`value` as a recurrence of the loop, or None."""
        return self._describe(value, None)

    def describe_extended(
        self, value: Value, signed: bool, bits: int
    ) -> Expression | None:
        """`value` sign- or zero-extended to `bits`, or None."""
        return self._describe(value, _Extension(signed, bits))

    def _describe(
        self, value: Value, extension: _Extension | None
    ) -> Expression | None:
        key = (value, extension)
        if key in self._cache:
            return self._cache[key]
        if (
            isinstance(value, Instruction)
            and not isinstance(value, Phi)
            and value.parent not in self.blocks
        ):
            self._warm_up(value)
        if key in self._pending:
            # A header phi being analysed stands for itself for now.
            return self._term_expression(value, extension)
        result = self._compute(value, extension)
        self._cache[key] = result
        if self._pending:
            self._provisional.append(key)
        return result

    def _warm_up(self, value: Instruction) -> None:
        """Describe the operands of `value` outside the loop bottom-up, so
        that long chains of them do not recurse deeply."""
        stack: list[tuple[Instruction, bool]] = [(value, False)]
        seen: set[Instruction] = {value}
        while stack:
            current, expanded = stack.pop()
            if expanded:
                if current is not value and (current, None) not in self._cache:
                    self._describe(current, None)
                continue
            stack.append((current, True))
            for operand in current.operands:
                if (
                    isinstance(operand, Instruction)
                    and not isinstance(operand, Phi)
                    and operand.parent not in self.blocks
                    and operand not in seen
                    and (operand, None) not in self._cache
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
        if self.is_invariant_value(value):
            if isinstance(value, Phi):
                outer = self._enclosing_recurrence(value, None)
                if outer is not None:
                    return outer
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
            return self._phi(value, None)
        return self._structural(value)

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
            operand = self.describe(value.operands[0])
            if operand is None:
                return None
            return Expression(
                value.type,
                self.truncate(operand.start, bits),
                self.truncate(operand.step, bits),
            )
        if isinstance(value, PtrToInt):
            operand = self.describe(value.operands[0])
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
            return self.describe(value)
        if isinstance(value, ConstantInt):
            number = value.value if extension.signed else value.value % (1 << own_bits)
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
            return self._term_expression(value, extension)
        assert isinstance(value, Instruction)
        result = self._extended_in_loop(value, extension)
        if result is None and extension.signed and self._known_non_negative(value):
            # As SCEV: the sign extension of a value known not to be
            # negative is its zero extension.
            return self._describe(value, _Extension(False, bits))
        return result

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
                maximum = _unsigned_maximum(bound)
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
            base = self.describe(value.operands[0])
            offset = self.describe(value.operands[1])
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
            if not isinstance(rhs, ConstantInt):
                return None
            own_bits = type_bits(value.type)
            assert own_bits is not None
            if isinstance(value, Shl):
                if not 0 <= rhs.value < own_bits:
                    return None
                factor = 1 << rhs.value
            elif extension is None or extension.signed:
                factor = rhs.value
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
        back edge adds the same invariant `step`."""
        if phi.parent is not self.header:
            return None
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
            same_constant = (
                isinstance(first, ConstantInt)
                and isinstance(other, ConstantInt)
                and first.value == other.value
            )
            if other is not first and not same_constant:
                return None
        start = self._describe(first, extension)
        if start is None or not start.is_invariant():
            return None

        key = (phi, extension)
        itself = self._term_expression(phi, extension)
        self._pending[key] = (
            phi if itself.base is not None else itself.start.terms[0][0]
        )
        outer_provisional = self._provisional
        self._provisional = []
        try:
            step: Linear | None = None
            for value in back:
                update = self._describe(value, extension)
                if update is None:
                    return None
                difference = self.combine(type, update, itself, -1)
                if difference is None or not difference.is_invariant():
                    return None
                if difference.base is not None:
                    return None
                # Neither this phi nor another under analysis may remain.
                pending = self._pending.values()
                if any(term in pending for term, _ in difference.start.terms):
                    return None
                if step is not None and difference.start != step:
                    return None
                step = difference.start
        finally:
            del self._pending[key]
            # Descriptions made meanwhile used the provisional phi.
            for provisional in self._provisional:
                self._cache.pop(provisional, None)
            self._provisional = outer_provisional
        assert step is not None
        return Expression(type, start.start, step, start.base)
