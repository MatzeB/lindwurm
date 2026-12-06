"""Registers, formulas, legality and cost for loop strength reduction.

This is the vocabulary of `llvm_transform/strength_reduction.py`, after the
matching parts of LLVM's LoopStrengthReduce.cpp:

- A *register* is a value the loop keeps in a register: an `Expression` of
  `llvm_analysis/recurrence.py`, loop-invariant or a recurrence of the loop.
  `Registers` does the SCEV operations LSR needs on them: splitting into add
  operands, pulling out an immediate or a global, scaling, exact division,
  extending.
- A `Formula` computes a use as
  `base_global + base_offset + sum(base_regs) + scale * scaled_reg +
  unfolded_offset`, in LLVM's canonical form.
- `StrengthReductionPolicy` is what the target says: address modes, the cost
  of a scaled index, legal immediates, free truncation, how many registers
  there are, and how two costs compare.
- `Cost` rates a formula against the registers a solution already uses.

Offsets are 64-bit as LLVM's `Immediate`; where LLVM computes them with
unsigned wrapping, so do we (`wrap(..., 64)`). Registers are exact modulo
their width, so the exact divisions that LLVM can only do without overflow
are exact here without it; see doc/strength_reduction.md.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Protocol

from llvm_analysis.recurrence import (
    Expression,
    Extended,
    Linear,
    MinMax,
    Product,
    Quotient,
    Rec,
    Recurrences,
    Term,
    format_expression,
    wrap,
)
from llvm_ir.constants import ConstantInt
from llvm_ir.globals import GlobalValue
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_ir.values import Value

type Register = Expression

LOSER = (1 << 32) - 1


def i64(value: int) -> int:
    return wrap(value, 64)


def significant_bits(value: int) -> int:
    """APInt's `getSignificantBits()` of a 64-bit signed value."""
    return (value if value >= 0 else ~value).bit_length() + 1


class UseKind(Enum):
    """LLVM's `LSRUse::KindType`."""

    BASIC = auto()
    # A basic use outside the loop that may take a scale of -1.
    SPECIAL = auto()
    ADDRESS = auto()
    ICMP_ZERO = auto()


class StrengthReductionPolicy(Protocol):
    """What the target tells strength reduction, after LLVM's TTI hooks."""

    def legal_addressing_mode(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> bool:
        """`isLegalAddressingMode`: whether a memory access folds
        `base_global + offset + base + scale * index`."""
        ...

    def scaling_factor_cost(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> int:
        """`getScalingFactorCost` of a legal address mode."""
        ...

    def legal_add_immediate(self, value: int) -> bool: ...

    def legal_icmp_immediate(self, value: int) -> bool: ...

    def truncate_free(self, from_bits: int, to_bits: int) -> bool: ...

    def number_of_registers(self) -> int: ...

    def can_macro_fuse_compare(self) -> bool: ...

    def immediate_setup_cost(self, value: int, bits: int) -> int:
        """0 where a constant costs nothing to have, as `getIntImmCost` says
        `TCC_Free`."""
        ...

    def cost_less(self, a: Cost, b: Cost) -> bool:
        """`isLSRCostLess`."""
        ...


# ---------------------------------------------------------------- registers


class Registers:
    """SCEV-like operations on registers of one loop."""

    def __init__(self, recurrences: Recurrences) -> None:
        self.recurrences = recurrences

    def _integer(
        self, bits: int, start: Linear, step: Linear | None = None
    ) -> Register:
        rec = self.recurrences
        return Expression(IntegerType(bits), start, step or rec.linear(bits))

    def constant(self, bits: int, value: int) -> Register:
        return self._integer(bits, self.recurrences.linear(bits, value))

    @staticmethod
    def bits(register: Register) -> int:
        return register.start.bits

    @staticmethod
    def is_zero(register: Register) -> bool:
        return (
            register.base is None
            and register.start.is_zero()
            and register.step.is_zero()
        )

    @staticmethod
    def constant_value(register: Register) -> int | None:
        if register.base is not None or not register.step.is_zero():
            return None
        if register.start.terms:
            return None
        return register.start.constant

    @staticmethod
    def is_addrec(register: Register) -> bool:
        return not register.step.is_zero()

    @staticmethod
    def is_pointer(register: Register) -> bool:
        return isinstance(register.type, PointerType)

    @staticmethod
    def unknown_value(register: Register) -> Value | None:
        """The value of a register that is a single opaque value, SCEV's
        `SCEVUnknown`."""
        if register.step.terms or register.step.constant:
            return None
        start = register.start
        if register.base is not None:
            return register.base if start.is_zero() else None
        if start.constant or len(start.terms) != 1:
            return None
        term, factor = start.terms[0]
        if factor != 1 or isinstance(term, (Extended, Rec, Quotient, Product, MinMax)):
            return None
        return term

    @staticmethod
    def outer_recurrence(register: Register) -> Rec | None:
        """The recurrence of an enclosing loop that `register` is, as SCEV
        sees it: its pointer base belongs to the recurrence's start."""
        if not register.step.is_zero():
            return None
        start = register.start
        if start.constant or len(start.terms) != 1:
            return None
        term, factor = start.terms[0]
        if factor != 1 or not isinstance(term, Rec):
            return None
        return term

    def _single(self, bits: int, term: Term, factor: int = 1) -> Register:
        rec = self.recurrences
        return self._integer(bits, rec.linear(bits, 0, [(term, factor)]))

    def _collect(
        self, linear: Linear, base: Value | None, depth: int
    ) -> list[Register]:
        """`CollectSubexprs` of the invariant `base + linear`: its add
        operands in SCEV's order of complexity (the constant, extensions,
        products, recurrences, opaque values), a recurrence of an enclosing
        loop split into its start's operands and what remains of it."""
        bits = linear.bits
        parts: list[tuple[int, Register]] = []
        # A sum of several operands is an add, whose operands are one level
        # deeper; the pointer base belongs to a recurrence's start.
        absorbed = any(isinstance(t, Rec) and f == 1 for t, f in linear.terms)
        operands = (
            bool(linear.constant)
            + len(linear.terms)
            + (base is not None and not absorbed)
        )
        inner_depth = depth + 1 if operands > 1 else depth
        if linear.constant:
            parts.append((0, self.constant(bits, linear.constant)))
        for term, factor in linear.terms:
            if isinstance(term, Rec) and factor == 1:
                # The start, the pointer base with it, then the rest.
                inner, rest, kept = self._split_recurrence(term, base, inner_depth)
                base = None
                parts.extend((3, part) for part in inner)
                remainder = self._single(bits, rest)
                if kept is not None:
                    remainder = Expression(
                        kept.type, remainder.start, remainder.step, kept
                    )
                parts.append((3, remainder))
                continue
            if factor != 1:
                rank = 2
            elif isinstance(term, Extended):
                rank = 1
            elif isinstance(term, (Quotient, Product)):
                rank = 2
            elif isinstance(term, MinMax):
                rank = 3
            else:
                rank = 4
            parts.append((rank, self._single(bits, term, factor)))
        if base is not None:
            parts.append((5, self.from_base(base, bits)))
        parts.sort(key=lambda item: item[0])
        return [part for _, part in parts]

    def _split_recurrence(
        self, term: Rec, base: Value | None, depth: int
    ) -> tuple[list[Register], Rec, Value | None]:
        """`CollectSubexprs` of a recurrence of an enclosing loop: the parts
        split off its start, the recurrence that remains, and the pointer
        base that stays in its start. What remains of a nested recurrence
        of yet another loop stays in its start, and a start as deep as
        `depth` 3 stays whole, base included."""
        if depth >= 3 or (term.start.is_zero() and base is None):
            return [], term, base
        rec = self.recurrences
        start = term.start
        bits = start.bits
        nested = start.terms[0][0] if len(start.terms) == 1 else None
        # A start that is one recurrence of yet another loop, the pointer
        # base folded into its start as SCEV does.
        nested_alone = (
            isinstance(nested, Rec) and not start.constant and start.terms[0][1] == 1
        )
        if depth >= 2 and not nested_alone:
            # The start, one level deeper, stays whole with the base:
            # `{(4 + @a),+,804}` splits into `4 + @a` and `{0,+,804}`.
            whole = Expression(
                IntegerType(bits) if base is None else base.type,
                start,
                rec.linear(bits),
                base,
            )
            return [whole], Rec(term.header, rec.linear(bits), term.step), None
        if nested_alone:
            assert isinstance(nested, Rec)
            # What remains of the nested recurrence stays in this one's start
            # (LLVM: "unless it is part of a nested recurrence that does not
            # pertain to this loop").
            inner, rest, kept = self._split_recurrence(nested, base, depth + 1)
            if rest is nested and not inner:
                return [], term, kept
            remains = rec.linear(bits, 0, [(rest, 1)])
            return inner, Rec(term.header, remains, term.step), kept
        inner = self._collect(start, base, depth + 1)
        return inner, Rec(term.header, rec.linear(bits), term.step), None

    def subexpressions(self, register: Register) -> list[Register]:
        """`CollectSubexprs`: the add operands of `register`, a recurrence
        split into its start's and `{0,+,step}`, in that order."""
        rec = self.recurrences
        bits = self.bits(register)
        if not self.is_addrec(register):
            return self._collect(register.start, register.base, 0)
        if register.base is None and register.start.is_zero():
            return [register]
        parts = self._collect(register.start, register.base, 1)
        parts.append(self._integer(bits, rec.linear(bits), register.step))
        return parts

    def from_base(self, base: Value, bits: int) -> Register:
        zero = self.recurrences.linear(bits)
        return Expression(base.type, zero, zero, base)

    def add(self, a: Register, b: Register, factor: int = 1) -> Register | None:
        """`a + factor * b`, or None where that would scale or add pointers."""
        if self.bits(a) != self.bits(b):
            return None
        type: Type = IntegerType(self.bits(a))
        if self.is_pointer(a) and self.is_pointer(b):
            # Only pointers with the same base subtract to an integer.
            if factor != -1 or a.base is not b.base:
                return None
        elif self.is_pointer(b):
            if factor != 1:
                return None
            type = b.type
        elif self.is_pointer(a):
            type = a.type
        return self.recurrences.combine(type, a, b, factor)

    def sum(self, registers: Iterable[Register]) -> Register | None:
        result: Register | None = None
        for register in registers:
            result = register if result is None else self.add(result, register)
            if result is None:
                return None
        return result

    def add_constant(self, register: Register, value: int) -> Register:
        result = self.add(register, self.constant(self.bits(register), value))
        assert result is not None
        return result

    def multiply(self, register: Register, factor: int) -> Register | None:
        if self.is_pointer(register):
            return None
        rec = self.recurrences
        return self._integer(
            self.bits(register),
            rec.scale(register.start, factor),
            rec.scale(register.step, factor),
        )

    def extract_immediate(self, register: Register) -> tuple[int, Register]:
        """`ExtractImmediate`: the constant added to `register`, and the
        register without it."""
        immediate, start = self._extract_immediate(register.start)
        if not immediate:
            return 0, register
        return immediate, Expression(register.type, start, register.step, register.base)

    def _extract_immediate(self, linear: Linear) -> tuple[int, Linear]:
        """The constant of `linear`, or where a recurrence is its operand of
        lowest complexity, that of the recurrence's start. As in LLVM, a
        constant that does not fit 64 bits stays where it is."""
        rec = self.recurrences
        if linear.constant:
            if i64(linear.constant) != linear.constant:
                return 0, linear
            return linear.constant, rec.linear(linear.bits, 0, linear.terms)
        recs = [t for t, f in linear.terms if isinstance(t, Rec) and f == 1]
        simpler = [t for t, f in linear.terms if f != 1 or isinstance(t, Extended)]
        if len(recs) != 1 or simpler:
            return 0, linear
        (term,) = recs
        immediate, start = self._extract_immediate(term.start)
        if not immediate:
            return 0, linear
        others = [(t, f) for t, f in linear.terms if t is not term]
        inner = Rec(term.header, start, term.step)
        return immediate, rec.linear(linear.bits, 0, [*others, (inner, 1)])

    def extract_symbol(self, register: Register) -> tuple[GlobalValue | None, Register]:
        """`ExtractSymbol`: a global the pointer is based on, and the pointer
        without it."""
        if not isinstance(register.base, GlobalValue):
            return None, register
        return register.base, Expression(register.type, register.start, register.step)

    def exact_divide(self, register: Register, divisor: int) -> Register | None:
        """`getExactSDiv` by a constant: a register that `divisor` times is
        `register`. Modular arithmetic makes the division exact whenever each
        coefficient divides."""
        if divisor == 1:
            return register
        if self.is_pointer(register):
            return None
        if divisor == 0:
            return None

        def divide(linear: Linear) -> Linear | None:
            if linear.constant % divisor:
                return None
            terms: list[tuple[Term, int]] = []
            for term, factor in linear.terms:
                if isinstance(term, Rec) and factor == 1:
                    start = divide(term.start)
                    step = divide(term.step)
                    if start is None or step is None:
                        return None
                    terms.append((Rec(term.header, start, step), 1))
                    continue
                if factor % divisor:
                    return None
                # The coefficients are signed; the quotient of each is exact.
                terms.append((term, _signed_quotient(factor, divisor)))
            return self.recurrences.linear(
                linear.bits, _signed_quotient(linear.constant, divisor), terms
            )

        start = divide(register.start)
        step = divide(register.step)
        if start is None or step is None:
            return None
        return self._integer(self.bits(register), start, step)

    def any_extend(self, register: Register, bits: int) -> Register | None:
        """A register of `bits` whose truncation is `register`, as SCEV's
        `getAnyExtendExpr` finds it: a recurrence extends its start and step;
        a truncated value is the value itself; an extension extends the same
        way further; a negative constant is sign-extended; a constant plus a
        multiple of one term distributes the extension where its range
        proves it does not wrap; an opaque value, any other constant and any
        other sum are zero-extended, the sum as a whole."""
        if self.is_pointer(register):
            return None
        rec = self.recurrences
        narrow = self.bits(register)

        def extend(linear: Linear) -> Linear | None:
            if not linear.terms:
                return rec.linear(bits, wrap(linear.constant, narrow))
            if linear.constant or len(linear.terms) != 1 or linear.terms[0][1] != 1:
                distributed = self._distribute_extension(linear, bits)
                if distributed is not None:
                    return distributed
                # An extension of the sum as a whole.
                return rec.linear(bits, 0, [(Extended(linear, False, bits), 1)])
            term = linear.terms[0][0]
            if isinstance(term, Rec):
                # Into the recurrence's start and step.
                start = extend(term.start)
                step = extend(term.step)
                if start is None or step is None:
                    return None
                return rec.linear(bits, 0, [(Rec(term.header, start, step), 1)])
            if _term_bits(term) < bits:
                if isinstance(term, Extended):
                    term = Extended(term.value, term.signed, bits)
                elif isinstance(term, (Quotient, Product, MinMax)):
                    term = Extended(linear, False, bits)
                else:
                    term = Extended(term, False, bits)
            return rec.linear(bits, 0, [(term, 1)])

        start = extend(register.start)
        step = extend(register.step)
        if start is None or step is None:
            return None
        return self._integer(bits, start, step)

    def _distribute_extension(self, linear: Linear, bits: int) -> Linear | None:
        """`c + f * x` zero- or else sign-extended to `bits` term by term,
        where its range shows that neither the product nor the sum wraps,
        which is how SCEV finds the flags that let an extension distribute
        over a sum with a constant or a product with one."""
        if len(linear.terms) != 1:
            return None
        term, factor = linear.terms[0]
        narrow = linear.bits
        manager = self.recurrences.manager
        for signed in (False, True):
            if manager.value_range(linear, signed) is None:
                continue
            if isinstance(term, Extended):
                inner = term.value
                inner_bits = (
                    inner.bits if isinstance(inner, Linear) else _term_bits(inner)
                )
                # A zero extension of a sign extension does not fold.
                if inner_bits > narrow or (term.signed and not signed):
                    continue
                extended: Term = Extended(inner, term.signed, bits)
            elif isinstance(term, Value) and isinstance(term.type, IntegerType):
                own = _term_bits(term)
                if own <= narrow:
                    extended = Extended(term, signed, bits)
                else:
                    # A truncated value: extending it back gives the value
                    # where it fits the narrow type.
                    alone = manager.linear(own, 0, [(term, 1)])
                    known = manager.value_range(alone, signed)
                    if known is None or own != bits:
                        continue
                    if not _fits_bits(known, narrow, signed):
                        continue
                    extended = term
            else:
                continue
            constant = (
                wrap(linear.constant, narrow)
                if signed
                else linear.constant % (1 << narrow)
            )
            coefficient = wrap(factor, narrow) if signed else factor % (1 << narrow)
            return manager.linear(bits, constant, [(extended, coefficient)])
        return None

    def setup_cost(self, register: Register, policy: StrengthReductionPolicy) -> int:
        """`getSetupCost`: roughly the instructions the preheader needs. A
        recurrence costs what its start does."""
        return self._setup(register.start, register.base, policy)

    def _setup(
        self, linear: Linear, base: Value | None, policy: StrengthReductionPolicy
    ) -> int:
        if not linear.terms and base is None:
            return policy.immediate_setup_cost(linear.constant, linear.bits)
        cost = 0
        if linear.constant:
            cost += policy.immediate_setup_cost(linear.constant, linear.bits)
        for term, factor in linear.terms:
            if isinstance(term, Rec):
                # The pointer base is part of the recurrence's start.
                cost += self._setup(term.start, base, policy)
                base = None
            elif isinstance(term, Quotient):
                # The numerator and the divisor.
                cost += self._setup(term.numerator, None, policy) + 1
                cost += 0 if factor == 1 else 1
            elif isinstance(term, Extended) and isinstance(term.value, Linear):
                cost += self._setup(term.value, None, policy)
                cost += 0 if factor == 1 else 1
            elif isinstance(term, MinMax):
                for operand in term.operands:
                    cost += self._setup(operand, None, policy)
                cost += 0 if factor == 1 else 1
            elif isinstance(term, Product):
                # The operands of the product, the constant among them.
                for operand in term.factors:
                    if isinstance(operand, Linear):
                        cost += self._setup(operand, None, policy)
                    else:
                        single = self.recurrences.linear(term.bits, 0, [(operand, 1)])
                        cost += self._setup(single, None, policy)
                cost += 0 if factor == 1 else 1
            else:
                # An opaque value or extension costs 1, a product the
                # constant too.
                cost += 1 if factor == 1 else 2
        if base is not None:
            cost += 1
        return cost

    def format(self, register: Register) -> str:
        return format_expression(register, _name)


def _signed_quotient(a: int, b: int) -> int:
    quotient = abs(a) // abs(b)
    return quotient if (a < 0) == (b < 0) else -quotient


def _fits_bits(known: tuple[int, int], bits: int, signed: bool) -> bool:
    if signed:
        return -(1 << (bits - 1)) <= known[0] and known[1] < 1 << (bits - 1)
    return known[0] >= 0 and known[1] < 1 << bits


def _term_bits(term: Term) -> int:
    if isinstance(term, Extended):
        return term.bits
    if isinstance(term, Rec):
        return term.start.bits
    if isinstance(term, Quotient):
        return term.numerator.bits
    if isinstance(term, (Product, MinMax)):
        return term.bits
    type = term.type
    if isinstance(type, IntegerType):
        return type.bits
    return 64


def _name(value: Value) -> str:
    if isinstance(value, ConstantInt):
        return str(value.value)
    if isinstance(value, GlobalValue):
        return f"@{value.name}"
    return f"%{value.name}"


def linear_quotient(a: Linear, b: Linear) -> int | None:
    """`getExactSDiv(a, b)` for strides, ignoring significant bits: the
    constant `a / b` where SCEV would find it."""
    if a == b:
        return 1
    if not b.terms:
        if a.terms or b.constant == 0 or a.constant % b.constant:
            return None
        return _signed_quotient(a.constant, b.constant)
    if a.constant or b.constant or len(a.terms) != 1 or len(b.terms) != 1:
        return None
    (term_a, factor_a), (term_b, factor_b) = a.terms[0], b.terms[0]
    if term_a != term_b or factor_a % factor_b:
        return None
    return _signed_quotient(factor_a, factor_b)


# ------------------------------------------------------------------ formulas


@dataclass(slots=True)
class Formula:
    base_global: GlobalValue | None = None
    base_offset: int = 0
    has_base_reg: bool = False
    scale: int = 0
    base_regs: list[Register] = field(default_factory=list)
    scaled_reg: Register | None = None
    unfolded_offset: int = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def copy(self) -> Formula:
        return Formula(
            self.base_global,
            self.base_offset,
            self.has_base_reg,
            self.scale,
            list(self.base_regs),
            self.scaled_reg,
            self.unfolded_offset,
        )

    def is_canonical(self) -> bool:
        assert self.scale == 0 or self.scaled_reg is not None
        if self.scaled_reg is None:
            return len(self.base_regs) <= 1
        if self.scale != 1:
            return True
        if not self.base_regs:
            return False
        if Registers.is_addrec(self.scaled_reg):
            return True
        return not any(Registers.is_addrec(reg) for reg in self.base_regs)

    def canonicalize(self) -> None:
        """Two registers or more use the scaled register; `1 * reg` is `reg`;
        the recurrence goes into the scaled register."""
        if self.is_canonical():
            return
        if not self.base_regs:
            assert self.scaled_reg is not None and self.scale == 1
            self.base_regs.append(self.scaled_reg)
            self.scale = 0
            self.scaled_reg = None
            return
        if self.scaled_reg is None:
            self.scaled_reg = self.base_regs.pop()
            self.scale = 1
        if not Registers.is_addrec(self.scaled_reg):
            for index, reg in enumerate(self.base_regs):
                if Registers.is_addrec(reg):
                    self.base_regs[index], self.scaled_reg = self.scaled_reg, reg
                    break
        assert self.is_canonical()

    def unscale(self) -> bool:
        """`reg1 + 1*reg2` becomes `reg1 + reg2`."""
        if self.scale != 1:
            return False
        assert self.scaled_reg is not None
        self.scale = 0
        self.base_regs.append(self.scaled_reg)
        self.scaled_reg = None
        return True

    def has_zero_end(self) -> bool:
        if self.unfolded_offset or self.base_offset:
            return False
        return len(self.base_regs) == 1 and self.scaled_reg is None

    def num_regs(self) -> int:
        return (self.scaled_reg is not None) + len(self.base_regs)

    def type(self) -> Type | None:
        if self.base_regs:
            return self.base_regs[0].type
        if self.scaled_reg is not None:
            return self.scaled_reg.type
        if self.base_global is not None:
            return self.base_global.type
        return None

    def delete_base_reg(self, index: int) -> None:
        """LLVM's `deleteBaseReg`: the last register takes its place."""
        last = len(self.base_regs) - 1
        if index != last:
            self.base_regs[index] = self.base_regs[last]
        self.base_regs.pop()

    def references(self, register: Register) -> bool:
        return register == self.scaled_reg or register in self.base_regs

    def registers(self) -> list[Register]:
        result = list(self.base_regs)
        if self.scaled_reg is not None:
            result.append(self.scaled_reg)
        return result

    def key(self) -> frozenset[tuple[Register, int]]:
        """The registers as a multiset, for uniquing."""
        counts: dict[Register, int] = {}
        for reg in self.registers():
            counts[reg] = counts.get(reg, 0) + 1
        return frozenset(counts.items())

    def format(self, registers: Registers) -> str:
        parts: list[str] = []
        if self.base_global is not None:
            parts.append(f"@{self.base_global.name}")
        if self.base_offset:
            parts.append(str(self.base_offset))
        for reg in self.base_regs:
            parts.append(f"reg({registers.format(reg)})")
        if self.has_base_reg and not self.base_regs:
            parts.append("**error: has_base_reg**")
        if self.scale:
            scaled = self.scaled_reg
            assert scaled is not None
            parts.append(f"{self.scale}*reg({registers.format(scaled)})")
        if self.unfolded_offset:
            parts.append(f"imm({self.unfolded_offset})")
        return " + ".join(parts) if parts else "0"


# ------------------------------------------------------------------ legality


def am_completely_folded(
    policy: StrengthReductionPolicy,
    kind: UseKind,
    access: Type | None,
    base_global: GlobalValue | None,
    base_offset: int,
    has_base_reg: bool,
    scale: int,
) -> bool:
    """`isAMCompletelyFolded` for one offset."""
    if kind is UseKind.ADDRESS:
        return policy.legal_addressing_mode(
            access, base_global, base_offset, has_base_reg, scale
        )
    if kind is UseKind.ICMP_ZERO:
        if base_global is not None:
            return False
        # An icmp has two operands; no more than two non-trivial parts.
        if scale != 0 and has_base_reg and base_offset:
            return False
        # A scale of -1 folds by putting the register on the other side.
        if scale not in (0, -1):
            return False
        if base_offset:
            # base + offset compares with -offset; -1*scaled + offset with
            # offset.
            if scale == 0:
                base_offset = i64(-base_offset)
            return policy.legal_icmp_immediate(base_offset)
        return True
    if kind is UseKind.BASIC:
        return base_global is None and scale == 0 and base_offset == 0
    return base_global is None and scale in (0, -1) and base_offset == 0


def am_completely_folded_range(
    policy: StrengthReductionPolicy,
    min_offset: int,
    max_offset: int,
    kind: UseKind,
    access: Type | None,
    base_global: GlobalValue | None,
    base_offset: int,
    has_base_reg: bool,
    scale: int,
) -> bool:
    """`isAMCompletelyFolded` for every offset from `min_offset` to
    `max_offset`, which must not overflow."""
    low = base_offset + min_offset
    high = base_offset + max_offset
    if low != i64(low) or high != i64(high):
        return False
    return am_completely_folded(
        policy, kind, access, base_global, low, has_base_reg, scale
    ) and am_completely_folded(
        policy, kind, access, base_global, high, has_base_reg, scale
    )


def legal_use(
    policy: StrengthReductionPolicy,
    min_offset: int,
    max_offset: int,
    kind: UseKind,
    access: Type | None,
    formula: Formula,
) -> bool:
    """`isLegalUse`: whether the expander can build `formula` for the use."""
    return am_completely_folded_range(
        policy,
        min_offset,
        max_offset,
        kind,
        access,
        formula.base_global,
        formula.base_offset,
        formula.has_base_reg,
        formula.scale,
    ) or (
        # A sum of base registers in one base register.
        formula.scale == 1
        and am_completely_folded_range(
            policy,
            min_offset,
            max_offset,
            kind,
            access,
            formula.base_global,
            formula.base_offset,
            True,
            0,
        )
    )


def always_foldable(
    policy: StrengthReductionPolicy,
    kind: UseKind,
    access: Type | None,
    base_global: GlobalValue | None,
    base_offset: int,
    has_base_reg: bool,
) -> bool:
    """`isAlwaysFoldable`: whether the offset folds whatever the registers."""
    if base_offset == 0 and base_global is None:
        return True
    scale = -1 if kind is UseKind.ICMP_ZERO else 1
    if not has_base_reg and scale == 1:
        scale = 0
        has_base_reg = True
    return am_completely_folded(
        policy, kind, access, base_global, base_offset, has_base_reg, scale
    )


# ---------------------------------------------------------------------- cost


@dataclass(slots=True)
class Cost:
    """LLVM's `TargetTransformInfo::LSRCost`."""

    insns: int = 0
    num_regs: int = 0
    addrec_cost: int = 0
    num_iv_muls: int = 0
    num_base_adds: int = 0
    imm_cost: int = 0
    setup_cost: int = 0
    scale_cost: int = 0

    def copy(self) -> Cost:
        return Cost(
            self.insns,
            self.num_regs,
            self.addrec_cost,
            self.num_iv_muls,
            self.num_base_adds,
            self.imm_cost,
            self.setup_cost,
            self.scale_cost,
        )

    def lose(self) -> None:
        self.insns = self.num_regs = self.addrec_cost = self.num_iv_muls = LOSER
        self.num_base_adds = self.imm_cost = self.setup_cost = LOSER
        self.scale_cost = LOSER

    def is_loser(self) -> bool:
        return self.num_regs == LOSER

    def format(self) -> str:
        text = f"{self.insns} instruction{'s' if self.insns != 1 else ''} "
        text += f"{self.num_regs} reg{'s' if self.num_regs != 1 else ''}"
        if self.addrec_cost:
            text += f", with addrec cost {self.addrec_cost}"
        if self.num_iv_muls:
            text += f", plus {self.num_iv_muls} IV mul"
        if self.num_base_adds:
            text += f", plus {self.num_base_adds} base add"
            text += "s" if self.num_base_adds != 1 else ""
        if self.scale_cost:
            text += f", plus {self.scale_cost} scale cost"
        if self.imm_cost:
            text += f", plus {self.imm_cost} imm cost"
        if self.setup_cost:
            text += f", plus {self.setup_cost} setup cost"
        return text
