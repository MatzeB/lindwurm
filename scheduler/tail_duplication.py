"""
Tail duplication: a copy of a small block that leaves the function, or after
layout one that jumps on or ends in a conditional branch, in place of each
jump to it.

## Interface

`duplicate_return_blocks(function, clone_properties, limit, ...)` copies every
block that ends in an `EXIT` terminator and holds at most `limit`
instructions, terminator included, into each predecessor that ends in an
unconditional `JUMP` to it. The predecessor's jump and edge go; the copies of
the block's operations read what the predecessor passed for its arguments, and
the copied terminator gets its own edges to where the original's lead. A block
left without predecessors is removed. Every instruction counts but those that
emit nothing (`UNSCHEDULED`, `NO_CODE`, operations of no machine opcode).
Conditional predecessors retain their terminators and ordered probabilities.
The copied exits have one successor with implicit probability one; this pass
never duplicates a multi-successor terminator.

`clone_properties` is the target's copy of an operation's properties, `None`
for one it cannot copy, which keeps that block as it is. A block is not
copied either when its own values have uses outside it and its outgoing
edges, or when it is the entry or a landing pad.

The pass works on SSA MIR before register allocation, and after it, where it
also looks through the jump-only blocks that `layout_blocks()` forwards
(`forwarding_blocks()`): a jump that ends up at the block takes a copy, the
jump-only block between stays for whoever else uses it. After allocation the
values an edge passes already sit in the registers of the arguments they
feed, so a copy that reads them in place of the arguments is correct as is.

- `min_predecessors`: copy only a block with at least that many
  predecessors that end in a jump to it (before allocation, 2: a single one
  is better served by placing the block behind it).
- `min_frequency`: copy a block only when every predecessor that jumps to it
  runs at least that often per function entry (`analysis/block_frequency.py`);
  0 copies regardless.
- `calls`: whether a block with a call (`IS_CALL`) may be copied. Before
  allocation it is not, as in LLVM: a call constrains allocation and saving
  around it at each copy.

`duplicate_jump_targets(function, clone_properties, limit)` runs after
`layout_blocks()` (it requires `BLOCKS_LAYOUTED`) and replaces the jump that
ends a block with a copy of its target where that target holds at most
`limit` instructions, ends in an unconditional jump of its own, and neither
comes next nor falls through into its successor. The copy's jump gets an
edge to that successor, passing what the target passed, mapped through the
copy. A target whose predecessors all took copies goes. Targets that are
entered by an indirect branch, landing pads, the entry, blocks that jump to
themselves and blocks whose values are used beyond their outgoing edge stay.

`duplicate_return_targets(function, clone_properties, short)` runs after
`layout_blocks()` too, for code compiled for size, where the other passes
copy nothing. It replaces the jump that ends a block with a copy of its
target where `short(target)` holds, the target ends in an `EXIT`
terminator, and it does not come next. `short` is the target's judgement
that the copy takes no more bytes than the jump it replaces and needs no
unwind rows of its own. A target whose predecessors all took copies goes;
the entry, landing pads and addressed blocks stay.

`duplicate_indirect_branches(function, clone_properties, limit)` runs after
allocation. It copies computed-goto tails into unconditional predecessors,
including calls whose register and frame requirements are already fixed.
The separate size budget counts emitted instructions. Jump tables and
addressed tail blocks stay in place. Shared landing labels retain assigned
register homes; lazy SSA construction repairs definitions used beyond the
copies, including reads before the copied definitions on loop backedges.

`duplicate_branch_tails(function, clone_properties, limit, share)` runs
after `layout_blocks()` as well. It copies a block inside a loop that ends
in a two-way conditional branch and holds at most `limit` instructions into
each predecessor that jumps to it, directly or through forwarded jump-only
blocks, does not have it next, and runs at least `share` times as often as
the block (`analysis/block_frequency.py`). The copy's branch gets edges to
both successors; emission branches to the more probable one and jumps to
the other. Values the block defines and uses beyond it are repaired as for
computed-goto tails. The entry, landing pads, addressed blocks and blocks
that branch to themselves stay.

Why, where it runs, and the limits: doc/tail_duplication.md.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from copy import copy
from itertools import pairwise

from analysis.block_frequency import (
    compute_block_frequencies,
)
from graph.loops import compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, remove_edge
from ir.ssa_construction import (
    SSAConstruct,
    ssa_arguments,
    ssa_read,
    ssa_seal_all,
    ssa_share_definitions,
    ssa_values,
    ssa_write,
)
from mir import analyses
from mir.block_address import is_block_address_branch
from mir.branch_probability import mir_branch_probabilities
from mir.cold_blocks import is_cold_frequency
from mir.definition_order import sort_incoming_edges
from mir.emitted_blocks import emitted_blocks
from mir.jump_table import block_jump_table
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    REGISTERS_ASSIGNED,
    MIFunction,
    block_address,
    copy_successor_probabilities,
    is_abnormal_entry,
    is_landing_pad,
)
from mir.mioperation import (
    IS_CALL,
    CloneProperties,
    ControlFlowShape,
    MIOperationName,
    add_mi_operand,
    is_mi_operation,
    operand_constraints,
)
from mir.pseudo_probe import append_block_probes
from mir.traits import NO_CODE, UNSCHEDULED
from mir.unreachable import remove_blocks, remove_unreachable_blocks
from passes.analysis import AnalysisManager
from scheduler.block_layout import forwarded_value, forwarding_blocks


def instruction_count(block: Block) -> int:
    """The instructions `block` emits, its terminator included."""
    return sum(
        1
        for operation in block.operations
        if is_mi_operation(operation)
        and not operation.has_trait(UNSCHEDULED)
        and not operation.has_trait(NO_CODE)
    )


def _shape(block: Block) -> ControlFlowShape | None:
    if not block.operations:
        return None
    name = block.terminator().name
    return name.control_flow if isinstance(name, MIOperationName) else None


def _self_contained(block: Block) -> bool:
    """Whether the values `block` defines, its arguments included, are used
    only in it and on its outgoing edges, so that copies need no SSA
    repair. An argument of a block with successors can have other uses, in
    the blocks it dominates."""
    values = [
        *block.arguments,
        *(result for operation in block.operations for result in operation.results),
    ]
    for value in values:
        for use in value.uses:
            if isinstance(use, BlockEdgeOperand):
                if use.owner.source is not block:
                    return False
            elif not isinstance(use, OpOperand) or use.owner.block is not block:
                return False
    return True


def _jump_predecessors(
    block: Block, forward: dict[Block, Block]
) -> list[tuple[Block, list[Value]]]:
    """Predecessors ending in a jump that leads to `block`, directly or
    through forwarded jump-only blocks, each with the values it passes for
    the arguments of `block`."""
    result: list[tuple[Block, list[Value]]] = []
    pending: list[tuple[Block, list[Value]]] = [
        (edge.source, [operand.value for operand in edge.operands])
        for edge in block.ins
    ]
    seen: set[Block] = set()
    while pending:
        source, values = pending.pop()
        if source in seen or source is block:
            continue
        seen.add(source)
        # `forward` is from before the first copy, whose SSA repair can have
        # given a jump-only block an argument that is read beyond it: a copy
        # that went around the block would leave those reads undominated.
        if forward.get(source) is block and _self_contained(source):
            # A jump-only block: its predecessors pass its arguments.
            values = [forwarded_value(value, source) for value in values]
            for edge in source.ins:
                passed = [operand.value for operand in edge.operands]
                composed = [
                    passed[value.number]
                    if isinstance(value.owner, Block) and value.owner is source
                    else value
                    for value in values
                ]
                pending.append((edge.source, composed))
            continue
        if len(source.outs) != 1 or _shape(source) is not ControlFlowShape.JUMP:
            continue
        if source.terminator().results:
            continue
        result.append((source, values))
    return result


def _clonable(block: Block, clone_properties: CloneProperties) -> bool:
    return all(
        is_mi_operation(operation) and clone_properties(operation) is not None
        for operation in block.operations
    )


def _copy_into(
    block: Block,
    predecessor: Block,
    values: Sequence[Value],
    clone_properties: CloneProperties,
) -> dict[Value, Value]:
    """Replace the jump ending `predecessor` with a copy of `block`."""
    jump = predecessor.terminator()
    for edge in list(predecessor.outs):
        remove_edge(edge)
    invalidate_operation(jump)
    mapping: dict[Value, Value] = dict(zip(block.arguments, values, strict=True))
    # Before scheduling an operation may read a result defined behind it, so
    # every result exists before the first operand refers to one.
    # Unscheduled operations stay at the start of the block (mir/traits.py).
    clones: list[Operation] = []
    leading = 0
    while leading < len(predecessor.operations) and predecessor.operations[
        leading
    ].has_trait(UNSCHEDULED):
        leading += 1
    for operation in block.operations:
        properties = clone_properties(operation)
        assert properties is not None
        properties.operand_constraints = []
        clone = Operation(
            name=operation.name, block=INVALID_BLOCK, properties=properties
        )
        for result in operation.results:
            mapping[result] = clone.add_result(copy(result.type))
        clone.block = predecessor
        if operation.has_trait(UNSCHEDULED):
            predecessor.operations.insert(leading, clone)
            leading += 1
        else:
            predecessor.operations.append(clone)
        clones.append(clone)
    for operation, clone in zip(block.operations, clones, strict=True):
        for operand, constraint in zip(
            operation.operands, operand_constraints(operation), strict=True
        ):
            assert constraint is not None
            add_mi_operand(
                clone, copy(constraint), mapping.get(operand.value, operand.value)
            )
    append_block_probes(predecessor, block)
    copy_successor_probabilities(block, predecessor)
    for edge in block.outs:
        predecessor.add_successor(
            edge.dest,
            [mapping.get(operand.value, operand.value) for operand in edge.operands],
        )
    return mapping


def _repair_tail_uses(
    block: Block,
    copies: list[tuple[Block, dict[Value, Value]]],
) -> None:
    """Repair definitions used beyond a copied tail, including loop reads.

    A predecessor's old reads precede its newly appended definitions. Read
    those entry versions while construction is unsealed, then publish every
    final write before sealing. This distinguishes an iteration's input from
    the next iteration's value even when both belong to the same block.

    Every value has a definition in the same blocks, the copies' and `block`
    while it is still entered, so which of them reaches a read is found once
    for all of them: a tail that loads one of many pointers hands all the
    others on, too, through a region of hundreds of blocks.
    """
    values = [
        *block.arguments,
        *(result for operation in block.operations for result in operation.results),
    ]
    indices = {value: index for index, value in enumerate(values)}
    construct = SSAConstruct()
    defining = {predecessor for predecessor, _ in copies}
    if block.ins:
        defining.add(block)
    # The reads behind the definitions, for after the writes.
    later: list[tuple[Block, int, Operand]] = []
    for index, value in enumerate(values):
        for use in list(value.uses):
            if isinstance(use, BlockEdgeOperand):
                user = use.owner.source
            else:
                assert isinstance(use, OpOperand)
                user = use.owner.block
            if user is block:
                continue
            if user in defining:
                use.set(ssa_read(ssa_values(construct, user), index, value.type))
            else:
                later.append((user, index, use))
    writes: list[tuple[Block, int, Value]] = []
    for predecessor, mapping in copies:
        for index, value in enumerate(values):
            replacement = mapping[value]
            if replacement in indices:
                replacement = ssa_read(
                    ssa_values(construct, predecessor),
                    indices[replacement],
                    replacement.type,
                )
            writes.append((predecessor, index, replacement))
    for predecessor, index, value in writes:
        ssa_write(ssa_values(construct, predecessor), index, value)
    if block.ins:
        for index, value in enumerate(values):
            ssa_write(ssa_values(construct, block), index, value)
    else:
        # The dead original must not contribute undefined incoming versions.
        for edge in list(block.outs):
            remove_edge(edge)
    # In the order of the uses and copies, not of a set.
    readers = dict.fromkeys(user for user, _, _ in later)
    # With no pre-write reads in the copies, these readers already
    # close the region under predecessors up to the definitions.
    # Otherwise keep the full traversal and its order for cyclic reads.
    if any(
        ssa_values(construct, predecessor).block_arguments for predecessor, _ in copies
    ):
        readers.update(dict.fromkeys(predecessor for predecessor, _ in copies))
        if block.ins:
            readers[block] = None
    ssa_share_definitions(construct, defining, readers)
    ssa_seal_all(construct)
    for user, index, use in later:
        use.set(ssa_read(ssa_values(construct, user), index, values[index].type))
    for argument in ssa_arguments(construct):
        argument.type = copy(argument.type)


def duplicate_indirect_branches(
    function: MIFunction, clone_properties: CloneProperties, limit: int = 10
) -> bool:
    """Unfactor computed-goto tails after allocation, repairing their SSA.

    Copies retain assigned registers and the shared landing labels. Calls
    may be copied now that their preservation and frame work are fixed.
    Jump tables remain owned by their original dispatch blocks.
    """
    assert function.has_property(REGISTERS_ASSIGNED)
    if limit <= 0:
        return False
    changed = False
    # The order of the copies.
    sort_incoming_edges(function.blocks)
    pending = [block for block in function if is_block_address_branch(block)]
    while pending:
        block = pending.pop()
        if (
            block.parent is None
            or block is function.entry()
            or is_landing_pad(block)
            or is_abnormal_entry(block)
            or block_address(block) is not None
            or block_jump_table(block) is not None
            or instruction_count(block) > limit
            or not _clonable(block, clone_properties)
        ):
            continue
        predecessors = _jump_predecessors(block, {})
        if not predecessors:
            continue
        changed = True
        copies = [
            (predecessor, _copy_into(block, predecessor, values, clone_properties))
            for predecessor, values in predecessors
        ]
        _repair_tail_uses(block, copies)
        pending.extend(predecessor for predecessor, _ in copies)
        if not block.ins:
            remove_blocks(function, [block])
    return changed


def duplicate_return_blocks(
    function: MIFunction,
    clone_properties: CloneProperties,
    limit: int,
    *,
    min_predecessors: int = 1,
    min_frequency: float = 0.0,
    calls: bool = True,
    am: AnalysisManager[MIFunction] | None = None,
) -> bool:
    """Copy each small block that leaves the function into the predecessors
    that jump to it (see the module documentation)."""
    if limit <= 0:
        return False
    changed = False
    # The order of the copies.
    sort_incoming_edges(function.blocks)
    entry = function.entry()
    allocated = function.has_property(REGISTERS_ASSIGNED)
    forward = forwarding_blocks(function) if allocated else {}
    frequency = None
    if min_frequency > 0:
        frequency = (
            (am or AnalysisManager(function))
            .get_analysis(analyses.frequencies)
            .frequency
        )
    for block in list(function.blocks):
        if (
            block is entry
            or block.parent is None
            or is_landing_pad(block)
            or is_abnormal_entry(block)
        ):
            continue
        if _shape(block) is not ControlFlowShape.EXIT:
            continue
        if instruction_count(block) > limit:
            continue
        if not calls and any(
            operation.name.has_trait(IS_CALL) for operation in block.operations
        ):
            continue
        predecessors = _jump_predecessors(block, forward)
        if len(predecessors) < min_predecessors:
            continue
        # All or none: a join left to cold predecessors can do worse than
        # the original (doc/tail_duplication.md).
        if frequency is not None and any(
            frequency(predecessor) < min_frequency for predecessor, _ in predecessors
        ):
            continue
        if not _self_contained(block) or not _clonable(block, clone_properties):
            continue
        changed = True
        for predecessor, values in predecessors:
            _copy_into(block, predecessor, values, clone_properties)
        if not block.ins:
            remove_blocks(function, [block])
    if changed and forward:
        # A forwarded jump-only block whose predecessors all took copies
        # has none left, and keeps the block it jumps to (mir/unreachable.py).
        remove_unreachable_blocks(function)
    return changed


def duplicate_branch_tails(
    function: MIFunction,
    clone_properties: CloneProperties,
    limit: int,
    share: float,
    *,
    skip_cold: bool = False,
) -> None:
    """After layout, copy each small block in a loop that ends in a two-way
    conditional branch into the predecessors that jump to it, where it does
    not come next, and run at least `share` times as often as it (see the
    module documentation). With skip_cold, neither end of the jump may
    be cold according to the profile."""
    assert function.has_property(BLOCKS_LAYOUTED)
    if limit <= 0:
        return
    # The order of the copies.
    sort_incoming_edges(function.blocks)
    entry = function.entry()
    following = dict(pairwise(emitted_blocks(function.blocks[:-1])))
    forward = forwarding_blocks(function)
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    frequency = compute_block_frequencies(
        loops, mir_branch_probabilities(loops)
    ).frequency
    changed = False
    for block in list(function.blocks):
        if (
            block is entry
            or block.parent is None
            or is_landing_pad(block)
            or is_abnormal_entry(block)
            or block_address(block) is not None
            or block not in loops.node2loop
            or loops.node2loop[block].depth == 0
            or _shape(block) is not ControlFlowShape.CONDITIONAL
            or len(block.outs) != 2
            or any(edge.dest is block for edge in block.outs)
            or block.terminator().results
            or instruction_count(block) > limit
            or (skip_cold and is_cold_frequency(function, frequency(block)))
        ):
            continue
        threshold = share * frequency(block)
        predecessors = [
            (predecessor, values)
            for predecessor, values in _jump_predecessors(block, forward)
            if frequency(predecessor) >= threshold
            and not (skip_cold and is_cold_frequency(function, frequency(predecessor)))
            # A predecessor that falls into the block saves nothing.
            and following.get(predecessor) is not block
        ]
        if not predecessors:
            continue
        if not _clonable(block, clone_properties):
            continue
        contained = _self_contained(block)
        changed = True
        copies = [
            (predecessor, _copy_into(block, predecessor, values, clone_properties))
            for predecessor, values in predecessors
        ]
        if not contained:
            _repair_tail_uses(block, copies)
        if not block.ins:
            remove_blocks(function, [block])
    if changed and forward:
        # As in duplicate_return_blocks().
        remove_unreachable_blocks(function)


def _jumps(block: Block) -> bool:
    """Whether `block` ends in an unconditional jump without results."""
    return (
        len(block.outs) == 1
        and _shape(block) is ControlFlowShape.JUMP
        and not block.terminator().results
    )


def _jump_tail(
    block: Block,
    following: dict[Block, Block],
    limit: int,
    clone_properties: CloneProperties,
) -> bool:
    """Whether a jump to `block` may take a copy of it after layout."""
    return (
        _jumps(block)
        and not is_landing_pad(block)
        and not is_abnormal_entry(block)
        and block_address(block) is None
        and block.outs[0].dest is not block
        # A block that falls through saves nothing by being copied.
        and following.get(block) is not block.outs[0].dest
        and instruction_count(block) <= limit
        and _self_contained(block)
        and _clonable(block, clone_properties)
    )


def duplicate_jump_targets(
    function: MIFunction, clone_properties: CloneProperties, limit: int
) -> None:
    """After layout, replace each jump to a block of at most `limit`
    instructions that ends in a jump of its own, does not come next and
    does not fall through, with a copy of that block (see the module
    documentation)."""
    assert function.has_property(BLOCKS_LAYOUTED)
    if limit <= 0:
        return
    # The order of the copies.
    sort_incoming_edges(function.blocks)
    entry = function.entry()
    layout = emitted_blocks(function.blocks[:-1])
    following = dict(pairwise(layout))
    targets: list[Block] = []
    for source in layout:
        if not _jumps(source):
            continue
        target = source.outs[0].dest
        if (
            target is source
            or target is entry
            or following.get(source) is target
            or not _jump_tail(target, following, limit, clone_properties)
        ):
            continue
        values = [operand.value for operand in source.outs[0].operands]
        _copy_into(target, source, values, clone_properties)
        targets.append(target)
    for target in targets:
        if target.parent is not None and not target.ins:
            remove_blocks(function, [target])


def duplicate_return_targets(
    function: MIFunction,
    clone_properties: CloneProperties,
    short: Callable[[Block], bool],
) -> None:
    """After layout, replace each jump to a block that leaves the function,
    does not come next and is `short`, with a copy of that block (see the
    module documentation)."""
    assert function.has_property(BLOCKS_LAYOUTED)
    # The order of the copies.
    sort_incoming_edges(function.blocks)
    entry = function.entry()
    layout = emitted_blocks(function.blocks[:-1])
    following = dict(pairwise(layout))
    verdicts: dict[Block, bool] = {}
    targets: list[Block] = []
    for source in layout:
        if not _jumps(source):
            continue
        target = source.outs[0].dest
        if target is source or target is entry or following.get(source) is target:
            continue
        verdict = verdicts.get(target)
        if verdict is None:
            verdict = (
                _shape(target) is ControlFlowShape.EXIT
                and not is_landing_pad(target)
                and not is_abnormal_entry(target)
                and block_address(target) is None
                and _self_contained(target)
                and _clonable(target, clone_properties)
                and short(target)
            )
            verdicts[target] = verdict
        if not verdict:
            continue
        values = [operand.value for operand in source.outs[0].operands]
        _copy_into(target, source, values, clone_properties)
        targets.append(target)
    for target in dict.fromkeys(targets):
        if target.parent is not None and not target.ins:
            remove_blocks(function, [target])
