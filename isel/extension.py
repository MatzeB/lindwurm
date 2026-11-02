"""
What a register holds above the bits a value needs.

A value narrower than its register is defined only in its low bits; the rest
of the register may be anything. Where an instruction happens to leave those
bits zero or copies of the value's sign bit, a later extension of the value is
redundant. This module records such facts about MIR values and answers
whether a value is already extended the way a user needs it.

## Interface

An `Extension(bits, kind, width)` says that bits `bits` to `width - 1` of the
register are zero (`ExtensionKind.ZERO`) or copies of bit `bits - 1`
(`ExtensionKind.SIGN`). A value can have several: a sign extension from 8 to
32 bits that also clears bits 32 to 63 is two. No fact means nothing is
known, which is always safe to assume.

`KnownExtensions` computes the facts of a value on demand and caches them.
Which instruction leaves which facts is target knowledge, supplied as an
`ExtensionRule` for operation results; the rule may ask the
`KnownExtensions` about the operands. A block argument has the facts all its
incoming values share. With ``infer_argument_cycles=True``, transparent cycles
carry the facts of their entering definitions; an unseeded cycle establishes
nothing. The default stops at cycles, preserving preallocation value boundaries.
`is_extended()` asks whether a value's facts imply a wanted extension.
While constructing a CFG, use `infer_block_arguments=False`: even resolved
incoming values cannot establish a fact until every incoming edge exists.

The facts describe the register, not an LLVM type: a value zero-extended from
8 bits is also zero-extended from 16, and sign-extended from 9. So one value
answers for every narrower or wider view of it.

A cache is only valid while the operations and CFG it looked at stay the
same; create a new `KnownExtensions` for each pass that asks. Missing operand
values yield conservative facts, but adding predecessors can invalidate facts
already inferred from block arguments.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from enum import Enum

from ir.ir import INVALID_VALUE, Block, Operation, Value


class ExtensionKind(Enum):
    ZERO = "zero"
    SIGN = "sign"


@dataclass(slots=True, frozen=True)
class Extension:
    """Bits `bits` to `width - 1` are zero, or copies of bit `bits - 1`."""

    bits: int
    kind: ExtensionKind
    width: int = 64

    def implies(self, bits: int, kind: ExtensionKind, width: int) -> bool:
        """Whether this fact makes the bits from `bits` up to `width` zero or
        copies of bit `bits - 1`, as `kind` asks."""
        if self.width < width:
            return False
        if kind is ExtensionKind.ZERO:
            return self.kind is ExtensionKind.ZERO and self.bits <= bits
        # Zero from `b` bits is sign from any wider width: bit `b` is zero and
        # so is everything above.
        if self.kind is ExtensionKind.ZERO:
            return self.bits < bits
        return self.bits <= bits


type Extensions = tuple[Extension, ...]
type ExtensionRule = Callable[[Value, "KnownExtensions"], Extensions]


def _meet_one(a: Extension, b: Extension) -> Extension | None:
    """The strongest fact both `a` and `b` imply."""
    width = min(a.width, b.width)
    if a.kind is b.kind:
        bits = max(a.bits, b.bits)
        kind = a.kind
    else:
        zero, sign = (a, b) if a.kind is ExtensionKind.ZERO else (b, a)
        bits = max(zero.bits + 1, sign.bits)
        kind = ExtensionKind.SIGN
    return Extension(bits, kind, width) if bits < width else None


def meet(a: Extensions, b: Extensions) -> Extensions:
    """The facts that hold for a value that is either `a` or `b`."""
    result: list[Extension] = []
    for fact_a in a:
        for fact_b in b:
            fact = _meet_one(fact_a, fact_b)
            if fact is not None and fact not in result:
                result.append(fact)
    return tuple(result)


def implies_all(facts: Sequence[Extension], wanted: Sequence[Extension]) -> bool:
    """Whether every fact in `wanted` follows from one in `facts`."""
    return all(
        any(fact.implies(want.bits, want.kind, want.width) for fact in facts)
        for want in wanted
    )


@dataclass(slots=True)
class KnownExtensions:
    rule: ExtensionRule
    infer_block_arguments: bool = field(default=True, kw_only=True)
    infer_argument_cycles: bool = field(default=False, kw_only=True)
    _cache: dict[Value, Extensions] = field(default_factory=dict)
    _pending: set[Value] = field(default_factory=set)

    def facts(self, value: Value) -> Extensions:
        cached = self._cache.get(value)
        if cached is not None:
            return cached
        if value in self._pending:
            # A cycle through block arguments: assume nothing.
            return ()
        self._pending.add(value)
        try:
            if isinstance(value.owner, Operation):
                result = self.rule(value, self)
            elif isinstance(value.owner, Block):
                result = self._block_argument(value)
            else:
                result = ()
        finally:
            self._pending.discard(value)
        self._cache[value] = result
        return result

    def _block_argument(self, argument: Value) -> Extensions:
        assert isinstance(argument.owner, Block)
        if not self.infer_block_arguments:
            return ()
        if self.infer_argument_cycles:
            return self._argument_graph(argument)
        edges = argument.owner.ins
        if not edges:
            return ()
        result: Extensions | None = None
        for edge in edges:
            incoming = edge.operands[argument.number].value
            if incoming is INVALID_VALUE:
                return ()
            facts = self.facts(incoming)
            result = facts if result is None else meet(result, facts)
            if not result:
                return ()
        return result or ()

    def _argument_graph(self, argument: Value) -> Extensions:
        # Follow forwarding arguments together: a backedge does not erase a
        # fact established by every definition entering their cycle. Stop at
        # operations, whose transfer rules establish or weaken register facts.
        pending = [argument]
        seen: set[Value] = set()
        parents: dict[Value, set[Value]] = {}
        anchored: set[Value] = set()
        result: Extensions | None = None
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            assert isinstance(current.owner, Block)
            if not current.owner.ins:
                return ()
            for edge in current.owner.ins:
                incoming = edge.operands[current.number].value
                if incoming is INVALID_VALUE:
                    # Not selected yet.
                    return ()
                cached = self._cache.get(incoming)
                if isinstance(incoming.owner, Block) and cached is None:
                    parents.setdefault(incoming, set()).add(current)
                    pending.append(incoming)
                    continue
                facts = self.facts(incoming) if cached is None else cached
                result = facts if result is None else meet(result, facts)
                if not result:
                    return ()
                anchored.add(current)

        # Every contributing component needs a path to a real definition.
        # A separate unseeded cycle cannot borrow another input's guarantee.
        pending = list(anchored)
        while pending:
            for parent in parents.get(pending.pop(), ()):
                if parent not in anchored:
                    anchored.add(parent)
                    pending.append(parent)
        if anchored != seen:
            return ()
        return result or ()

    def is_extended(
        self, value: Value, bits: int, kind: ExtensionKind, width: int
    ) -> bool:
        """Whether bits `bits` to `width - 1` of `value`'s register are
        known to be zero or copies of bit `bits - 1`, as `kind` asks."""
        return any(fact.implies(bits, kind, width) for fact in self.facts(value))
