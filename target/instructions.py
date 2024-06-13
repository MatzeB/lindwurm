from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class InstructionKind:
    name: str
    asmstring: str


def make_instruction_kind(name: str, asmstring: str) -> InstructionKind:
    return InstructionKind(name=name, asmstring=asmstring)
