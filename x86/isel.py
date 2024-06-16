from __future__ import annotations

from typing import cast

from ir.function import Function
from ir.types import FunctionType
from ir.values import IntegerConstant
from isel.builder import ISelBuilder
from isel.graph import ISelGraph

from .cconv import decide_calling_conv
from .encoding import I32IMM
from .instructions import I_RET64, D_MOV32ri, I_MOV32ri


def build_x86_graph(function: Function) -> ISelGraph:
    function_type = cast(FunctionType, function.type)
    calling_convention = decide_calling_conv(function_type)
    builder = ISelBuilder(
        calling_convention, entry_block=function.basic_blocks[0]
    )
    graph = builder.graph
    entry = graph.entry
    assert entry is not None

    for bb in function:
        if len(bb.successors) == 0:
            ibb = builder.build_return_block(bb)
            terminator = builder.new_instruction(kind=I_RET64, parent=ibb)
            ibb.terminators = (terminator,)

    worklist = builder.worklist
    while worklist:
        item = worklist.popleft()
        use = item.use
        value = item.value

        if isinstance(value, IntegerConstant):
            data = D_MOV32ri(I32IMM(value.value))
            node = builder.new_instruction(
                kind=I_MOV32ri, parent=entry, data=data
            )
            builder.set(use, value, node.outs[0])

    return builder.graph
