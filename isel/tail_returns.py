"""Duplicate returns into the blocks whose tail call they return, as LLVM's
CodeGenPrepare does (`dupRetToEnableTailCallOpts`).

`duplicate_returns_for_tail_calls()` runs on generic MIR before selection.
Instruction selection makes a tail jump only of a call in the returning
block itself (`_match_tail_call()` in x86/isel). A block that does nothing
but return its arguments, reached from blocks that end in a `tail` or
`musttail` call and jump to it with the call's state and result, returns
from those blocks directly instead: the jump becomes a copy of the return,
its edge one to the exit with the call's values. Without predecessors left,
the return block goes; with one, it returns that edge's values directly, so
that their computation can sink into it. Whether a call then becomes a
tail jump is still for selection to decide; if it does not, the copy costs
only a return.

The pattern comes from `return c ? f(x) : g(x)` and from the library call
that `rewrite_calls()` keeps on its cold path.

In a function with `"disable-tail-calls"="true"` only `musttail` calls
count: the others stay calls, and copying the return for them would only
duplicate it.
"""

from __future__ import annotations

from collections.abc import Iterable
from copy import copy

from ir.ir import Block, BlockEdge, Operation, Value
from ir.mutate import (
    invalidate_operation,
    remove_block_argument,
    remove_edge,
    replace_uses_with,
    set_edge_destination,
)
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from llvm_ir.attributes import Attribute
from llvm_ir.instructions import TailCallKind
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType
from mir.pseudo_probe import append_block_probes

_TAIL_KINDS = (TailCallKind.TAIL, TailCallKind.MUSTTAIL)


def tail_calls_disabled(attributes: Iterable[Attribute]) -> bool:
    """Whether function attributes say `"disable-tail-calls"="true"`, which
    leaves only `musttail` calls tail calls (LLVM's X86 LowerCall)."""
    return any(
        attribute.name == "disable-tail-calls" and attribute.argument == "true"
        for attribute in attributes
    )


def _returns_arguments(block: Block) -> bool:
    """Whether `block` holds just a return of its own arguments."""
    if len(block.operations) != 1 or len(block.outs) != 1:
        return False
    if block.operations[0].name is not ops.I_Return:
        return False
    return all(
        isinstance(operand.value.owner, Block) and operand.value.owner is block
        for operand in block.outs[0].operands
    )


def _tail_call(edge: BlockEdge, kinds: tuple[TailCallKind, ...]) -> Operation | None:
    """The call of one of `kinds` whose state and result `edge` passes on,
    as the last effect of its source, which ends in an unconditional jump."""
    source = edge.source
    if len(source.outs) != 1 or source.terminator().name is not ops.I_Br:
        return None
    exit_edge = edge.dest.outs[0]
    state = edge.operands[exit_edge.operands[0].value.number].value
    call = state.owner
    if (
        not isinstance(state.type, StateType)
        or not isinstance(call, Operation)
        or call.name not in ops.NONTERMINATING_CALLS
        or call.block is not source
        or g.call_properties(call).tail_kind not in kinds
    ):
        return None
    results = [r for r in call.results if not isinstance(r.type, StateType)]
    returned = exit_edge.operands[1:]
    for operand in returned:
        incoming = edge.operands[operand.value.number].value
        if incoming not in results:
            return None
    if len(returned) != len(results):
        return None
    return call


def _duplicate(edge: BlockEdge, exit_block: Block) -> None:
    source = edge.source
    block = edge.dest
    ret = block.operations[0]
    values: list[Value] = [
        edge.operands[operand.value.number].value for operand in block.outs[0].operands
    ]
    append_block_probes(source, block)
    invalidate_operation(source.terminator())
    build(source, ops.I_Return, (), copy(ret.props(MIOperationProperties)))
    set_edge_destination(edge, exit_block, values)


def duplicate_returns_for_tail_calls(function: MIFunction) -> bool:
    """Return from the blocks that end in a `tail` call directly where they
    jump to a block that only returns the call's values."""
    changed = False
    kinds = (
        (TailCallKind.MUSTTAIL,)
        if tail_calls_disabled(function.attributes)
        else _TAIL_KINDS
    )
    for block in tuple(function.blocks):
        if block is function.entry() or not _returns_arguments(block):
            continue
        exit_block = block.outs[0].dest
        duplicated = False
        for edge in tuple(block.ins):
            if _tail_call(edge, kinds) is not None:
                _duplicate(edge, exit_block)
                duplicated = True
        changed |= duplicated
        if duplicated and not block.ins:
            remove_edge(block.outs[0])
            invalidate_operation(block.operations[0])
            function.blocks.remove(block)
        elif duplicated and len(block.ins) == 1:
            _forward_arguments(block)
    return changed


def _forward_arguments(block: Block) -> None:
    """Return the values of `block`'s only in-edge directly, so that what
    computes them can sink into it rather than staying in front of the
    branch that leads there."""
    (edge,) = block.ins
    for argument in tuple(reversed(block.arguments)):
        if isinstance(argument.type, StateType):
            continue
        incoming = edge.operands[argument.number].value
        replace_uses_with(argument, incoming)
        remove_block_argument(argument)
