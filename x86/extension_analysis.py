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

The x86 instruction rules include:

- Any write to a 32-bit register clears bits 32 to 63: that is how x86-64
  works. It shows in the result constraint, whose subregister index is
  `sub_32bit`. The results of `_MAY_NOT_WRITE_32` are the exception: inline
  assembly may write the whole register or, with an output tied to an
  input, nothing at all, and `cmpxchg` leaves EAX alone when it succeeds.
  `bsf` and `bsr` of zero write nothing either; the result is then the
  fallback selection put there, a small constant or an undefined value.
- `movzx` extends from 8 or 16 bits with zeros, `movsx` with the sign; the
  32-bit `movsx` forms sign-extend up to bit 31 only.
- `and` with a mask of low bits clears everything above the mask.
- A constant is extended from as few bits as it needs.
- A 32-bit integer product fits in the sum of its factors' unsigned bit
  widths. A sum needs at most one bit more than its widest input.
- A right shift by a constant clears (`shr`) or copies the sign into (`sar`)
  the bits it shifts in from the top, and `shr` moves a zero extension of
  its operand down by as many bits; a left shift by a constant, or an `lea`
  of just a scaled index, moves one up.
- 64-bit `crc32` writes its 32-bit CRC zero-extended to 64 bits.
- `movmsk` writes one bit per lane, zero above them, and `pextrb`/`pextrw`
  the lane's 8 or 16 bits.
- `setcc` writes 0 or 1 into the low byte, which is zero from bit 1 on
  within that byte; the rest of the register stays as it was.
- An extension also passes on a narrower fact of its operand: `movzx` of a
  `setcc` result is zero from bit 1 on, in the whole register.
- `and` of two values is zero where either is; `or` and `xor` where both are.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from typing import cast

from ir.ir import INVALID_VALUE, Block, Operation, Value
from isel.extensions import ExtensionKind
from mir.mioperation import FixedRegisterResult, RegisterClassResult

from .gen.instructions import (
    I_LCMPXCHG32,
    I_ADD32ri,
    I_ADD32rr,
    I_AND32ri,
    I_AND64ri32,
    I_BEXTR64rm,
    I_BEXTR64rr,
    I_CMPXCHG32rm,
    I_CMPXCHG32rr,
    I_CRC32r64m8,
    I_CRC32r64m64,
    I_CRC32r64r8,
    I_CRC32r64r64,
    I_IMUL32rr,
    I_IMUL32rri,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32ri,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOVMSKPDrr,
    I_MOVMSKPSrr,
    I_MOVZX32rr8_NOREX,
    I_PEXTRBrri,
    I_PEXTRWrri,
    I_PMOVMSKBrr,
    I_SAR32ri,
    I_SAR64ri,
    I_SETCCr,
    I_SHL32ri,
    I_SHL64ri,
    I_SHR32ri,
    I_SHR64ri,
    I_VMOVMSKPDrr,
    I_VMOVMSKPDYrr,
    I_VMOVMSKPSrr,
    I_VMOVMSKPSYrr,
    I_VPEXTRBrri,
    I_VPEXTRWrri,
    I_VPMOVMSKBrr,
)
from .gen.registers import X86SubReg
from .inline_asm import INLINE_ASM
from .instruction_lists import BITWISE, EXTENSIONS, REGISTER_EXTENSIONS
from .operands import (
    AddressProperties,
    ImmediateSource2Properties,
    MemorySourceProperties,
    immediate_number,
)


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
        if kind is not ExtensionKind.SIGN:
            return False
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


ZERO = ExtensionKind.ZERO
SIGN = ExtensionKind.SIGN

# The facts an extension instruction leaves, besides that of a 32-bit write.
_EXTENSION_FACTS: dict[object, Extensions] = {
    **{
        name: (Extension(read, SIGN if signed else ZERO, width),)
        for name, (read, signed, width) in EXTENSIONS.items()
    },
    # The NOREX form can read a high byte. The result has eight bits,
    # regardless of what is known about the low byte of the source.
    I_MOVZX32rr8_NOREX: (Extension(8, ZERO),),
}

_WRITES_32 = Extension(32, ZERO)

# The lanes of each `movmsk`, the bits it writes; the 32 of `vpmovmskb`
# with YMM are those of any 32-bit write.
_MOVMSK_LANES: dict[object, int] = {
    I_MOVMSKPDrr: 2,
    I_VMOVMSKPDrr: 2,
    I_MOVMSKPSrr: 4,
    I_VMOVMSKPSrr: 4,
    I_VMOVMSKPDYrr: 4,
    I_VMOVMSKPSYrr: 8,
    I_PMOVMSKBrr: 16,
    I_VPMOVMSKBrr: 16,
}

# The 64-bit CRC32 forms, whose last result is the 32-bit CRC in 64 bits.
_CRC32_64 = (I_CRC32r64r8, I_CRC32r64m8, I_CRC32r64r64, I_CRC32r64m64)

# The bits of the lane a `pextrb`/`pextrw` writes, zero-extended.
_EXTRACT_BITS: dict[object, int] = {
    I_PEXTRBrri: 8,
    I_VPEXTRBrri: 8,
    I_PEXTRWrri: 16,
    I_VPEXTRWrri: 16,
}


def _constant(value: int, width: int) -> Extension:
    """The fact of the constant `value`, as `width` bits."""
    value &= (1 << width) - 1
    if value < 1 << (width - 1):
        return Extension(value.bit_length(), ZERO)
    # Negative as `width` bits: its sign is set from bit `bits - 1` on.
    inverted = ~value & ((1 << width) - 1)
    return Extension(inverted.bit_length() + 1, SIGN, width)


# Operations with a `sub_32bit` result whose register may keep its upper half.
_MAY_NOT_WRITE_32 = INLINE_ASM | {I_CMPXCHG32rm, I_CMPXCHG32rr, I_LCMPXCHG32}


def writes_32(result: Value) -> bool:
    """Whether an operation writes `result` as a 32-bit register, which
    clears the upper half."""
    constraint = result.type
    return (
        isinstance(result.owner, Operation)
        and isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        and constraint.subregister_index is X86SubReg.sub_32bit
        and result.owner.name not in _MAY_NOT_WRITE_32
    )


def _shift_count(properties: object, width: int) -> int | None:
    """The count of an immediate shift as the hardware masks it, or None if
    it is a symbol's address."""
    count = immediate_number(cast(ImmediateSource2Properties, properties).src2)
    return None if count is None else count % width


def _zero_bits(
    known: KnownExtensions, operation: Value | None, width: int
) -> int | None:
    """The fewest bits a value is zero-extended from within `width`, if any."""
    if operation is None:
        return None
    bits = [
        fact.bits
        for fact in known.facts(operation)
        if fact.kind is ZERO and fact.width >= width
    ]
    return min(bits) if bits else None


def _operand(result: Value, index: int) -> Value | None:
    assert isinstance(result.owner, Operation)
    value = result.owner.operands[index].value
    return value if isinstance(value.owner, Operation) else None


def _lea_zero_bits(
    known: KnownExtensions, result: Value, address: AddressProperties, width: int
) -> int | None:
    """Below how many bits the sum a LEA computes lies, where its terms are
    known zero-extended and its displacement is a small nonnegative number:
    each term is less than 2**bits of the widest, and each further term
    can carry one bit more. A scaled index alone moves its fact up, a sum
    of two narrow values (`lea (%rcx,%rcx)` for a narrow `x << 1`, doc/x86_isel.md)
    gains a bit."""
    constant = address.address
    if address.segment is not None or (
        constant is not None
        and (constant.symbol_or_stackaddress is not None or constant.offset < 0)
    ):
        return None
    terms: list[int] = []
    if address.base >= 0:
        bits = _zero_bits(known, _operand(result, address.base), width)
        if bits is None:
            return None
        terms.append(bits)
    if address.index >= 0:
        bits = _zero_bits(known, _operand(result, address.index), width)
        if bits is None:
            return None
        terms.append(bits + address.scale)
    offset = constant.offset if constant is not None else 0
    if offset:
        terms.append(offset.bit_length())
    if not terms:
        return None
    return max(terms) + len(terms) - 1


def x86_extension_rule(result: Value, known: KnownExtensions) -> Extensions:
    operation = result.owner
    assert isinstance(operation, Operation)
    name = operation.name
    facts: list[Extension] = []
    if writes_32(result):
        facts.append(_WRITES_32)
    facts.extend(_EXTENSION_FACTS.get(name, ()))
    properties = operation.properties
    extending = REGISTER_EXTENSIONS.get(name)
    if extending is not None:
        read, signed, width = extending
        source = operation.operands[0].value
        if source is not INVALID_VALUE:
            kind = SIGN if signed else ZERO
            for fact in known.facts(source):
                # A fact within the bits read survives the extension.
                if (
                    fact.bits < read
                    and fact.width >= read
                    and (fact.kind is kind or (signed and fact.kind is ZERO))
                ):
                    facts.append(Extension(fact.bits, fact.kind, width))
    elif name is I_SETCCr:
        facts.append(Extension(1, ZERO, 8))
    elif (bitwise := BITWISE.get(name)) is not None and result is operation.results[0]:
        conjunction, width = bitwise
        first = _zero_bits(known, _operand(result, 0), width)
        second = _zero_bits(known, _operand(result, 1), width)
        if conjunction and (first is not None or second is not None):
            bits = min(b for b in (first, second) if b is not None)
            facts.append(Extension(bits, ZERO))
        elif not conjunction and first is not None and second is not None:
            facts.append(Extension(max(first, second), ZERO))
    elif name in (I_BEXTR64rr, I_BEXTR64rm) and result is operation.results[-2]:
        # BMI control uses two bytes, not a modulo-width shift count.
        control = operation.operands[1].value.owner
        if isinstance(control, Operation) and control.name in (
            I_MOV32ri,
            I_MOV64ri32,
            I_MOV64ri,
        ):
            value = getattr(control.properties, "src", None)
            if isinstance(value, int):
                start = value & 255
                length = (value >> 8) & 255
                bits = min(length, 64 - start) if start < 64 else 0
                if bits < 64:
                    facts.append(Extension(bits, ZERO))
    elif name in (I_MOV32ri, I_MOV64ri32, I_MOV64ri):
        value = getattr(properties, "src", None)
        if isinstance(value, int):
            facts.append(_constant(value, 32 if name is I_MOV32ri else 64))
    elif name in (I_AND32ri, I_AND64ri32) and result is operation.results[0]:
        mask = immediate_number(cast(ImmediateSource2Properties, properties).src2)
        if mask is not None:
            mask &= (1 << (32 if name is I_AND32ri else 64)) - 1
            if name is I_AND32ri or mask < 1 << 31:
                facts.append(Extension(mask.bit_length(), ZERO))
    elif name in (I_IMUL32rr, I_IMUL32rri, I_ADD32rr, I_ADD32ri) and (
        result is operation.results[0]
    ):
        left = _zero_bits(known, _operand(result, 0), 32)
        if name is I_IMUL32rri or name is I_ADD32ri:
            number = immediate_number(cast(ImmediateSource2Properties, properties).src2)
            right = None if number is None else (number & 0xFFFFFFFF).bit_length()
        else:
            right = _zero_bits(known, _operand(result, 1), 32)
        if left is not None and right is not None:
            bits = (
                left + right
                if name is I_IMUL32rr or name is I_IMUL32rri
                else max(left, right) + 1
            )
            if bits < 32:
                facts.append(Extension(bits, ZERO))
    elif name in (I_SHR32ri, I_SHR64ri) and result is operation.results[0]:
        width = 32 if name is I_SHR32ri else 64
        count = _shift_count(properties, width)
        bits = _zero_bits(known, _operand(result, 0), width)
        if bits is not None:
            # A shift by an unknown count keeps the zeros above.
            bits = max(bits - (count or 0), 0)
        if count and (bits is None or bits > width - count):
            bits = width - count
        if bits is not None and bits < width:
            facts.append(Extension(bits, ZERO))
    elif name in (I_SHL32ri, I_SHL64ri) and result is operation.results[0]:
        width = 32 if name is I_SHL32ri else 64
        count = _shift_count(properties, width)
        bits = _zero_bits(known, _operand(result, 0), width)
        if bits is not None and count is not None and bits + count < width:
            facts.append(Extension(bits + count, ZERO))
    elif name in (I_LEA64_32r, I_LEA64r):
        address = cast(MemorySourceProperties, properties).src
        width = 32 if name is I_LEA64_32r else 64
        bits = _lea_zero_bits(known, result, address, width)
        if bits is not None and bits < width:
            facts.append(Extension(bits, ZERO))
    elif name in _CRC32_64 and result is operation.results[-1]:
        facts.append(Extension(32, ZERO))
    elif (lanes := _MOVMSK_LANES.get(name)) is not None:
        facts.append(Extension(lanes, ZERO))
    elif (bits := _EXTRACT_BITS.get(name)) is not None:
        facts.append(Extension(bits, ZERO))
    elif name in (I_SAR32ri, I_SAR64ri) and result is operation.results[0]:
        width = 32 if name is I_SAR32ri else 64
        count = _shift_count(properties, width)
        if count:
            facts.append(Extension(width - count, SIGN, width))
    return tuple(facts)
