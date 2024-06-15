from __future__ import annotations

from ir.basic_block import BasicBlock
from ir.instruction import Return
from ir.values import Value

from .cconv import CallingConvention
from .graph import ISelBlock, ISelBlockIn, ISelBlockOut, ISelGraph, ISelUse


def block_add_out(block: ISelBlock, block_in: ISelBlockIn) -> ISelBlockOut:
    outarg = ISelBlockOut(parent=block)
    outarg.partners.append(block_in)
    constraints = block_in.out_constraints
    assert len(constraints) == 1
    outarg.out_constraints = constraints
    outarg.ins = (ISelUse(None, -1),)

    block.outs.append(outarg)
    return outarg


def block_add_in(block: ISelBlock, block_in: ISelBlockIn) -> None:
    block_in.parent = block
    block.ins.append(block_in)


class ISelBuilder:
    graph: ISelGraph
    ir_block_map: dict[BasicBlock, ISelBlock]
    calling_convention: CallingConvention
    queue: list[tuple[ISelUse, Value]]
    names: set[str]

    def __init__(self, calling_convention: CallingConvention) -> None:
        graph = ISelGraph()
        self.graph = graph
        self.ir_block_map = {}
        self.calling_convention = calling_convention
        self.queue = []
        self.names = set()

        exit = ISelBlock(graph=graph)
        exit.name = self.unique_name("exit")
        graph.exit = exit
        entry = ISelBlock(graph=graph)
        graph.entry = entry
        entry.name = self.unique_name("entry")

        for arg in calling_convention.arguments:
            block_add_in(entry, arg)
        for arg in calling_convention.return_values:
            block_add_in(exit, arg)
        for callee_saved in calling_convention.callee_saves:
            block_add_in(entry, callee_saved.entry_arg)
            block_add_in(exit, callee_saved.exit_arg)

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
        isel_block = ir_block_map.get(bb)
        if isel_block is None:
            isel_block = ISelBlock(graph=self.graph)
            isel_block.name = self.unique_name(name_prefix)
            ir_block_map[bb] = isel_block
        return isel_block

    def build_return_block(self, bb: BasicBlock) -> ISelBlock:
        ibb = self.block(bb, "return")
        terminator = bb.terminator()

        queue = self.queue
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
                queue.append((out_argument.ins[0], value))
        else:
            raise Exception("TODO: non-return return-block terminator")

        for callee_saved in calling_convention.callee_saves:
            entry_arg = callee_saved.entry_arg
            exit_arg = callee_saved.exit_arg
            out_argument = block_add_out(ibb, exit_arg)
            out_argument.ins[0].set(entry_arg, 0)

        return ibb
