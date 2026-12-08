"""The abnormal edges of a function with returns-twice calls, in its first
MIR (doc/returns_twice.md).

`prepare_returns_twice()` of llvm_transform/returns_twice.py has given each
call with an abnormal edge a block that it ends, followed by a branch, and
`llvm2mir()` has transferred that shape. `add_abnormal_edges()` turns the
call and the branch into an invoke, the branch's edge its first, and adds
its second into the dispatch block, which leads to each arrival; an
`invoke` takes the abnormal edge as its third, behind its landing pad. An
arrival takes its call's result as a block argument, which the dispatch
block feeds an ARBITRARY value: the jump sets the result register.
"""

from __future__ import annotations

from ir.ir import Block, Operation
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel.generic_build import build, build_values
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.function import Function
from llvm_ir.transform import block_labels
from llvm_transform.returns_twice import ReturnsTwicePlan
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import (
    MIFunction,
    set_abnormal_entry,
    set_block_address,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import type_state
from mir.returns_twice import ABNORMAL_DISPATCH

# An abnormal edge is taken at most once per setjmp, a call returns as a
# rule: the normal edge's numerator over 2^31 and the abnormal one's.
_NORMAL = (1 << 31) - 1
_ABNORMAL = 1


def add_abnormal_edges(
    llvm_function: Function,
    function: MIFunction,
    plan: ReturnsTwicePlan,
    blocks: dict[BasicBlock, Block],
    operations: dict[Instruction, Operation],
) -> None:
    """Make each call of `plan.jumping` an invoke into the dispatch block,
    and the dispatch block lead to each of `plan.receivers`."""
    dispatch = Block(parent=function)
    set_value_name(dispatch, "dispatch")
    set_abnormal_entry(dispatch)
    # Behind every block but the exit, which stays last.
    function.blocks.insert(len(function.blocks) - 1, dispatch)
    state = dispatch.add_argument(type_state)
    for call in plan.jumping:
        operation = operations[call]
        block = operation.block
        if operation.name is ops.I_Invoke:
            # Its landing pad stays its second edge; the abnormal one takes
            # its share from the likelier of the two.
            assert len(block.outs) == 2
            normal, unwind = successor_probabilities(block) or (_NORMAL, _ABNORMAL)
            if normal >= unwind:
                normal -= _ABNORMAL
            else:
                unwind -= _ABNORMAL
            weights: tuple[int, ...] = (normal, unwind, _ABNORMAL)
        else:
            branch = block.terminator()
            assert branch.name is ops.I_Br and len(block.outs) == 1, branch.name
            invalidate_operation(branch)
            operation.name = ops.I_Invoke
            block.operations.remove(operation)
            block.operations.append(operation)
            weights = (_NORMAL, _ABNORMAL)
        (state_out,) = (r for r in operation.results if r.type is type_state)
        block.add_successor(dispatch, [state_out])
        set_successor_probabilities(block, weights)
    arrivals = {arrival: call for call, arrival in plan.arrivals.items()}
    labels = None
    for receiver in plan.receivers:
        block = blocks[receiver]
        set_abnormal_entry(block)
        values = [state]
        call = arrivals.get(receiver)
        if call is None:
            # A `__builtin_longjmp` jumps to its address.
            if labels is None:
                labels = block_labels(llvm_function)
            set_block_address(block, labels[receiver])
            dispatch.add_successor(block, values)
            continue
        operation = operations[call]
        results = [r for r in operation.results if r.type is not type_state]
        if results:
            (result,) = results
            argument = block.add_argument(result.type)
            replace_uses_with(result, argument)
            operation.block.outs[0].add_operand(result)
            (arbitrary,) = build_values(
                dispatch, ARBITRARY, (result.type,), (), ArbitraryProperties()
            )
            values.append(arbitrary)
        dispatch.add_successor(block, values)
    build(dispatch, ABNORMAL_DISPATCH, (), MIOperationProperties())
