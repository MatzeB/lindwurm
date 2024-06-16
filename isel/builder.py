from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import Any

from ir.basic_block import BasicBlock
from ir.instruction import Return
from ir.values import Value
from target.instructions import InstructionKind

from .cconv import CallingConvention
from .graph import (
    ISelBlock,
    ISelBlockIn,
    ISelBlockOut,
    ISelGraph,
    ISelInstruction,
    ISelUse,
    ISelValue,
)


def block_add_out(block: ISelBlock, block_in: ISelBlockIn) -> ISelBlockOut:
    block_out = ISelBlockOut(parent=block, block_in=block_in)
    block_out.in_constraints = block_in.out_constraints
    block_out.ins = (ISelUse(value=None, user=block_out, index=0),)
    assert len(block_out.ins) == len(block_out.in_constraints)

    block.outs.append(block_out)

    block_in.block_outs.append(block_out)
    return block_out


def block_add_in(block: ISelBlock, block_in: ISelBlockIn) -> None:
    block_in.parent = block
    block.ins.append(block_in)


@dataclass(slots=True, frozen=True)
class WorklistItem:
    use: ISelUse
    value: Value


class ISelBuilder:
    graph: ISelGraph
    ir_block_map: dict[BasicBlock, ISelBlock]
    calling_convention: CallingConvention
    worklist: deque[WorklistItem]
    value_map: dict[int, ISelValue]
    names: set[str]

    def __init__(
        self, calling_convention: CallingConvention, entry_block: BasicBlock
    ) -> None:
        graph = ISelGraph()
        self.graph = graph
        self.ir_block_map = {}
        self.calling_convention = calling_convention
        self.worklist = deque()
        self.value_map = {}
        self.names = set()

        exit = ISelBlock(graph=graph)
        exit.name = self.unique_name("exit")
        graph.exit = exit
        entry = ISelBlock(graph=graph)
        graph.entry = entry
        entry.name = self.unique_name("entry")

        for arg in calling_convention.arguments:
            block_add_in(entry, arg)
            arg.outs = (ISelValue(node=arg, index=0),)
        for arg in calling_convention.return_values:
            block_add_in(exit, arg)
            arg.outs = (ISelValue(node=arg, index=0),)
        for callee_saved in calling_convention.callee_saves:
            entry_arg = callee_saved.entry_arg
            block_add_in(entry, entry_arg)
            entry_arg.outs = (ISelValue(node=entry_arg, index=0),)
            exit_arg = callee_saved.exit_arg
            block_add_in(exit, exit_arg)
            exit_arg.outs = (ISelValue(node=exit_arg, index=0),)

        self.ir_block_map[entry_block] = entry

    def unique_name(self, prefix: str) -> str:
        name = prefix
        idx = 0
        while name in self.names:
            name = f"{name}.{idx}"
            idx += 1
        self.names.add(name)
        return name

    def block(self, bb: BasicBlock, name_prefix: str) -> ISelBlock:
        ir_block_map = self.ir_block_map
        ibb = ir_block_map.get(bb)
        if ibb is None:
            ibb = ISelBlock(graph=self.graph)
            ibb.name = self.unique_name(name_prefix)
            ir_block_map[bb] = ibb
        return ibb

    def set_or_enque(self, use: ISelUse, value: Value) -> None:
        assert use.value is None
        value_map = self.value_map
        ivalue = value_map.get(id(value))
        if ivalue is not None:
            use.value = ivalue
            ivalue.users.append(use)
        else:
            worklist = self.worklist
            worklist.append(WorklistItem(use, value))

    def set(self, use: ISelUse, value: Value, ivalue: ISelValue) -> None:
        assert use.value is None
        value_map = self.value_map
        value_id = id(value)
        assert value_id not in value_map or value_map[value_id] is ivalue
        value_map[value_id] = ivalue
        use.value = ivalue
        ivalue.users.append(use)

    def new_instruction(
        self, kind: InstructionKind, parent: ISelBlock, data: Any | None = None
    ) -> ISelInstruction:
        node = ISelInstruction(kind=kind, parent=parent, data=data)
        outs = []
        for index in range(len(kind.out_constraints)):
            outs.append(ISelValue(node=node, index=index))
        node.outs = tuple(outs)
        ins = []
        for index in range(len(kind.in_constraints)):
            ins.append(ISelUse(value=None, user=node, index=index))
        node.ins = tuple(ins)
        return node

    def build_return_block(self, bb: BasicBlock) -> ISelBlock:
        ibb = self.block(bb, "return")
        terminator = bb.terminator()

        graph = self.graph
        exit = graph.exit
        assert exit is not None
        calling_convention = self.calling_convention

        if isinstance(terminator, Return):
            assert len(terminator.operands) == len(exit.ins)
            for arg, value in zip(
                calling_convention.return_values, terminator.operands
            ):
                out_argument = block_add_out(ibb, arg)
                self.set_or_enque(out_argument.ins[0], value)
        else:
            raise Exception("TODO: non-return return-block terminator")

        for callee_saved in calling_convention.callee_saves:
            entry_arg = callee_saved.entry_arg
            exit_arg = callee_saved.exit_arg
            out_argument = block_add_out(ibb, exit_arg)
            ivalue = entry_arg.outs[0]
            use = out_argument.ins[0]
            use.value = ivalue
            ivalue.users.append(use)

        return ibb
