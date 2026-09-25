"""Add recurrences of one loop, the part of ScalarEvolution that loop strength
reduction needs.

`Recurrences(header, blocks)` describes integer and pointer values of the loop
with header `header` and blocks `blocks` (nested loops included) as

    {start,+,step}      the value start + k * step in iteration k,

where `start` and `step` are `Linear` forms `constant + sum(factor * term)`
over loop-invariant terms. A step of zero describes an invariant value. All
arithmetic is modulo 2^bits of the value's width, so every description is
exact for every input without reasoning about overflow. The analysis opens:

- header phis whose values on entry agree and whose back-edge values add an
  invariant to the phi;
- `add`, `sub`, `or disjoint`, `PtrAdd`, and `mul`/`shl` by a constant;
- `trunc` and `ptrtoint`;
- `sext`/`zext` where the operand is computed with `nsw`/`nuw` arithmetic
  from counters whose updates carry the same flag: a wrapped value is then
  poison, and anything may replace poison. The extension of an invariant is
  an `Extended` term.

Instructions outside the loop are described by their operands as well, as
SCEV folds them: before the loop that makes invariant expressions of the
values they compute from, after it the recurrence at the exit.

A pointer value has a `base`, the one pointer term that is not scaled, as
SCEV's pointer base: pointer arithmetic adds integers to it, and only the
difference of two pointers with the same base is an integer. Other terms are
integers: values defined outside the loop, constants other than integers,
and `Extended` values; a pointer among them stands for its `ptrtoint`, and a
term wider than its form is read truncated. Values
of outer loops are terms of this one: strength reduction transforms innermost
loops only. `describe()` returns None for what the analysis cannot express,
which includes any other instruction of the loop. The design is in
doc/strength_reduction.md.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass

from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt, ConstantPointerNull
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NSW,
    FLAG_NUW,
    Add,
    Mul,
    Or,
    Phi,
    PtrAdd,
    PtrToInt,
    SExt,
    Shl,
    Sub,
    Trunc,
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


type Term = Value | Extended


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


def type_bits(type: Type) -> int | None:
    if isinstance(type, IntegerType):
        return type.bits
    if isinstance(type, PointerType):
        return POINTER_BITS
    return None


def _format_term(term: Term, name: Callable[[Value], str]) -> str:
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


class Recurrences:
    """The descriptions of one loop's values, computed on demand."""

    def __init__(self, header: BasicBlock, blocks: set[BasicBlock]) -> None:
        self.header = header
        self.blocks = blocks
        self._ranks: dict[Term, int] = {}
        self._cache: dict[tuple[Value, _Extension | None], Expression | None] = {}
        # Header phis being analysed, as the terms that stand for them
        # meanwhile, and the cache entries made since, which may depend on
        # those terms.
        self._pending: dict[tuple[Value, _Extension | None], Term] = {}
        self._provisional: list[tuple[Value, _Extension | None]] = []

    # Linear forms.

    def _rank(self, term: Term) -> int:
        rank = self._ranks.get(term)
        if rank is None:
            rank = self._ranks[term] = len(self._ranks)
        return rank

    def linear(
        self, bits: int, constant: int = 0, terms: Iterable[tuple[Term, int]] = ()
    ) -> Linear:
        """The form `constant + sum(factor * term)`, normalized."""
        factors: dict[Term, int] = {}
        for term, factor in terms:
            factors[term] = factors.get(term, 0) + factor
        normalized = sorted(
            (
                (term, wrap(factor, bits))
                for term, factor in factors.items()
                if wrap(factor, bits)
            ),
            key=lambda item: self._rank(item[0]),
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
        return self.add(self.linear(a.bits), a, factor)

    def truncate(self, a: Linear, bits: int) -> Linear:
        return self.linear(bits, a.constant, a.terms)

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
            return self._term_expression(value, extension)
        assert isinstance(value, Instruction)
        if isinstance(value, Phi):
            return self._phi(value, extension)
        if isinstance(value, (SExt, ZExt)):
            inner = value.operands[0]
            if isinstance(value, ZExt) or extension.signed:
                # sext(sext x) and zext(zext x) extend once; sext(zext x) is
                # zext x.
                return self._describe(inner, _Extension(isinstance(value, SExt), bits))
            return None
        return self._arithmetic(value, extension)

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
