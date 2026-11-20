"""
Which x86 instructions leave the bits of a register above their value defined.

The rules of `x86_extension_rule()` for `isel/extension.py`:

- Any write to a 32-bit register clears bits 32 to 63: that is how x86-64
  works, whatever the instruction. It shows in the result constraint, whose
  subregister index is `sub_32bit`.
- `movzx` extends from 8 or 16 bits with zeros, `movsx` with the sign; the
  32-bit `movsx` forms sign-extend up to bit 31 only.
- `and` with a mask of low bits clears everything above the mask.
- A constant is extended from as few bits as it needs.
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

from typing import cast

from ir.ir import INVALID_VALUE, Operation, Value
from isel.extension import Extension, ExtensionKind, Extensions, KnownExtensions
from mir.mioperation import FixedRegisterResult, RegisterClassResult

from .gen.instructions import (
    I_AND32ri,
    I_AND64ri32,
    I_BEXTR64rm,
    I_BEXTR64rr,
    I_CRC32r64m8,
    I_CRC32r64m64,
    I_CRC32r64r8,
    I_CRC32r64r64,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32ri,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOVMSKPDrr,
    I_MOVMSKPSrr,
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
from .instruction_lists import BITWISE, EXTENSIONS, REGISTER_EXTENSIONS
from .operands import (
    AddressProperties,
    ImmediateSource2Properties,
    MemorySourceProperties,
)

ZERO = ExtensionKind.ZERO
SIGN = ExtensionKind.SIGN

# The facts an extension instruction leaves, besides that of a 32-bit write.
_EXTENSION_FACTS: dict[object, Extensions] = {
    name: (Extension(read, SIGN if signed else ZERO, width),)
    for name, (read, signed, width) in EXTENSIONS.items()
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


def _writes_32(result: Value) -> bool:
    constraint = result.type
    return (
        isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        and constraint.subregister_index is X86SubReg.sub_32bit
    )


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
    if _writes_32(result):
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
        mask = cast(ImmediateSource2Properties, properties).src2 & (
            (1 << (32 if name is I_AND32ri else 64)) - 1
        )
        if name is I_AND32ri or mask < 1 << 31:
            facts.append(Extension(mask.bit_length(), ZERO))
    elif name in (I_SHR32ri, I_SHR64ri) and result is operation.results[0]:
        width = 32 if name is I_SHR32ri else 64
        count = cast(ImmediateSource2Properties, properties).src2 % width
        bits = _zero_bits(known, _operand(result, 0), width)
        if bits is not None:
            bits = max(bits - count, 0)
        if count and (bits is None or bits > width - count):
            bits = width - count
        if bits is not None and bits < width:
            facts.append(Extension(bits, ZERO))
    elif name in (I_SHL32ri, I_SHL64ri) and result is operation.results[0]:
        width = 32 if name is I_SHL32ri else 64
        count = cast(ImmediateSource2Properties, properties).src2 % width
        bits = _zero_bits(known, _operand(result, 0), width)
        if bits is not None and bits + count < width:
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
        count = cast(ImmediateSource2Properties, properties).src2 % width
        if count:
            facts.append(Extension(width - count, SIGN, width))
    return tuple(facts)
