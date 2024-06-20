from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True)
class I64IMM:
    value: int


@dataclass(slots=True)
class I32IMM:
    value: int


@dataclass(slots=True)
class I16IMM:
    value: int


@dataclass(slots=True)
class I8IMM:
    value: int


@dataclass(slots=True)
class CCODE:
    value: int


IMMEDIATES = {
    "ccode": CCODE,
    "i64imm": I64IMM,
    "i32imm": I32IMM,
    "i16imm": I16IMM,
    "i8imm": I8IMM,
}

BRANCH_TARGET_IMMEDIATES: set[str] = {
    "brtarget",
    "brtarget8",
    "brtarget16",
    "brtarget32",
}
