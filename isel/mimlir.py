from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from target.instructions import InstructionKind
from target.registers import Register, RegisterClass

from .mlir import Block, Operation, OpOperand, Region, Type, Value


@dataclass(slots=True)
class FixedRegisterConstraint(Type):
    register: Register


@dataclass(slots=True)
class RegisterConstraint(Type):
    register_class: RegisterClass


@dataclass(slots=True)
class MIFunction(Region):
    exit: Block | None = None

    def entry(self) -> Block:
        return self.blocks[0]


@dataclass(slots=True)
class MIOperation(Operation):
    kind: InstructionKind = field(kw_only=True)
    operand_constraints: list[Type | None] = field(
        init=False, default_factory=list
    )
    data: Any | None = None

    def add_register_operand(
        self, constraint: Type, value: Value | None = None
    ) -> OpOperand:
        assert len(self.operands) == len(self.operand_constraints)
        operand = self.add_operand(value)
        self.operand_constraints.append(constraint)
        return operand
