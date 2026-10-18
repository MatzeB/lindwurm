"""
Tail duplication of return blocks: a copy of a small block that leaves the
function in place of each jump to it.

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
- `with_arguments`: copy only a block with arguments other than its state,
  a join of values, whose copies then need no join copies.
- `calls`: whether a block with a call (an operation that clobbers
  registers, `MI_CLOBBERS`) may be copied. Before allocation it is not, as
  in LLVM: a call constrains allocation and saving around it at each copy.

Why, where it runs, and the limits: doc/tail_duplication.md.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from copy import copy

from analysis.block_frequency import (
    compute_block_frequencies,
)
from graph.loops import compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, remove_edge
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    MIFunction,
    is_landing_pad,
)
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    MIOperationName,
    MIOperationProperties,
    add_mi_operand,
    is_mi_operation,
    operand_constraints,
)
from mir.mistate import StateType
from mir.traits import NO_CODE, UNSCHEDULED
from scheduler.block_layout import forwarding_blocks

CloneProperties = Callable[[Operation], MIOperationProperties | None]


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
    """Whether the values `block` defines are used only in it and on its
    outgoing edges, so that copies need no SSA repair."""
    for operation in block.operations:
        for result in operation.results:
            for use in result.uses:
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
        if forward.get(source) is block:
            # A jump-only block: its predecessors pass its arguments.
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
) -> None:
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
    for edge in block.outs:
        predecessor.add_successor(
            edge.dest,
            [mapping.get(operand.value, operand.value) for operand in edge.operands],
        )


def _remove_block(function: MIFunction, block: Block) -> None:
    assert not block.ins
    for edge in list(block.outs):
        remove_edge(edge)
    for operation in block.operations:
        for operand in operation.operands:
            operand.clear()
    for operation in list(block.operations):
        invalidate_operation(operation)
    for argument in block.arguments:
        assert not argument.uses
    block.arguments.clear()
    function.blocks.remove(block)
    block.parent = None


def duplicate_return_blocks(
    function: MIFunction,
    clone_properties: CloneProperties,
    limit: int,
    *,
    min_predecessors: int = 1,
    min_frequency: float = 0.0,
    with_arguments: bool = False,
    calls: bool = True,
) -> None:
    """Copy each small block that leaves the function into the predecessors
    that jump to it (see the module documentation)."""
    if limit <= 0:
        return
    entry = function.entry()
    allocated = function.has_property(REGISTERS_ASSIGNED)
    forward = forwarding_blocks(function) if allocated else {}
    frequency = None
    if min_frequency > 0:
        loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
        frequency = compute_block_frequencies(
            loops,
            mir_branch_probabilities(loops),
        ).frequency
    for block in list(function.blocks):
        if block is entry or block.parent is None or is_landing_pad(block):
            continue
        if _shape(block) is not ControlFlowShape.EXIT:
            continue
        if instruction_count(block) > limit:
            continue
        if not calls and any(
            operation.name.has_trait(MI_CLOBBERS) for operation in block.operations
        ):
            continue
        if with_arguments and all(
            isinstance(argument.type, StateType) for argument in block.arguments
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
        for predecessor, values in predecessors:
            _copy_into(block, predecessor, values, clone_properties)
        if not block.ins:
            _remove_block(function, block)
