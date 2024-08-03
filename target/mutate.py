from __future__ import annotations

from dataclasses import dataclass

from ir.mlir import Operation, OpOperand


@dataclass(slots=True, frozen=True)
class CommutationInfo:
    index0: int
    index1: int

    def commute(self, operation: Operation) -> None:
        index0 = self.index0
        index1 = self.index1
        operands = operation.operands
        operand0 = operands[index0]
        operand1 = operands[index1]
        assert isinstance(operand0, OpOperand)
        assert isinstance(operand1, OpOperand)
        value0 = operand0.value
        value1 = operand1.value
        operand0.set(value1)
        operand1.set(value0)
