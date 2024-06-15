from __future__ import annotations

from typing import cast

from ir.function import Function
from ir.types import FunctionType
from isel.builder import ISelBuilder
from isel.graph import ISelGraph, ISelInstruction

from .cconv import decide_calling_conv
from .instructions import I_RET64


def build_x86_graph(function: Function) -> ISelGraph:
    function_type = cast(FunctionType, function.type)
    calling_convention = decide_calling_conv(function_type)
    builder = ISelBuilder(calling_convention)

    for bb in function:
        if len(bb.successors) == 0:
            ibb = builder.build_return_block(bb)
            terminator = ISelInstruction(I_RET64, ibb)
            ibb.terminators = (terminator,)

    return builder.graph
