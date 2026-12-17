"""Index generated syntax by mnemonic, then try typed operand parsers."""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from functools import cache
from pathlib import Path
from typing import Any

from mir.mioperation import MIOperationName, ReadRegister, WriteRegister
from mir.registers import Register, RegisterClass
from x86.gen import instructions
from x86.operands import (
    CCODE,
    AddressOperand,
    BranchTargetOperand,
    CallTargetOperand,
    CCodeOperand,
    ConstantAddress,
    ImmediateOperand,
)

from .generate import PLACEHOLDER
from .operands import (
    CONDITIONS,
    SYMBOL,
    Address,
    AssemblyError,
    address,
    call_target,
    integer,
    register,
    split_operands,
    symbolic_immediate,
)

type ParsedOperand = Register | int | str | Address | CCODE | ConstantAddress


@dataclass(slots=True)
class Instruction:
    opcode: MIOperationName
    bindings: dict[str, ParsedOperand]
    line: int = 0

    def register_for(self, spec: ReadRegister | WriteRegister) -> Register:
        if isinstance(spec.constraint, Register):
            return spec.constraint
        value = self.bindings.get(spec.name or "")
        if not isinstance(value, Register):
            raise AssemblyError(f"missing register {spec.name} for {self.opcode.name}")
        return value


@dataclass(slots=True)
class Candidate:
    opcode: MIOperationName
    patterns: list[str]
    ties: list[list[str]]
    signed: list[str]
    conditions: dict[str, ParsedOperand]

    def match(self, operands: list[str]) -> Instruction:
        if len(operands) != len(self.patterns):
            raise AssemblyError("operand count does not match")
        bindings = dict(self.conditions)
        specs = {spec.name: spec for spec in self.opcode.operands_results if spec.name}
        for pattern, text in zip(self.patterns, operands, strict=True):
            placeholder = PLACEHOLDER.fullmatch(pattern)
            if placeholder is None:
                if text != pattern:
                    raise AssemblyError(f"expected {pattern}")
                continue
            name = placeholder[1] or placeholder[2]
            spec = specs.get(name)
            value: ParsedOperand
            if isinstance(spec, (ReadRegister, WriteRegister)):
                value = register(text)
                constraint = spec.constraint
                if isinstance(constraint, RegisterClass):
                    if value not in constraint:
                        raise AssemblyError(f"{text} is not in {constraint.name}")
                elif value is not constraint:
                    raise AssemblyError(f"expected %{constraint.asmname}")
            elif isinstance(spec, ImmediateOperand):
                if not text.startswith("$"):
                    raise AssemblyError("expected immediate starting with $")
                if not spec.rounding and re.match(r"[A-Za-z_.]", text[1:]):
                    value = symbolic_immediate(text[1:])
                else:
                    value = integer(text[1:])
                    upper = (1 << (spec.size - (name in self.signed))) - 1
                    if not -(1 << (spec.size - 1)) <= value <= upper:
                        raise AssemblyError(f"immediate does not fit {spec.size} bits")
            elif isinstance(spec, AddressOperand):
                value = address(text)
            elif isinstance(spec, BranchTargetOperand):
                if not re.fullmatch(SYMBOL, text):
                    raise AssemblyError("expected local branch label")
                value = text
            elif isinstance(spec, CallTargetOperand):
                value = call_target(text)
            else:
                raise AssemblyError(f"unsupported operand format for {name}")
            if name in bindings and bindings[name] != value:
                raise AssemblyError(f"inconsistent repeated operand {name}")
            bindings[name] = value
        for src, dst in self.ties:
            tied_value = bindings.get(src, bindings.get(dst))
            if tied_value is None:
                raise AssemblyError(f"missing tied operand {src}")
            if (
                src in bindings
                and dst in bindings
                and bindings[src] is not bindings[dst]
            ):
                raise AssemblyError("tied registers differ")
            bindings[src] = bindings[dst] = tied_value
        instruction = Instruction(self.opcode, bindings)
        for spec in self.opcode.operands_results:
            if isinstance(spec, (ReadRegister, WriteRegister)):
                instruction.register_for(spec)
        return instruction


def _index(records: list[dict[str, Any]]) -> dict[str, list[Candidate]]:
    index: dict[str, list[Candidate]] = {}
    for record in records:
        opcode = getattr(instructions, "I_" + record["name"], None)
        if not isinstance(opcode, MIOperationName):
            continue
        template = record["asm"]
        variants: list[tuple[str, dict[str, ParsedOperand]]] = [(template, {})]
        for spec in opcode.operands_results:
            if not isinstance(spec, CCodeOperand) or spec.name is None:
                continue
            variants = [
                (
                    template.replace("${" + spec.name + "}", suffix).replace(
                        "$" + spec.name, suffix
                    ),
                    {spec.name: condition},
                )
                for suffix, condition in CONDITIONS.items()
            ]
        for variant, conditions in variants:
            parts = variant.split(None, 1)
            if not parts or "$" in parts[0]:
                continue
            patterns = split_operands(parts[1]) if len(parts) == 2 else []
            candidate = Candidate(
                opcode, patterns, record["ties"], record["signed"], conditions
            )
            index.setdefault(parts[0], []).append(candidate)
    return index


@cache
def instruction_index() -> dict[str, list[Candidate]]:
    path = Path(__file__).with_name("gen") / "table.json"
    if not path.exists():
        raise AssemblyError("missing asm2mir/gen/table.json; run make generated")
    with path.open(encoding="utf-8") as stream:
        return _index(json.load(stream))


def match_instruction(text: str, line: int = 0) -> Instruction:
    parts = text.split(None, 1)
    mnemonic = parts[0]
    if mnemonic == "ret":
        mnemonic = "retq"
    elif mnemonic == "call":
        mnemonic = "callq"
    operands = split_operands(parts[1]) if len(parts) == 2 else []
    # PLT syntax unambiguously denotes an external tail call. Plain symbol
    # jumps are resolved against local labels/function declarations by the CFG
    # reader, so a misspelled local target remains an error.
    if mnemonic in ("jmp", "jmpq") and len(operands) == 1 and "@PLT" in operands[0]:
        return Instruction(
            instructions.I_TAILJMPd64, {"dst": call_target(operands[0])}, line
        )
    matches = []
    failures = []
    for candidate in instruction_index().get(mnemonic, []):
        try:
            matches.append(candidate.match(operands))
        except AssemblyError as error:
            failures.append(str(error))
    if not matches:
        details = "; ".join(dict.fromkeys(failures))
        raise AssemblyError(
            f"no supported instruction matches {text!r}"
            + (f": {details}" if details else "")
        )
    # Text does not select an encoding. For now accept a unique supported MIR
    # opcode; report ambiguities rather than silently choosing different effects.
    if len(matches) > 1:
        names = ", ".join(match.opcode.name for match in matches)
        raise AssemblyError(f"ambiguous instruction {text!r}: {names}")
    result = matches[0]
    result.line = line
    return result
