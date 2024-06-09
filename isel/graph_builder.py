from __future__ import annotations

from ir.basic_block import BasicBlock
from ir.function import Function
from ir.instruction import Return

from .cconv import CallingConvention
from .graph import ISelBlock, ISelGraph


class Builder:
    graph: ISelGraph
    ir_function: Function
    ir_block_map: dict[BasicBlock, ISelBlock]
    calling_convention: CallingConvention

    def __init__(
        self, function: Function, calling_convention: CallingConvention
    ) -> None:
        graph = ISelGraph(ir_function=function)
        self.graph = graph
        self.ir_function = function
        self.ir_block_map = {}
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
            print("Found return")

    def build(self) -> ISelGraph:
        for bb in self.ir_function:
            if len(bb.successors) == 0:
                self.build_return_block(bb)
        return self.graph
