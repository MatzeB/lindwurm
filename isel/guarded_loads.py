"""Sink ordinary reads below rejecting guards before instruction selection.

sink_guarded_loads() moves a load into a conditional branch's unique-entry
successor when that successor dominates every data use. Only fixed
addresses are eligible, a global's or a static stack object's plus a constant
offset: sinking a dynamic address can extend its live inputs and add spills
or copies despite removing reads. The destination cannot
be entered more often than the source, including when it precedes a nested
loop. This never hoists a read onto a path that did not execute it.

The shared load_unchanged_at() query proves its bytes survive the source's
remaining effects. At the destination, ordinary reads stay parallel while the
new read precedes every subsequent ordered effect and outgoing state edge.
The input is unscheduled generic MIR with block-local memory state passed on
CFG edges, as produced by LLVM-to-MIR. See doc/placement.md.
"""

from __future__ import annotations

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    load_unchanged_at,
    memory_address,
)
from isel.rewrite_utils import move_operation
from isel.unread_loads import unordered_load
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mistate import (
    STATE_JOIN,
    StateType,
    input_state,
    join_states,
    state_operand,
    state_result,
)


def _frontier(
    block: Block, work: int
) -> tuple[Value, list[OpOperand | BlockEdgeOperand]] | None:
    """First ordered effects and edges reached through parallel reads/joins.

    This follows explicit dependencies, not operation-list order: a block can
    have several independent state paths. Budget exhaustion refuses the move.
    """
    entries = [a for a in block.arguments if isinstance(a.type, StateType)]
    if len(entries) != 1:
        return None
    (entry,) = entries
    local_work = work
    for operation in block.operations:
        local_work -= 1
        if local_work < 0:
            return None
        for operand in operation.operands:
            value = operand.value
            if isinstance(value.type, StateType) and (
                is_arbitrary(value) or value_block(value) is not block
            ):
                # Independent state roots and predecessor references can be
                # valid SSA but bypass this block's entry frontier.
                return None
    pending = [entry]
    seen = {entry}
    result: list[OpOperand | BlockEdgeOperand] = []
    while pending:
        for use in pending.pop().uses:
            work -= 1
            if work < 0:
                return None
            if isinstance(use, BlockEdgeOperand):
                if use.owner.source is not block:
                    return None
                result.append(use)
                continue
            assert isinstance(use, OpOperand)
            owner = use.owner
            if owner.block is not block:
                return None
            if owner.name is STATE_JOIN or unordered_load(owner):
                after = state_result(owner)
                if after not in seen:
                    seen.add(after)
                    pending.append(after)
            else:
                result.append(use)
    return entry, result


def _all_uses_below(
    load_uses: list[Operand],
    target: Block,
    tree: DominatorTree[Block],
) -> bool:
    for use in load_uses:
        assert isinstance(use, (OpOperand, BlockEdgeOperand))
        # Phi inputs are consumed on their incoming edge, not at the join.
        block = (
            use.owner.source if isinstance(use, BlockEdgeOperand) else use.owner.block
        )
        if not tree.is_reachable(block) or not tree.dominates(target, block):
            return False
    return True


def _fixed(base: Value, function: MIFunction) -> bool:
    """A global, or a static stack object: an alloca of a constant count in
    the entry block, which selection addresses from the frame."""
    owner = base.owner
    if owner.name is ops.I_Global:
        return True
    return (
        owner.name is ops.I_Alloca
        and isinstance(owner, Operation)
        and owner.block is function.blocks[0]
        and g.int_constant(g.data_inputs(owner)[0]) is not None
    )


def sink_guarded_loads(function: MIFunction, policy: DisambiguationPolicy) -> bool:
    """Sink reads needed only below a guard; return whether any moved."""
    tree = compute_dominator_tree(
        function.blocks[0], predecessor_blocks, successor_blocks
    )
    changed = False
    for source in tree.preorder:
        if not source.operations or source.operations[-1].name is not ops.I_Br:
            continue
        if len(source.outs) != 2:
            continue
        for load in list(source.operations):
            if not unordered_load(load) or is_arbitrary(input_state(load)):
                continue
            address = memory_address(
                g.data_inputs(load)[0], function.data_layout, policy
            )
            # A fixed symbol or stack object plus an offset can be formed at
            # the new read without carrying address inputs through the
            # guard. Dynamic bases and indices need a separate
            # pressure/profitability decision.
            if address is None or address.terms or not _fixed(address.base, function):
                continue
            uses = load.results[0].uses
            if not uses:
                continue
            for edge in source.outs:
                target = edge.dest
                if (
                    len(target.ins) != 1
                    or tree.dominates(target, source)
                    or not _all_uses_below(uses, target, tree)
                ):
                    continue
                destination = _frontier(target, policy.move_work)
                if destination is None:
                    continue
                entry, frontier = destination
                incoming = edge.operands[entry.number].value
                if not load_unchanged_at(load, incoming, function.data_layout, policy):
                    continue
                after = state_result(load)
                replace_uses_with(after, input_state(load))
                move_operation(load, target)
                state_operand(load).set(entry)
                joined: dict[Value, Value] = {}
                for use in frontier:
                    previous = use.value
                    if previous not in joined:
                        joined[previous] = join_states(target, (previous, after))
                    use.set(joined[previous])
                changed = True
                break
    return changed
