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
  the bits it shifts in from the top.
- `setcc` writes 0 or 1 into the low byte, which is zero from bit 1 on
  within that byte; the rest of the register stays as it was.
- An extension also passes on a narrower fact of its operand: `movzx` of a
  `setcc` result is zero from bit 1 on, in the whole register.
- `and` of two values is zero where either is; `or` and `xor` where both are.
"""

from __future__ import annotations

from ir.ir import OpResult
from isel.extension import Extension, ExtensionKind, Extensions, KnownExtensions
from mir.mioperation import FixedRegisterResult, RegisterClassResult

from .gen.instructions import (
    I_AND32ri,
    I_AND32rr,
    I_AND64ri32,
    I_AND64rr,
    I_MOV32ri,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOVSX32rm8,
    I_MOVSX32rm16,
    I_MOVSX32rr8,
    I_MOVSX32rr16,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_MOVSX64rr8,
    I_MOVSX64rr16,
    I_MOVSX64rr32,
    I_MOVZX32rm8,
    I_MOVZX32rm16,
    I_MOVZX32rr8,
    I_MOVZX32rr16,
    I_OR32rr,
    I_OR64rr,
    I_SAR32ri,
    I_SAR64ri,
    I_SETCCr,
    I_SHR32ri,
    I_SHR64ri,
    I_XOR32rr,
    I_XOR64rr,
)
from .gen.registers import X86SubReg

ZERO = ExtensionKind.ZERO
SIGN = ExtensionKind.SIGN

# The facts an extension instruction leaves, besides that of a 32-bit write.
EXTENSIONS: dict[object, Extensions] = {
    I_MOVZX32rr8: (Extension(8, ZERO),),
    I_MOVZX32rm8: (Extension(8, ZERO),),
    I_MOVZX32rr16: (Extension(16, ZERO),),
    I_MOVZX32rm16: (Extension(16, ZERO),),
    I_MOVSX32rr8: (Extension(8, SIGN, 32),),
    I_MOVSX32rm8: (Extension(8, SIGN, 32),),
    I_MOVSX32rr16: (Extension(16, SIGN, 32),),
    I_MOVSX32rm16: (Extension(16, SIGN, 32),),
    I_MOVSX64rr8: (Extension(8, SIGN),),
    I_MOVSX64rm8: (Extension(8, SIGN),),
    I_MOVSX64rr16: (Extension(16, SIGN),),
    I_MOVSX64rm16: (Extension(16, SIGN),),
    I_MOVSX64rr32: (Extension(32, SIGN),),
    I_MOVSX64rm32: (Extension(32, SIGN),),
}

_WRITES_32 = Extension(32, ZERO)

# Register forms of the extensions: the width they read, and whether they
# extend with the sign.
_EXTENDING_READS: dict[object, tuple[int, bool, int]] = {
    I_MOVZX32rr8: (8, False, 64),
    I_MOVZX32rr16: (16, False, 64),
    I_MOVSX32rr8: (8, True, 32),
    I_MOVSX32rr16: (16, True, 32),
    I_MOVSX64rr8: (8, True, 64),
    I_MOVSX64rr16: (16, True, 64),
    I_MOVSX64rr32: (32, True, 64),
}

_BITWISE: dict[object, tuple[bool, int]] = {
    I_AND32rr: (True, 32),
    I_AND64rr: (True, 64),
    I_OR32rr: (False, 32),
    I_OR64rr: (False, 64),
    I_XOR32rr: (False, 32),
    I_XOR64rr: (False, 64),
}


def _constant(value: int, width: int) -> Extension:
    """The fact of the constant `value`, as `width` bits."""
    value &= (1 << width) - 1
    if value < 1 << (width - 1):
        return Extension(value.bit_length(), ZERO)
    # Negative as `width` bits: its sign is set from bit `bits - 1` on.
    inverted = ~value & ((1 << width) - 1)
    return Extension(inverted.bit_length() + 1, SIGN, width)


def _writes_32(result: OpResult) -> bool:
    constraint = result.type
    return (
        isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        and constraint.subregister_index is X86SubReg.sub_32bit
    )


def _zero_bits(
    known: KnownExtensions, operation: OpResult | None, width: int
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


def _operand(result: OpResult, index: int) -> OpResult | None:
    value = result.owner.operands[index]._value
    return value if isinstance(value, OpResult) else None


def x86_extension_rule(result: OpResult, known: KnownExtensions) -> Extensions:
    operation = result.owner
    name = operation.name
    facts: list[Extension] = []
    if _writes_32(result):
        facts.append(_WRITES_32)
    facts.extend(EXTENSIONS.get(name, ()))
    properties = operation.properties
    extending = _EXTENDING_READS.get(name)
    if extending is not None:
        read, signed, width = extending
        source = operation.operands[0]._value
        if source is not None:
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
    elif (bitwise := _BITWISE.get(name)) is not None and result is operation.results[0]:
        conjunction, width = bitwise
        first = _zero_bits(known, _operand(result, 0), width)
        second = _zero_bits(known, _operand(result, 1), width)
        if conjunction and (first is not None or second is not None):
            bits = min(b for b in (first, second) if b is not None)
            facts.append(Extension(bits, ZERO))
        elif not conjunction and first is not None and second is not None:
            facts.append(Extension(max(first, second), ZERO))
    elif name in (I_MOV32ri, I_MOV64ri32, I_MOV64ri):
        value = getattr(properties, "src", None)
        if isinstance(value, int):
            facts.append(_constant(value, 32 if name is I_MOV32ri else 64))
    elif name in (I_AND32ri, I_AND64ri32) and result is operation.results[0]:
        mask = properties.src2 & ((1 << (32 if name is I_AND32ri else 64)) - 1)
        if name is I_AND32ri or mask < 1 << 31:
            facts.append(Extension(mask.bit_length(), ZERO))
    elif name in (I_SHR32ri, I_SHR64ri) and result is operation.results[0]:
        width = 32 if name is I_SHR32ri else 64
        count = properties.src2 % width
        if count:
            facts.append(Extension(width - count, ZERO))
    elif name in (I_SAR32ri, I_SAR64ri) and result is operation.results[0]:
        width = 32 if name is I_SAR32ri else 64
        count = properties.src2 % width
        if count:
            facts.append(Extension(width - count, SIGN, width))
    return tuple(facts)
