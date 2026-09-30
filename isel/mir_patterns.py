"""Typed pattern access to generic MIR.

These views borrow operations and block arguments; operands, uses, and edges
always come from MIR. LLVM objects are used only for types, constant payloads,
and the attributes retained by the frontend. Builders create generic MIR, so
target expansions can feed the same selector without a second frontend.
"""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from typing import Any, ClassVar

from ir.ir import (
    TERMINATOR,
    Block,
    BlockArgument,
    Operation,
    OperationName,
    OpOperand,
    OpResult,
)
from ir.ir import Value as IRValue
from isel import generic_ops as ops
from isel.llvm2mir import (
    GeneratedSource,
    LegalizedIntegerType,
    LLVMSource,
    LLVMValueType,
)
from llvm_ir.constants import Constant
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import FLAG_NNEG as FLAG_NNEG
from llvm_ir.instructions import Predicate, TailCallKind, shuffle_mask
from llvm_ir.types import FunctionType, IntegerType, Type, VectorType, typ_i1, typ_void
from llvm_ir.values import Value as LLVMValue
from mir.mifunction import MIFunction
from mir.mistate import type_state


@dataclass(slots=True)
class PatternAttributes:
    attributes: dict[str, Any] = field(default_factory=dict)
    source: object = field(default=None, repr=False)


@dataclass(slots=True, eq=False)
class Use:
    user: Any = field(repr=False)
    index: int


class Node:
    graph: Graph
    value: IRValue

    @property
    def type(self) -> Type:
        return self.graph.type_of(self.value)

    @property
    def uses(self) -> list[Use]:
        return [
            Use(
                self.graph.instruction(use.owner)
                if isinstance(use, OpOperand)
                else getattr(use, "owner", None),
                use.number,
            )
            for use in self.value.uses
            if not isinstance(use, OpOperand) or use.value.type is not type_state
        ]

    @property
    def name(self) -> str | None:
        return getattr(self.value, "name", None)


class Parameter(Node):
    value: BlockArgument

    def __init__(self, graph: Graph, value: BlockArgument) -> None:
        self.graph, self.value = graph, value

    @property
    def parent(self) -> BasicBlock:
        return self.graph.block(self.value.owner)

    @property
    def number(self) -> int:
        return self.value.index - 1

    @property
    def attributes(self) -> tuple[Any, ...]:
        if self.value.owner is self.graph.function.entry():
            return self.graph.source.arguments[self.number].attributes
        return ()

    def get_operand_for(self, predecessor: BasicBlock) -> Value:
        matches = [
            edge for edge in self.value.owner.ins if edge.source is predecessor.block
        ]
        assert matches
        values = [edge.operands[self.value.index].value for edge in matches]
        assert all(value is values[0] for value in values)
        return self.graph.wrap(values[0])


class Instruction(Node):
    opcode: ClassVar[OperationName]
    operation: Operation

    @classmethod
    def wrap(cls, graph: Graph, operation: Operation) -> Instruction:
        result = object.__new__(cls)
        result.graph, result.operation = graph, operation
        data = [value for value in operation.results if value.type is not type_state]
        if data:
            result.value = data[0]
        return result

    def build(
        self,
        parent: BasicBlock | None,
        typ: Type,
        operands: Iterable[Value],
        **attributes: Any,
    ) -> None:
        if parent is None:
            self._pending = (typ, tuple(operands), attributes)
            return
        self.graph = parent.graph
        self.operation = Operation(
            self.opcode, parent.block, PatternAttributes(attributes)
        )
        for operand in operands:
            self.operation.add_operand(self.graph.unwrap(operand))
        if typ is not typ_void:
            self.value = self.operation.add_result(LLVMValueType(typ))
            self.graph.values[self.value] = self
        self.graph.instructions[self.operation] = self

    @property
    def type(self) -> Type:
        if "_pending" in self.__dict__:
            return self._pending[0]
        if not self.operation.results or self.operation.results[0].type is type_state:
            return typ_void
        return self.graph.type_of(self.operation.results[0])

    @property
    def parent(self) -> BasicBlock:
        return self.graph.block(self.operation.block)

    @property
    def operands(self) -> list[Any]:
        return [
            self.graph.wrap(operand.value)
            for operand in self.operation.operands
            if operand.value.type is not type_state
        ]

    @property
    def uses(self) -> list[Use]:
        if not self.operation.results or self.operation.results[0].type is type_state:
            return []
        return super().uses

    def __getattr__(self, name: str) -> Any:
        if name == "operation":
            raise AttributeError(name)
        if "_pending" in self.__dict__:
            return self._pending[2].get(name, 0 if name == "flags" else ())
        properties = self.operation.properties
        if isinstance(properties, PatternAttributes):
            defaults = {
                "flags": 0,
                "metadata": (),
                "attributes": (),
                "attribute_groups": (),
                "align": None,
                "volatile": False,
                "ordering": None,
            }
            if name in properties.attributes:
                return properties.attributes[name]
            if properties.source is None:
                if name in defaults:
                    return defaults[name]
                raise AttributeError(name)
            properties = properties.source
        if isinstance(properties, GeneratedSource):
            if name == "pred":
                return properties.predicate
            if name in ("flags", "predicate", "operation_bits", "memory_bits"):
                return getattr(properties, name)
            properties = LLVMSource(properties.origin)
        if isinstance(properties, LLVMSource):
            # Never use the old SSA graph as a fallback.
            assert name not in ("operands", "uses", "parent", "arguments")
            return getattr(properties.value, name)
        raise AttributeError(name)

    @property
    def is_terminator(self) -> bool:
        return self.operation.has_trait(TERMINATOR)

    @property
    def name(self) -> str | None:
        if "_pending" in self.__dict__:
            return self._pending[2].get("name")
        properties = self.operation.properties
        if isinstance(properties, PatternAttributes):
            return properties.attributes.get("name")
        if isinstance(properties, LLVMSource):
            return properties.value.name
        return None

    @name.setter
    def name(self, value: str) -> None:
        set_attribute(self, "name", value)

    @property
    def flags(self) -> int:
        return self.__getattr__("flags")

    @flags.setter
    def flags(self, value: int) -> None:
        set_attribute(self, "flags", value)

    def materialize(self, parent: BasicBlock) -> None:
        if "_pending" in self.__dict__:
            typ, operands, attributes = self.__dict__.pop("_pending")
            # Attributes set by a rewrite before insertion belong to the op.
            for name in ("flags", "metadata", "align", "allocated_type"):
                if name in self.__dict__:
                    attributes[name] = self.__dict__.pop(name)
            self.build(parent, typ, operands, **attributes)


class BinOp(Instruction):
    def __init__(
        self, parent: BasicBlock | None, typ: Type, lhs: Value, rhs: Value
    ) -> None:
        self.build(parent, typ, (lhs, rhs))


class CastInst(Instruction):
    OP_value = 0

    def __init__(self, typ: Type, parent: BasicBlock | None, value: Value) -> None:
        self.build(parent, typ, (value,))


class ComparisonOp(Instruction):
    def __init__(
        self, parent: BasicBlock | None, predicate: Predicate, lhs: Value, rhs: Value
    ) -> None:
        self.build(parent, typ_i1, (lhs, rhs), pred=predicate)


class Select(Instruction):
    opcode = ops.I_Select
    OP_cond, OP_true, OP_false = 0, 1, 2

    def __init__(
        self, parent: BasicBlock | None, cond: Value, yes: Value, no: Value
    ) -> None:
        self.build(parent, yes.type, (cond, yes, no))


class CallBase(Instruction):
    OP_target = 0

    def __init__(
        self,
        parent: BasicBlock | None,
        function_type: FunctionType,
        target: Value,
        arguments: Iterable[Value],
        tail: bool,
        argument_attributes: Iterable[tuple[Any, ...]] = (),
    ) -> None:
        arguments = tuple(arguments)
        self.build(
            parent,
            function_type.return_type,
            (target, *arguments),
            function_type=function_type,
            num_arguments=len(arguments),
            tail_kind=TailCallKind.TAIL if tail else TailCallKind.NONE,
            argument_attributes=tuple(argument_attributes),
            return_attributes=(),
            attributes=(),
            attribute_groups=(),
            calling_convention=0,
            bundles=[],
            forwards_variadic_arguments=False,
        )

    @property
    def arguments(self) -> list[Value]:
        return self.operands[1 : 1 + self.num_arguments]

    @property
    def tail(self) -> bool:
        return self.tail_kind is not TailCallKind.NONE


class Call(CallBase):
    opcode = ops.I_Call


class Invoke(CallBase):
    opcode = ops.I_Invoke

    @property
    def normal_destination(self) -> BasicBlock:
        return self.graph.block(self.operation.block.outs[0].dest)

    @property
    def unwind_destination(self) -> BasicBlock:
        return self.graph.block(self.operation.block.outs[1].dest)


class Br(Instruction):
    opcode = ops.I_Br

    @property
    def operands(self) -> list[Any]:
        return [
            *super().operands,
            *(self.graph.block(edge.dest) for edge in self.operation.block.outs),
        ]


class Return(Instruction):
    opcode = ops.I_Return

    @property
    def operands(self) -> list[Any]:
        # ABI materialization may have extended/exported the edge value.
        (edge,) = self.operation.block.outs
        return [self.graph.wrap(operand.value) for operand in edge.operands[1:]]


class Switch(Instruction):
    opcode = ops.I_Switch

    @property
    def operands(self) -> list[Any]:
        values = super().operands
        edges = self.operation.block.outs
        result = [values[0], self.graph.block(edges[0].dest)]
        for value, edge in zip(values[1:], edges[1:], strict=True):
            result.extend((value, self.graph.block(edge.dest)))
        return result


class Load(Instruction):
    opcode = ops.I_Load
    OP_ptr = 0

    def __init__(
        self, parent: BasicBlock | None, typ: Type, ptr: Value, align: int
    ) -> None:
        self.build(parent, typ, (ptr,), align=align, elementwise=False)


class Store(Instruction):
    opcode = ops.I_Store
    OP_value, OP_ptr = 0, 1

    def __init__(
        self, parent: BasicBlock | None, value: Value, ptr: Value, align: int
    ) -> None:
        self.build(parent, typ_void, (value, ptr), align=align)


class Alloca(Instruction):
    opcode = ops.I_Alloca
    OP_num_elements = 0


class ExtractValue(Instruction):
    opcode = ops.I_ExtractValue

    def __init__(
        self,
        typ: Type,
        parent: BasicBlock | None,
        aggregate: Value,
        indices: tuple[int, ...],
    ) -> None:
        self.build(parent, typ, (aggregate,), indices=indices)


class BasicBlock:
    def __init__(self, graph: Graph, block: Block) -> None:
        self.graph, self.block = graph, block

    @property
    def name(self) -> str | None:
        return self.block.name

    @property
    def parent(self) -> Graph:
        return self.graph

    @property
    def arguments(self) -> list[Parameter]:
        return [self.graph.parameter(argument) for argument in self.block.arguments[1:]]

    @property
    def instructions(self) -> list[Instruction]:
        return [
            self.graph.instruction(operation)
            for operation in self.block.operations
            if operation.name in PATTERNS
        ]

    def __iter__(self) -> Iterator[Instruction]:
        return iter(self.instructions)

    def terminator(self) -> Instruction:
        return self.graph.instruction(self.block.terminator())

    def predecessors(self) -> list[BasicBlock]:
        return [self.graph.block(edge.source) for edge in self.block.ins]

    def successors(self) -> list[BasicBlock]:
        return [
            self.graph.block(edge.dest)
            for edge in self.block.outs
            if edge.dest is not self.graph.function.exit()
        ]

    def append(self, instruction: Instruction) -> None:
        instruction.materialize(self)
        assert instruction.operation.block is self.block
        self.block.operations.append(instruction.operation)


class Graph:
    def __init__(self, function: MIFunction, source: Function) -> None:
        self.function, self.source = function, source
        self.blocks: dict[Block, BasicBlock] = {}
        self.instructions: dict[Operation, Instruction] = {}
        self.values: dict[IRValue, Value] = {}

    def block(self, block: Block) -> BasicBlock:
        if block not in self.blocks:
            self.blocks[block] = BasicBlock(self, block)
        return self.blocks[block]

    def instruction(self, operation: Operation) -> Instruction:
        if operation not in self.instructions:
            cls = PATTERNS.get(operation.name, Instruction)
            self.instructions[operation] = cls.wrap(self, operation)
        return self.instructions[operation]

    def parameter(self, value: BlockArgument) -> Parameter:
        result = self.wrap(value)
        assert isinstance(result, Parameter)
        return result

    def wrap(self, value: IRValue) -> Value:
        if value not in self.values:
            if isinstance(value, BlockArgument):
                self.values[value] = Parameter(self, value)
            else:
                assert isinstance(value, OpResult)
                operation = value.owner
                if operation.name in (ops.I_Constant, ops.I_Global):
                    self.values[value] = operation.properties.value
                else:
                    self.values[value] = self.instruction(operation)
        return self.values[value]

    def unwrap(self, value: Value) -> IRValue:
        if isinstance(value, Node):
            return value.value
        assert isinstance(value, (Constant, GlobalValue)), (
            "Generic MIR operands cannot reference LLVM instructions"
        )
        name = ops.I_Global if isinstance(value, GlobalValue) else ops.I_Constant
        operation = Operation(name, self.function.entry(), LLVMSource(value))
        result = operation.add_result(LLVMValueType(value.type))
        self.function.entry().operations.insert(0, operation)
        self.values[result] = value
        return result

    def type_of(self, value: IRValue) -> Type:
        typ = value.type
        if isinstance(typ, LLVMValueType):
            return typ.llvm_type
        if isinstance(typ, LegalizedIntegerType):
            return IntegerType(typ.source_bits)
        if isinstance(value, BlockArgument):
            if value.owner is self.function.entry():
                return self.source.arguments[value.index - 1].type
            assert value.owner is self.function.exit()
            signature = self.source.value_type
            assert isinstance(signature, FunctionType)
            return signature.return_type
        assert isinstance(value, OpResult)
        operation = value.owner
        if operation.name is ops.I_ABIExport:
            return self.type_of(operation.operands[0].value)
        properties = operation.properties
        if isinstance(properties, LLVMSource):
            return properties.value.type
        raise ValueError(f"Missing semantic type for {value!r}")

    @property
    def basic_blocks(self) -> list[BasicBlock]:
        return [self.block(block) for block in self.function.blocks[:-1]]

    @property
    def arguments(self) -> list[Parameter]:
        return self.block(self.function.entry()).arguments

    def __iter__(self) -> Iterator[BasicBlock]:
        return iter(self.basic_blocks)

    def __getattr__(self, name: str) -> Any:
        assert name not in ("basic_blocks", "arguments")
        return getattr(self.source, name)


Value = Node | LLVMValue


class Unreachable(Instruction):
    opcode = ops.I_Unreachable


class AtomicCmpXchg(Instruction):
    opcode = ops.I_AtomicCmpXchg
    OP_ptr = 0
    OP_expected = 1
    OP_new = 2


class AtomicRMW(Instruction):
    opcode = ops.I_AtomicRMW
    OP_ptr = 0
    OP_value = 1


class Fence(Instruction):
    opcode = ops.I_Fence


class DbgRecord(Instruction):
    opcode = ops.I_DbgRecord


class InlineAsm(Instruction):
    opcode = ops.I_InlineAsm


class MetadataAsValue(Instruction):
    opcode = ops.I_MetadataAsValue


class CallBr(CallBase):
    opcode = ops.I_CallBr


class LandingPad(Instruction):
    opcode = ops.I_LandingPad


class Resume(Instruction):
    opcode = ops.I_Resume


class IndirectBr(Instruction):
    opcode = ops.I_IndirectBr
    OP_address = 0


class CatchSwitch(Instruction):
    opcode = ops.I_CatchSwitch
    OP_parent_pad = 0


class CatchPad(Instruction):
    opcode = ops.I_CatchPad


class CleanupPad(Instruction):
    opcode = ops.I_CleanupPad


class CatchRet(Instruction):
    opcode = ops.I_CatchRet


class CleanupRet(Instruction):
    opcode = ops.I_CleanupRet


class GetElementPtr(Instruction):
    opcode = ops.I_GetElementPtr


class PtrAdd(Instruction):
    opcode = ops.I_PtrAdd

    def __init__(self, parent: BasicBlock | None, base: Value, offset: Value) -> None:
        self.build(parent, base.type, (base, offset))

    OP_base = 0
    OP_offset = 1


class ExtractElement(Instruction):
    opcode = ops.I_ExtractElement

    def __init__(self, parent: BasicBlock | None, vector: Value, index: Value) -> None:
        assert isinstance(vector.type, VectorType)
        self.build(parent, vector.type.element_type, (vector, index))

    OP_vector = 0
    OP_index = 1


class InsertElement(Instruction):
    opcode = ops.I_InsertElement

    def __init__(
        self, parent: BasicBlock | None, vector: Value, value: Value, index: Value
    ) -> None:
        self.build(parent, vector.type, (vector, value, index))

    OP_vector = 0
    OP_element = 1
    OP_index = 2


class ShuffleVector(Instruction):
    opcode = ops.I_ShuffleVector

    def __init__(
        self, parent: BasicBlock | None, first: Value, second: Value, mask: Value
    ) -> None:
        assert isinstance(first.type, VectorType) and isinstance(mask.type, VectorType)
        self.build(
            parent,
            VectorType(first.type.element_type, mask.type.num_elements),
            (first, second, mask),
        )

    def mask(self) -> tuple[int | None, ...] | None:
        mask = self.operands[2]
        assert isinstance(mask, Constant)
        return shuffle_mask(mask)

    OP_first = 0
    OP_second = 1
    OP_mask = 2


class ICmp(ComparisonOp):
    opcode = ops.I_ICmp


class FCmp(ComparisonOp):
    opcode = ops.I_FCmp


class FNeg(CastInst):
    opcode = ops.I_FNeg


class Freeze(CastInst):
    opcode = ops.I_Freeze


class VAArg(CastInst):
    opcode = ops.I_VAArg


class InsertValue(Instruction):
    opcode = ops.I_InsertValue
    OP_aggregate = 0
    OP_member = 1


class Trunc(CastInst):
    opcode = ops.I_Trunc


class SExt(CastInst):
    opcode = ops.I_SExt


class ZExt(CastInst):
    opcode = ops.I_ZExt


class FPTrunc(CastInst):
    opcode = ops.I_FPTrunc


class FPExt(CastInst):
    opcode = ops.I_FPExt


class UIToFP(CastInst):
    opcode = ops.I_UIToFP


class SIToFP(CastInst):
    opcode = ops.I_SIToFP


class FPToUI(CastInst):
    opcode = ops.I_FPToUI


class FPToSI(CastInst):
    opcode = ops.I_FPToSI


class IntToPtr(CastInst):
    opcode = ops.I_IntToPtr


class PtrToInt(CastInst):
    opcode = ops.I_PtrToInt


class PtrToAddr(CastInst):
    opcode = ops.I_PtrToAddr


class BitCast(CastInst):
    opcode = ops.I_BitCast


class AddrSpaceCast(CastInst):
    opcode = ops.I_AddrSpaceCast


class Add(BinOp):
    opcode = ops.I_Add


class Sub(BinOp):
    opcode = ops.I_Sub


class FAdd(BinOp):
    opcode = ops.I_FAdd


class FSub(BinOp):
    opcode = ops.I_FSub


class Mul(BinOp):
    opcode = ops.I_Mul


class FMul(BinOp):
    opcode = ops.I_FMul


class UDiv(BinOp):
    opcode = ops.I_UDiv


class SDiv(BinOp):
    opcode = ops.I_SDiv


class FDiv(BinOp):
    opcode = ops.I_FDiv


class URem(BinOp):
    opcode = ops.I_URem


class SRem(BinOp):
    opcode = ops.I_SRem


class FRem(BinOp):
    opcode = ops.I_FRem


class Shl(BinOp):
    opcode = ops.I_Shl


class LShr(BinOp):
    opcode = ops.I_LShr


class AShr(BinOp):
    opcode = ops.I_AShr


class And(BinOp):
    opcode = ops.I_And


class Or(BinOp):
    opcode = ops.I_Or


class Xor(BinOp):
    opcode = ops.I_Xor


PATTERNS: dict[OperationName, type[Instruction]] = {
    ops.I_AShr: AShr,
    ops.I_Add: Add,
    ops.I_AddrSpaceCast: AddrSpaceCast,
    ops.I_Alloca: Alloca,
    ops.I_And: And,
    ops.I_AtomicCmpXchg: AtomicCmpXchg,
    ops.I_AtomicRMW: AtomicRMW,
    ops.I_BitCast: BitCast,
    ops.I_Br: Br,
    ops.I_Call: Call,
    ops.I_CallBr: CallBr,
    ops.I_CatchPad: CatchPad,
    ops.I_CatchRet: CatchRet,
    ops.I_CatchSwitch: CatchSwitch,
    ops.I_CleanupPad: CleanupPad,
    ops.I_CleanupRet: CleanupRet,
    ops.I_DbgRecord: DbgRecord,
    ops.I_ExtractElement: ExtractElement,
    ops.I_ExtractValue: ExtractValue,
    ops.I_FAdd: FAdd,
    ops.I_FCmp: FCmp,
    ops.I_FDiv: FDiv,
    ops.I_FMul: FMul,
    ops.I_FNeg: FNeg,
    ops.I_FPExt: FPExt,
    ops.I_FPToSI: FPToSI,
    ops.I_FPToUI: FPToUI,
    ops.I_FPTrunc: FPTrunc,
    ops.I_FRem: FRem,
    ops.I_FSub: FSub,
    ops.I_Fence: Fence,
    ops.I_Freeze: Freeze,
    ops.I_GetElementPtr: GetElementPtr,
    ops.I_ICmp: ICmp,
    ops.I_IndirectBr: IndirectBr,
    ops.I_InlineAsm: InlineAsm,
    ops.I_InsertElement: InsertElement,
    ops.I_InsertValue: InsertValue,
    ops.I_IntToPtr: IntToPtr,
    ops.I_Invoke: Invoke,
    ops.I_LShr: LShr,
    ops.I_LandingPad: LandingPad,
    ops.I_Load: Load,
    ops.I_MetadataAsValue: MetadataAsValue,
    ops.I_Mul: Mul,
    ops.I_Or: Or,
    ops.I_PtrAdd: PtrAdd,
    ops.I_PtrToAddr: PtrToAddr,
    ops.I_PtrToInt: PtrToInt,
    ops.I_Resume: Resume,
    ops.I_Return: Return,
    ops.I_SDiv: SDiv,
    ops.I_SExt: SExt,
    ops.I_SIToFP: SIToFP,
    ops.I_SRem: SRem,
    ops.I_Select: Select,
    ops.I_Shl: Shl,
    ops.I_ShuffleVector: ShuffleVector,
    ops.I_Store: Store,
    ops.I_Sub: Sub,
    ops.I_Switch: Switch,
    ops.I_Trunc: Trunc,
    ops.I_UDiv: UDiv,
    ops.I_UIToFP: UIToFP,
    ops.I_URem: URem,
    ops.I_Unreachable: Unreachable,
    ops.I_VAArg: VAArg,
    ops.I_Xor: Xor,
    ops.I_ZExt: ZExt,
}


def set_attribute(instruction: Instruction, name: str, value: Any) -> None:
    if "_pending" in instruction.__dict__:
        instruction._pending[2][name] = value
        return
    properties = instruction.operation.properties
    if not isinstance(properties, PatternAttributes):
        properties = PatternAttributes(source=properties)
        instruction.operation.properties = properties
    properties.attributes[name] = value


def erase_instruction(instruction: Instruction) -> None:
    operation = instruction.operation
    assert not any(result.uses for result in operation.results)
    for operand in operation.operands:
        operand.clear()
    operation.block.operations.remove(operation)


def insert_before(anchor: Instruction, instruction: Instruction) -> None:
    instruction.materialize(anchor.parent)
    block = anchor.operation.block
    instruction.operation.block = block
    block.operations.insert(
        block.operations.index(anchor.operation), instruction.operation
    )


def set_operand(instruction: Instruction, index: int, value: Value) -> None:
    instruction.operation.operands[index].set(instruction.graph.unwrap(value))


class ABIImport(Instruction):
    opcode = ops.I_ABIImport


class ABIExport(Instruction):
    opcode = ops.I_ABIExport


PATTERNS.update({ops.I_ABIImport: ABIImport, ops.I_ABIExport: ABIExport})
