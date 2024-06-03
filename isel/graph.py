from __future__ import annotations

from dataclasses import dataclass, field
from typing import cast

from ir.basic_block import BasicBlock
from ir.function import Function
from ir.instruction import Return
from ir.types import FunctionType, IntegerType, PointerType, Type
from ir.values import Value

from .target import (  # noqa: F401
    REG_R8,
    REG_R9,
    REG_R12,
    REG_R13,
    REG_R14,
    REG_R15,
    REG_RAX,
    REG_RBP,
    REG_RBX,
    REG_RCX,
    REG_RDI,
    REG_RDX,
    REG_RSI,
    REG_RSP,
    REGCLS_GR64,
    Register,
    RegisterClass,
)


@dataclass(slots=True)
class ISelType:
    pass


@dataclass(slots=True)
class ISelTypeWrapper:
    ir_type: Type


@dataclass(slots=True)
class ISelGraph:
    ir_function: Function | None
    entry_block: ISelBlock | None = None
    exit_block: ISelBlock | None = None


@dataclass(slots=True)
class ISelUse:
    value: ISelNode
    out_index: int


@dataclass(slots=True)
class ISelNode:
    ins: list[Operand] = field(kw_only=True, default_factory=list)
    outs: list[Operand] = field(kw_only=True, default_factory=list)
    users: list[ISelUse] = field(init=False, default_factory=list)
    graph: ISelGraph | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelArgument(ISelNode):
    parent: ISelBlock | None = field(init=False, default=None)


@dataclass(slots=True)
class ISelBlock(ISelNode):
    arguments: list[ISelArgument]
    predecessors: list[ISelBlock] = field(init=False, default_factory=list)
    successors: list[ISelBlock] = field(init=False, default_factory=list)


@dataclass(slots=True)
class ISelValueWrapper:
    ir_value: Value


@dataclass(slots=True)
class Operand:
    pass


@dataclass(slots=True)
class RegisterOperand(Operand):
    value: ISelUse | None
    register_class: RegisterClass


@dataclass(slots=True)
class FixedRegisterOperand(RegisterOperand):
    register: Register


@dataclass(slots=True)
class BlockRefOperand(Operand):
    block: ISelBlock


def make_func_inout_arg(
    register_class: RegisterClass, register: Register
) -> ISelArgument:
    operand = FixedRegisterOperand(
        value=None, register_class=register_class, register=register
    )
    return ISelArgument(outs=[operand])


@dataclass(slots=True)
class CallingConvention:
    arguments: list[ISelArgument] = field(default_factory=list)
    return_values: list[ISelArgument] = field(default_factory=list)
    callee_saved_in: list[ISelArgument] = field(default_factory=list)
    callee_saved_out: list[ISelArgument] = field(default_factory=list)


def decide_calling_conv(ir_function_type: FunctionType) -> CallingConvention:
    callee_saved_registers: tuple[Register, ...] = ()
    # callee_saved_registers = (
    #    REG_RBX,
    #    REG_RBP,
    #    REG_RSP,
    #    REG_R12,
    #    REG_R13,
    #    REG_R14,
    #    REG_R15,
    # )
    callee_saved_in: list[ISelArgument] = []
    callee_saved_out: list[ISelArgument] = []
    for register in callee_saved_registers:
        callee_saved_in.append(make_func_inout_arg(REGCLS_GR64, register))
        callee_saved_out.append(make_func_inout_arg(REGCLS_GR64, register))

    unused_int_arg_regs = [REG_R9, REG_R8, REG_RCX, REG_RDX, REG_RSI, REG_RDI]

    ir_parameter_types = ir_function_type.parameter_types
    arguments: list[ISelArgument] = []
    for ir_parameter_type in ir_parameter_types:
        if isinstance(ir_parameter_type, IntegerType):
            if ir_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
            arguments.append(make_func_inout_arg(REGCLS_GR64, register))
        elif isinstance(ir_parameter_type, PointerType):
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
            arguments.append(make_func_inout_arg(REGCLS_GR64, register))

    ir_return_type = ir_function_type.return_type
    return_values: list[ISelArgument] = []
    if isinstance(ir_return_type, IntegerType):
        if ir_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        return_values.append(make_func_inout_arg(REGCLS_GR64, REG_RAX))
    elif isinstance(ir_return_type, PointerType):
        return_values.append(make_func_inout_arg(REGCLS_GR64, REG_RAX))
    else:
        raise Exception("TODO: unhandle return type")

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saved_in=callee_saved_in,
        callee_saved_out=callee_saved_out,
    )


class Builder:
    graph: ISelGraph
    ir_function: Function
    ir_block_map: dict[BasicBlock, ISelBlock]
    calling_convention: CallingConvention

    def __init__(self, function: Function) -> None:
        graph = ISelGraph(ir_function=function)
        self.graph = graph
        self.ir_function = function
        self.ir_block_map = {}
        ir_function_type = cast(FunctionType, function.type)
        calling_convention = decide_calling_conv(ir_function_type)
        self.calling_convention = calling_convention

        exit_block = ISelBlock(arguments=[])
        graph.exit_block = exit_block
        entry_block = ISelBlock(arguments=[])
        graph.entry_block = entry_block

        for arg in calling_convention.arguments:
            arg.parent = entry_block
        for arg in calling_convention.callee_saved_in:
            arg.parent = entry_block
        for arg in calling_convention.return_values:
            arg.parent = exit_block
        for arg in calling_convention.callee_saved_out:
            arg.parent = exit_block

    def block(self, bb: BasicBlock) -> ISelBlock:
        ir_block_map = self.ir_block_map
        isel_block = ir_block_map.get(bb)
        if isel_block is None:
            isel_block = ISelBlock(arguments=[])
            ir_block_map[bb] = isel_block
        return isel_block

    def build_return_block(self, bb: BasicBlock) -> None:
        # isel_block = self.block(bb)
        terminator = bb.terminator()

        if isinstance(terminator, Return):
            pass

    def build(self) -> None:
        for bb in self.ir_function:
            if len(bb.successors) == 0:
                self.build_return_block(bb)
