"""Small, strict parsers for AT&T operand forms."""

from __future__ import annotations

import re
from dataclasses import dataclass

from mir.registers import Register, SubRegIndex, get_recursive_sub_register
from mir.symbol import SymbolName
from x86.gen import registers
from x86.gen.registers import CLS_GR64, R_EFLAGS, X86SubReg
from x86.operands import CCODE, ConstantAddress, RelocationType


class AssemblyError(ValueError):
    """Invalid or unsupported input; callers attach source line information."""


REGISTERS = {
    reg.asmname: reg
    for reg in vars(registers).values()
    if isinstance(reg, Register) and reg.asmname
}
SYMBOL = r"[A-Za-z_.$][\w.$]*"
INTEGER = r"[+-]?(?:0[xX][0-9a-fA-F]+|0[0-7]*|[1-9][0-9]*)"
CONDITIONS = {
    name: CCODE(number)
    for number, aliases in enumerate(
        (
            "o",
            "no",
            "b c nae",
            "ae nb nc",
            "e z",
            "ne nz",
            "be na",
            "a nbe",
            "s",
            "ns",
            "p pe",
            "np po",
            "l nge",
            "ge nl",
            "le ng",
            "g nle",
        )
    )
    for name in aliases.split()
}


def integer(text: str) -> int:
    if not re.fullmatch(INTEGER, text):
        raise AssemblyError(f"expected integer, got {text!r}")
    unsigned = text.lstrip("+-").lower()
    base = 16 if unsigned.startswith("0x") else 8 if unsigned.startswith("0") else 10
    return int(text, base)


def register(text: str) -> Register:
    if not text.startswith("%") or text[1:] not in REGISTERS:
        raise AssemblyError(f"expected register, got {text!r}")
    return REGISTERS[text[1:]]


def symbolic_immediate(text: str) -> ConstantAddress:
    match = re.fullmatch(rf"({SYMBOL})([+-](?:0[xX][\da-fA-F]+|\d+))?", text)
    if match is None:
        raise AssemblyError(f"unsupported symbolic immediate {text!r}")
    return ConstantAddress(
        integer(match[2]) if match[2] else 0,
        RelocationType.ABSOLUTE,
        SymbolName(match[1]),
    )


def call_target(text: str) -> ConstantAddress:
    match = re.fullmatch(rf"({SYMBOL})(@PLT)?", text)
    if match is None:
        raise AssemblyError(f"unsupported direct call target {text!r}")
    return ConstantAddress(
        0,
        RelocationType.PLT if match[2] else RelocationType.RIPREL,
        SymbolName(match[1]),
    )


def register_view(reg: Register) -> tuple[Register, SubRegIndex | None]:
    """Use one SSA variable per GPR, with the access width on the constraint.

    A 32-bit write defines the entire 64-bit register (zero extension). Smaller
    writes require a merge operation and are rejected by the lowering stage.
    """
    if reg in CLS_GR64 or reg is R_EFLAGS:
        return reg, None
    for full in CLS_GR64:
        for index in (
            X86SubReg.sub_32bit,
            X86SubReg.sub_16bit,
            X86SubReg.sub_8bit,
            X86SubReg.sub_8bit_hi,
        ):
            if get_recursive_sub_register(full, index) is reg:
                return full, index
    raise AssemblyError(f"unsupported register %{reg.asmname}")


def split_operands(text: str) -> list[str]:
    result = []
    start = depth = 0
    for index, char in enumerate(text):
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
        elif char == "," and depth == 0:
            result.append(text[start:index].strip())
            start = index + 1
        if depth < 0 or depth > 1:
            raise AssemblyError("invalid addressing parentheses")
    if depth:
        raise AssemblyError("unclosed addressing parentheses")
    if text:
        result.append(text[start:].strip())
    if any(not part for part in result):
        raise AssemblyError("empty operand")
    return result


@dataclass(slots=True)
class Address:
    constant: ConstantAddress
    base: Register | None = None
    index: Register | None = None
    scale: int = 0


def address(text: str) -> Address:
    if text.startswith(("$", "%")):
        raise AssemblyError("expected memory address, got immediate or register")
    match = re.fullmatch(r"([^()]*)\(([^()]*)\)", text)
    displacement = text if match is None else match[1].strip()
    base = index = None
    scale = 0
    rip = False
    if match is not None:
        parts = [part.strip() for part in match[2].split(",")]
        if len(parts) > 3:
            raise AssemblyError("too many address components")
        if parts[0] == "%rip":
            rip = True
        elif parts[0]:
            base = register(parts[0])
            if base not in CLS_GR64:
                raise AssemblyError("address base must be a 64-bit GPR")
        if len(parts) >= 2 and parts[1]:
            index = register(parts[1])
            if index not in CLS_GR64 or index is registers.R_RSP:
                raise AssemblyError("invalid address index register")
        if len(parts) == 3:
            factor = integer(parts[2])
            if index is None or factor not in (1, 2, 4, 8):
                raise AssemblyError("address scale requires an index and 1, 2, 4, or 8")
            scale = factor.bit_length() - 1
        if rip and len(parts) != 1:
            raise AssemblyError("RIP-relative addressing cannot have an index")
        if not rip and base is None and index is None:
            raise AssemblyError("empty address")
    symbol: SymbolName | None = None
    offset = 0
    relocation = RelocationType.RIPREL if rip else RelocationType.ABSOLUTE
    if displacement:
        if re.fullmatch(INTEGER, displacement):
            offset = integer(displacement)
        else:
            symbolic = re.fullmatch(
                rf"({SYMBOL})(@GOTPCREL)?([+-](?:0[xX][\da-fA-F]+|\d+))?",
                displacement,
            )
            if symbolic is None:
                raise AssemblyError(f"unsupported address {text!r}")
            symbol = SymbolName(symbolic[1])
            if symbolic[2]:
                if not rip:
                    raise AssemblyError("GOTPCREL requires %rip")
                relocation = RelocationType.GOTPCREL
            if symbolic[3]:
                offset = integer(symbolic[3])
    elif match is None:
        raise AssemblyError("empty address")
    if rip and symbol is None:
        raise AssemblyError("RIP-relative address requires a symbol")
    return Address(ConstantAddress(offset, relocation, symbol), base, index, scale)
