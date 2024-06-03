from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(slots=True, frozen=True)
class RegisterClass:
    name: str
    registers: list[Register] = field(init=False, default_factory=list)


@dataclass(slots=True, frozen=True)
class Register:
    name: str


# TODO: generate from tablegen spec


REGISTERS: dict[str, Register] = {}


def _make_register(name: str) -> Register:
    register = Register(name)
    REGISTERS[name] = register
    return register


REG_RAX = _make_register("RAX")
REG_RBX = _make_register("RBX")
REG_RCX = _make_register("RCX")
REG_RDX = _make_register("RDX")
REG_RSI = _make_register("RSI")
REG_RDI = _make_register("RDI")
REG_RBP = _make_register("RBP")
REG_RSP = _make_register("RSP")
REG_R8 = _make_register("R8")
REG_R9 = _make_register("R9")
REG_R10 = _make_register("R10")
REG_R11 = _make_register("R11")
REG_R12 = _make_register("R12")
REG_R13 = _make_register("R13")
REG_R14 = _make_register("R14")
REG_R15 = _make_register("R15")

REG_RIP = _make_register("RIP")


REGCLS_GR64 = RegisterClass("GR64")
REGCLS_GR64.registers.extend(
    (REG_RAX, REG_RBX, REG_RCX, REG_RDX, REG_RSI, REG_RDI, REG_RBP, REG_RSP)
)
