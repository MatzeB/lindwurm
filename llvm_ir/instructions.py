from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Iterable, Sequence

from .basic_block import BasicBlock, Instruction
from .types import FunctionType, Type, typ_i1, typ_void
from .values import Value


class Predicate(Enum):
    EQ = 0
    NE = 1
    SLT = 2
    SGT = 3
    SLE = 4
    SGE = 5
    ULT = 6
    UGT = 7
    ULE = 8
    UGE = 9
    OEQ = 10
    ONE = 11
    OLT = 12
    OGT = 13
    OLE = 14
    OGE = 15
    ORD = 16
    UNO = 17
    UEQ = 18
    UNE = 19


class Return(Instruction):
    def __init__(self, parent: BasicBlock | None, value: Value | None) -> None:
        if value is None:
            operands: list[Value] = []
        else:
            operands = [value]
        Instruction.__init__(
            self, type=typ_void, operands=operands, parent=parent
        )

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    OP_VALUE = 0


class Br(Instruction):
    def __init__(
        self, parent: BasicBlock | None, operands: Sequence[Value]
    ) -> None:
        assert len(operands) >= 1
        super().__init__(type=typ_void, operands=operands, parent=parent)


class Phi(Instruction):
    def __init__(
        self, parent: BasicBlock | None, type: Type, operands: Sequence[Value]
    ) -> None:
        operands_len = len(operands)
        assert operands_len >= 2 and (operands_len % 2) == 0
        Instruction.__init__(self, type=type, operands=operands, parent=parent)

    def get_operand_for(self, bb: BasicBlock) -> Value:
        operands = self.operands
        index = 0
        num_operands = len(operands)
        while index < num_operands:
            if operands[index + 1] == bb:
                return operands[index]
            index += 2
        raise ValueError("no operand matches basic block")


@dataclass(slots=True)
class ComparisonOp(Instruction):
    pred: Predicate = field(init=False, default=Predicate.EQ)

    def __init__(
        self, parent: BasicBlock | None, pred: Predicate, lhs: Value, rhs: Value
    ) -> None:
        Instruction.__init__(
            self, type=typ_i1, operands=(lhs, rhs), parent=parent
        )
        self.pred = pred

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Load(Instruction):
    align: int

    def __init__(
        self, parent: BasicBlock | None, datatype: Type, ptr: Value, align: int
    ) -> None:
        Instruction.__init__(
            self, type=datatype, operands=(ptr,), parent=parent
        )
        self.align = align

    OP_ptr = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Store(Instruction):
    align: int

    def __init__(
        self, parent: BasicBlock | None, value: Value, ptr: Value, align: int
    ) -> None:
        Instruction.__init__(
            self, type=typ_void, operands=(value, ptr), parent=parent
        )
        self.align = align

    OP_value = 0
    OP_ptr = 1

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Call(Instruction):
    function_type: FunctionType

    def __init__(
        self,
        parent: BasicBlock | None,
        function_type: FunctionType,
        target: Value,
        arguments: Iterable[Value],
    ) -> None:
        return_type = function_type.return_type
        Instruction.__init__(
            self, type=return_type, operands=(target, *arguments), parent=parent
        )
        self.function_type = function_type

    OP_target = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class ICmp(ComparisonOp):
    pass


class FCmp(ComparisonOp):
    pass


class BinOp(Instruction):
    def __init__(
        self,
        parent: BasicBlock | None,
        type: Type,
        lhs: Value,
        rhs: Value,
    ) -> None:
        Instruction.__init__(
            self, type=type, operands=(lhs, rhs), parent=parent
        )


class Add(BinOp):
    pass


class Sub(BinOp):
    pass


class FAdd(BinOp):
    pass


class FSub(BinOp):
    pass


class Mul(BinOp):
    pass


class FMul(BinOp):
    pass


class UDiv(BinOp):
    pass


class SDiv(BinOp):
    pass


class FDiv(BinOp):
    pass


class URem(BinOp):
    pass


class SRem(BinOp):
    pass


class FRem(BinOp):
    pass


class Shl(BinOp):
    pass


class LShr(BinOp):
    pass


class AShr(BinOp):
    pass


class And(BinOp):
    pass


class Or(BinOp):
    pass


class Xor(BinOp):
    pass
