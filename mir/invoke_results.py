"""Where the results of an invoke exist.

An invoke defines its results only when the call returns: they exist on its
normal edge, `outs[0]`, and not on the unwind edge. `invoke_result_reaches()`
says whether such a result is available in a block, as LLVM's dominance of
an invoke does: the normal edge must dominate the block, which needs every
other way into the normal destination to be a back edge. That the invoke's
block dominates is not enough: a normal destination that a path from the
landing pad joins too has no result on that path. A pass that stands one
value in for another where the other is undefined, as the PHI rules of
generic simplification do, must ask this rather than the block dominance
of the definition.
"""

from __future__ import annotations

from graph.dominance import DominatorTree
from ir.ir import Block, Value
from isel.generic_ops import I_Invoke

from .mioperation import ControlFlowShape, MIOperationName
from .mistate import StateType


def is_invoke_result(value: object) -> bool:
    """A data result of an invoke, generic or selected: only the normal
    edge has it."""
    if not isinstance(value, Value) or isinstance(value.type, StateType):
        return False
    name = value.owner.name
    return name is I_Invoke or (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INVOKE
    )


def invoke_result_reaches(
    tree: DominatorTree[Block], invoke: Block, block: Block
) -> bool:
    """Whether the results of the invoke that ends `invoke` exist in
    `block`: the normal destination dominates `block`, and every other
    edge into it comes from a block it dominates (a back edge), so the
    normal edge is the only way in from outside. Both blocks are
    reachable."""
    normal_edge = invoke.outs[0]
    normal = normal_edge.dest
    if normal is invoke or not tree.dominates(normal, block):
        return False
    return all(
        edge is normal_edge
        or not tree.is_reachable(edge.source)
        or tree.dominates(normal, edge.source)
        for edge in normal.ins
    )
