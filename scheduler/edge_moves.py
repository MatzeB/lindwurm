"""Hoist the moves out of split edge blocks, after register allocation.

Critical edge splitting gives an edge from a conditional branch a block of its
own, and register allocation puts the edge's moves there: copies into block
arguments, constants rematerialized into their registers. Such a block has to
jump to its successor, since only one predecessor of a join can fall through
into it. `hoist_edge_moves()` moves those instructions in front of the
branch instead, which leaves the block empty for block layout to forward:
the branch goes straight to the join. The other successor then executes them
too, for nothing, which is why only cheap edges' blocks qualify.

A block B qualifies when

- its only predecessor P ends in a conditional branch, and B in a jump;
- B has no `no_edge_hoist` property: select preparation marks computation
  arms that it deliberately made conditional;
- every other instruction of B reads and writes registers only: no state,
  which memory accesses and side effects have, and no clobbers;
- an operation the target excludes from speculation must already be
  needed by every successor;
- nothing they write is live at the end of P towards another successor, is
  read by P's branch (flags or data), or is fed on another of P's edges;
- B runs at least a third as often as P's other successors together, going
  by block frequencies: the moves cost those paths less than the jump
  costs B's. The weights are scaled ones (`scaled_weight()`), not clamped:
  with a profile a hot loop of `main` runs far above the clamp, where every
  block would weigh the same and every edge would pass. sphereflake's
  unrolled square root ran each exit's copy on all five tests.

Operands naming B's block arguments are rewritten to the values P passes on
the edge, which have the same registers; an argument nothing reads any more
goes, with what the edge passes it. The registers of what the edge still
passes count among those the moves must not write. Reloads would need their state
rethreaded and are left in place, and so are instructions writing flags: a
zeroing `xor` has to be a `mov` for that, so the pass runs before late
combining turns one into the other.

An indirect branch's edge blocks qualify together (`_hoist_indirect()`):
where several hold the same moves of the same values into the same
registers, one copy of them goes in front of the branch, under the same
conditions for the edges that do not have them.

The other way round, a constant in front of P's branch that only B reads,
on its edge or in it, goes into B where B fails that frequency test
(`_sink_constants()`): placement puts a constant with several uses at
their common dominator, and where allocation rematerialized it for the
others, one definition is left that every path through P executes for an
edge that is rarely taken. A recursion's `return 1` on its cold edge is
the case (Shootout-C++ ackermann with a profile).

Register liveness uses cached block transfers and a predecessor worklist.
Each hoist refreshes the transfers of the blocks it changed and re-solves
affected register units from empty sets along the predecessor paths, and
only blocks that what changed can affect are tried again (`_Candidates`).

Requires SCHEDULED and REGISTERS_ASSIGNED, before block layout. It may run
again after frame lowering, when the saves of callee-saved registers have
left the edges.
"""

from __future__ import annotations

from collections import deque
from collections.abc import Iterable
from dataclasses import dataclass
from heapq import heappop, heappush

from analysis.block_frequency import BlockFrequencyInfo
from ir.ir import (
    KEEP,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from mir import analyses
from mir.arbitrary import is_arbitrary, localize_unallocated_arbitrary
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    get_value_name,
    has_no_edge_hoist,
)
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    MIOperationName,
    clobbered_register_units,
)
from mir.mistate import StateType
from mir.registers import RegisterUnits, assigned_register, step_backward
from mir.traits import DISTINCT, NO_CODE, UNSCHEDULED
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from scheduler.adjacency import ShouldScheduleAdjacent, adjacent, requested_pairs

DEBUG = False

# B has to run at least this share of what P's other successors run together.
_MIN_SHARE = 1 / 3


def _units(value: Value) -> RegisterUnits:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


@dataclass(slots=True, frozen=True)
class _RegisterTransfer:
    """A block's backward transfer: generated | (live_out & preserved)."""

    generated: RegisterUnits
    preserved: RegisterUnits


def _register_transfer(block: Block) -> _RegisterTransfer:
    # The transfer distributes over union. Evaluate the existing instruction
    # semantics on empty/all sets to include kills, clobbers and tied reads
    # without duplicating those rules here. Edge reads precede the terminator
    # when walking backward; block arguments kill at the top of the block.
    generated = 0
    for edge in block.outs:
        for operand in edge.operands:
            if not is_arbitrary(operand.value):
                generated |= _units(operand.value)
    preserved = -1
    for operation in reversed(block.operations):
        generated = step_backward(operation, generated)
        preserved = step_backward(operation, preserved)
    for argument in block.arguments:
        units = _units(argument)
        generated &= ~units
        preserved &= ~units
    return _RegisterTransfer(generated, preserved)


def _live_in_units(
    function: MIFunction, transfers: dict[Block, _RegisterTransfer]
) -> dict[Block, RegisterUnits]:
    """Compute initial register liveness, including closed loops."""
    live_in: dict[Block, RegisterUnits] = dict.fromkeys(function.blocks, 0)
    _solve_live_in(transfers, live_in, deque(reversed(function.blocks)))
    return live_in


def _solve_live_in(
    transfers: dict[Block, _RegisterTransfer],
    live_in: dict[Block, RegisterUnits],
    pending: deque[Block],
) -> None:
    queued = set(pending)
    while pending:
        block = pending.popleft()
        queued.remove(block)
        live = 0
        for edge in block.outs:
            live |= live_in[edge.dest]
        transfer = transfers[block]
        live = transfer.generated | (live & transfer.preserved)
        if live == live_in[block]:
            continue
        live_in[block] = live
        for edge in block.ins:
            predecessor = edge.source
            if predecessor not in queued:
                pending.append(predecessor)
                queued.add(predecessor)


def _refresh_live_in(
    changed: Iterable[Block],
    transfers: dict[Block, _RegisterTransfer],
    live_in: dict[Block, RegisterUnits],
) -> Iterable[Block]:
    """Clear and recompute bits that can depend on a changed transfer; return
    the blocks whose live-in units may have changed."""
    dirty: dict[Block, RegisterUnits] = {}
    pending: deque[tuple[Block, RegisterUnits]] = deque()
    for block in changed:
        old = transfers[block]
        new = _register_transfer(block)
        transfers[block] = new
        units = (old.generated ^ new.generated) | (old.preserved ^ new.preserved)
        if units:
            pending.append((block, units))
    while pending:
        block, units = pending.popleft()
        previous = dirty.get(block, 0)
        units &= ~previous
        if not units:
            continue
        dirty[block] = previous | units
        live_in[block] &= ~units
        for edge in block.ins:
            predecessor = edge.source
            transfer = transfers[predecessor]
            affected = units & transfer.preserved & ~transfer.generated
            if affected:
                pending.append((predecessor, affected))
    # A cycle can otherwise keep a bit live after its final use is removed.
    # Unaffected bits still have their original least fixed point.
    _solve_live_in(transfers, live_in, deque(dirty))
    return dirty


def _movable(block: Block) -> bool:
    """Whether everything in `block` but its jump reads and writes registers
    only, and none of it writes flags a branch in front of it could read."""
    if not block.operations or has_no_edge_hoist(block):
        return False
    name = block.terminator().name
    if not isinstance(name, MIOperationName):
        return False
    if name.control_flow is not ControlFlowShape.JUMP:
        return False
    operations = block.operations[:-1]
    if not operations:
        return False
    for operation in operations:
        if operation.has_trait(UNSCHEDULED) or operation.has_trait(MI_CLOBBERS):
            return False
        for operand in operation.operands:
            if isinstance(operand.value.type, StateType):
                return False
        for result in operation.results:
            if isinstance(result.type, StateType):
                return False
            # An uncommitted ARBITRARY has no register; it moves with its
            # reader, which is in this block (mir/arbitrary.py).
            if assigned_register(result) is None and not is_arbitrary(result):
                return False
    return True


def _reads_only_in(value: Value, block: Block) -> bool:
    """Whether every use of `value` is an operand in `block` or on one of
    its outgoing edges."""
    for use in value.uses:
        if isinstance(use, OpOperand):
            if use.owner.block is not block:
                return False
        elif isinstance(use, BlockEdgeOperand):
            if use.owner.source is not block:
                return False
        else:
            return False
    return bool(value.uses)


def _sink_constants(
    function: MIFunction, frequencies: BlockFrequencyInfo[Block]
) -> None:
    """Move the constants in front of a conditional branch that only one
    successor reads into that successor, where it ends in a jump, has no
    other predecessor and runs too rarely for `_hoist()` to take its moves
    back: every other path then no longer computes them."""
    for block in function.blocks:
        if len(block.ins) != 1 or not block.operations or has_no_edge_hoist(block):
            continue
        name = block.terminator().name
        if (
            not isinstance(name, MIOperationName)
            or name.control_flow is not ControlFlowShape.JUMP
        ):
            continue
        edge = block.ins[0]
        predecessor = edge.source
        branch = predecessor.terminator()
        name = branch.name
        if (
            predecessor is block
            or not isinstance(name, MIOperationName)
            or name.control_flow is not ControlFlowShape.CONDITIONAL
        ):
            continue
        others = [other for other in predecessor.outs if other is not edge]
        if not others or any(other.dest is block for other in others):
            continue
        other_weight = sum(frequencies.scaled_weight(other.dest) for other in others)
        if frequencies.scaled_weight(block) >= _MIN_SHARE * other_weight:
            continue
        position = 0
        for operation in predecessor.operations[:-1]:
            if (
                operation.operands
                or len(operation.results) != 1
                or operation.has_trait(UNSCHEDULED)
                or operation.has_trait(NO_CODE)
                or operation.has_trait(DISTINCT)
                or operation.has_trait(KEEP)
                or operation.has_trait(MI_CLOBBERS)
            ):
                continue
            result = operation.results[0]
            if (
                isinstance(result.type, StateType)
                or assigned_register(result) is None
                or not _reads_only_in(result, block)
            ):
                continue
            predecessor.operations.remove(operation)
            block.operations.insert(position, operation)
            operation.block = block
            position += 1
            if DEBUG:
                print(
                    f"Sunk a constant of {get_value_name(predecessor)} "
                    f"into {get_value_name(block)}"
                )


@dataclass(slots=True, frozen=True)
class _Hoisted:
    """What hoisting a block changed: the blocks whose transfers did, and the
    values its moves and edge read, whose uses did."""

    changed: tuple[Block, ...]
    read: tuple[Value, ...]


def _conditional_source(block: Block) -> Block | None:
    """The block that `block` is entered from only, where that ends in a
    conditional branch."""
    if len(block.ins) != 1:
        return None
    predecessor = block.ins[0].source
    name = predecessor.terminator().name
    if (
        not isinstance(name, MIOperationName)
        or name.control_flow is not ControlFlowShape.CONDITIONAL
    ):
        return None
    return predecessor


class _Candidates:
    """The blocks `_hoist()` may hoist, and which of them to look at next.

    The first block in function order that can be hoisted is, until there is
    none. Trying all again after each would take time quadratic in the
    function; a block that failed can only succeed once something it was
    judged by changed: itself, its predecessor, the registers live into the
    predecessor's other successors, or the uses of its arguments. Hoisting
    makes no block a candidate that was none: it only adds to blocks that
    end in a conditional branch, and what it drops from others are moves as
    the candidates have them."""

    def __init__(self, function: MIFunction) -> None:
        self.blocks: list[Block] = []
        self.dependents: dict[Block, list[int]] = {}
        for block in function.blocks:
            predecessor = _conditional_source(block)
            if predecessor is None or not _movable(block):
                continue
            index = len(self.blocks)
            self.blocks.append(block)
            judged_by = [block, predecessor, *(edge.dest for edge in predecessor.outs)]
            for other in dict.fromkeys(judged_by):
                self.dependents.setdefault(other, []).append(index)
        self.queue: list[int] = []
        self.queued: set[int] = set()
        self.queue_all()

    def queue_all(self) -> None:
        self.queue = list(range(len(self.blocks)))
        self.queued = set(self.queue)

    def next(self) -> Block | None:
        if not self.queue:
            return None
        index = heappop(self.queue)
        self.queued.remove(index)
        return self.blocks[index]

    def touch(self, blocks: Iterable[Block]) -> None:
        for block in blocks:
            for index in self.dependents.get(block, ()):
                if index not in self.queued:
                    self.queued.add(index)
                    heappush(self.queue, index)


def _hoist(
    block: Block,
    frequencies: BlockFrequencyInfo[Block],
    live_in: dict[Block, RegisterUnits],
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None,
    no_speculation: tuple[OperationName, ...] = (),
) -> _Hoisted | None:
    """Hoist the moves of `block` if it qualifies."""
    predecessor = _conditional_source(block)
    if predecessor is None or not _movable(block):
        return None
    edge = block.ins[0]
    branch = predecessor.terminator()
    others = [other for other in predecessor.outs if other is not edge]
    if not others or any(other.dest is block for other in others):
        return None
    other_weight = sum(frequencies.scaled_weight(other.dest) for other in others)
    if frequencies.scaled_weight(block) < _MIN_SHARE * other_weight:
        return None

    # What the other paths still need at the end of the predecessor.
    blocked = 0
    for operand in branch.operands:
        blocked |= _units(operand.value)
    for other in others:
        blocked |= live_in[other.dest]
        for operand in other.operands:
            if not is_arbitrary(operand.value):
                blocked |= _units(operand.value)
    operations = block.operations[:-1]
    written = 0
    for operation in operations:
        for result in operation.results:
            written |= _units(result)
    # The edge still passes what the block's arguments need after the
    # moves are gone, the jump's own edge operands, so those registers
    # have to survive the moves too.
    moved = set(operations)
    for argument, operand in zip(block.arguments, edge.operands, strict=True):
        if any(
            not isinstance(use, OpOperand) or use.owner not in moved
            for use in argument.uses
        ):
            blocked |= _units(operand.value)
    if written & blocked:
        return None

    # Operands naming the block's arguments take what the edge passes.
    passed = {
        argument: operand.value
        for argument, operand in zip(block.arguments, edge.operands, strict=True)
    }
    if no_speculation and _speculates(block, others, no_speculation):
        return None
    read: list[Value] = []
    for operation in operations:
        for operand in operation.operands:
            value = operand.value
            read.append(passed[value] if value.owner is block else value)
    before = _insertion_point(predecessor, branch, read, written)
    if (
        before is branch
        and should_schedule_adjacent is not None
        and any(
            second is branch and adjacent(predecessor.operations, first, second)
            for first, second in requested_pairs(
                predecessor.operations, should_schedule_adjacent
            )
        )
    ):
        # A copy requiring the producer's result cannot precede the pair.
        # Keep it conditional instead of inserting it inside a fused pair.
        return None
    for operation in operations:
        for operand in operation.operands:
            if operand.value.owner is block:
                operand.set(passed[operand.value])
        block.operations.remove(operation)
        index = predecessor.operations.index(before)
        predecessor.operations.insert(index, operation)
        operation.block = predecessor
    # Arguments only the moves read are dead now, and so is what the edge
    # passes them, which would otherwise stay live across the moves.
    for argument in reversed(list(block.arguments)):
        if not argument.uses:
            remove_block_argument(argument)
    if DEBUG:
        print(f"Hoisted {get_value_name(block)} into {get_value_name(predecessor)}")
    merged = _merge_duplicates(operations, [other.dest for other in others])
    return _Hoisted((predecessor, block, *merged), (*passed.values(), *read))


def _move_key(
    operations: list[Operation], passed: dict[Value, Value]
) -> tuple[object, ...] | None:
    """What makes the moves of an edge block the same as another's: each
    instruction's opcode, properties, operands (block arguments as what the
    edge passes) and result registers. None for what cannot be compared."""
    key: list[object] = []
    for operation in operations:
        if operation.has_trait(DISTINCT):
            return None
        operands = tuple(
            passed.get(operand.value, operand.value) for operand in operation.operands
        )
        registers = tuple(assigned_register(result) for result in operation.results)
        if None in registers:
            return None
        key.append((operation.name, operation.properties, operands, registers))
    return tuple(key)


def _speculates(
    block: Block, others: list[BlockEdge], no_speculation: tuple[OperationName, ...]
) -> bool:
    """An expensive prefix must already run on the remaining paths.
    Match the operands as they will look to _merge_duplicates()."""
    for i in range(len(block.operations) - 2, -1, -1):
        if block.operations[i].name in no_speculation:
            passed = {
                arg: op.value
                for arg, op in zip(block.arguments, block.ins[0].operands, strict=True)
            }
            key = _move_key(block.operations[: i + 1], passed)
            return key is None or any(
                len(edge.dest.ins) != 1
                or _move_key(edge.dest.operations[: i + 1], {}) != key
                for edge in others
            )
    return False


def _hoist_indirect(
    function: MIFunction,
    frequencies: BlockFrequencyInfo[Block],
    live_in: dict[Block, RegisterUnits],
    no_speculation: tuple[OperationName, ...] = (),
) -> tuple[Block, ...] | None:
    """Hoist the moves that the edge blocks of an indirect branch repeat.

    A jump table's targets are often joins, so every edge to them has a
    block of its own, and where all those edges pass the same value into
    the same register each block holds the same copy and a jump. Read
    once in front of the branch, the copy serves them all, and the blocks
    are left empty: folly's `crc32c_hw` dispatches into a chain of
    `crc32q` with the running value, and each of its 26 table entries
    was `mov %rcx, %rax; jmp`. A successor with no other predecessor
    that starts with the same copy has it dropped (`_merge_duplicates()`).
    The blocks with the copy must run at least a third as often as the
    other successors, as for a conditional branch.
    """
    for predecessor in function.blocks:
        if not predecessor.operations:
            continue
        branch = predecessor.terminator()
        name = branch.name
        if (
            not isinstance(name, MIOperationName)
            or name.control_flow is not ControlFlowShape.INDIRECT
        ):
            continue
        # Properties need not hash: compare the keys one by one.
        groups: list[tuple[tuple[object, ...], list[Block]]] = []
        for edge in predecessor.outs:
            block = edge.dest
            if len(block.ins) != 1 or block is predecessor or not _movable(block):
                continue
            passed = {
                argument: operand.value
                for argument, operand in zip(
                    block.arguments, edge.operands, strict=True
                )
            }
            key = _move_key(block.operations[:-1], passed)
            if key is None:
                continue
            for known, blocks in groups:
                if known == key:
                    blocks.append(block)
                    break
            else:
                groups.append((key, [block]))
        if not groups:
            continue
        group = max(
            (blocks for _, blocks in groups),
            key=lambda blocks: (
                sum(frequencies.scaled_weight(block) for block in blocks),
                len(blocks),
            ),
        )
        if len(group) < 2:
            continue
        members = set(group)
        others = [edge for edge in predecessor.outs if edge.dest not in members]
        weight = sum(frequencies.scaled_weight(block) for block in group)
        other_weight = sum(frequencies.scaled_weight(edge.dest) for edge in others)
        if weight < _MIN_SHARE * other_weight:
            continue
        first = group[0]
        operations = first.operations[:-1]
        if others and no_speculation and _speculates(first, others, no_speculation):
            continue
        written = 0
        for operation in operations:
            for result in operation.results:
                written |= _units(result)
        blocked = 0
        for operand in branch.operands:
            blocked |= _units(operand.value)
        for edge in others:
            blocked |= live_in[edge.dest]
            for operand in edge.operands:
                if not is_arbitrary(operand.value):
                    blocked |= _units(operand.value)
        for block in group:
            edge = block.ins[0]
            moved = set(block.operations[:-1])
            for argument, operand in zip(block.arguments, edge.operands, strict=True):
                if any(
                    not isinstance(use, OpOperand) or use.owner not in moved
                    for use in argument.uses
                ):
                    blocked |= _units(operand.value)
            # What the edge passes on besides the moves' results has to
            # survive them.
            for operand in block.outs[0].operands:
                value = operand.value
                if value.owner not in moved and not is_arbitrary(value):
                    blocked |= _units(value)
        if written & blocked:
            continue

        for block in group:
            edge = block.ins[0]
            passed = {
                argument: operand.value
                for argument, operand in zip(
                    block.arguments, edge.operands, strict=True
                )
            }
            for operation in block.operations[:-1]:
                for operand in operation.operands:
                    if operand.value.owner is block:
                        operand.set(passed[operand.value])
        index = predecessor.operations.index(branch)
        for operation in operations:
            first.operations.remove(operation)
            predecessor.operations.insert(index, operation)
            operation.block = predecessor
            index += 1
        for block in group[1:]:
            for operation, twin in zip(
                list(block.operations[:-1]), operations, strict=True
            ):
                for result, kept in zip(operation.results, twin.results, strict=True):
                    replace_uses_with(result, kept)
                invalidate_operation(operation)
        for block in group:
            for argument in reversed(list(block.arguments)):
                if not argument.uses:
                    remove_block_argument(argument)
        if DEBUG:
            print(
                f"Hoisted the moves of {len(group)} edge blocks into "
                f"{get_value_name(predecessor)}"
            )
        merged = _merge_duplicates(operations, [edge.dest for edge in others])
        return predecessor, *group, *merged
    return None


def _merge_duplicates(moves: list[Operation], blocks: list[Block]) -> list[Block]:
    """Drop what repeats a hoisted move at the top of another successor.

    Both of a branch's successors often need the same copy: ackermann's
    argument goes into RAX for the early return and for the loop. Once one
    edge's copy is in front of the branch, the other successor's is
    redundant if it has no other predecessor and nothing in it writes the
    register first. Its register was not live into that successor, or the
    hoist would not have happened, so nothing there reads the old contents.
    Its operands are the same values in the same registers. A hoisted move
    that a later one overwrites, as `lea sym, %rcx; lea 92(%rcx,%r14), %rcx`
    does, no longer holds its value at the branch and repeats nothing.
    Return the blocks that changed.
    """
    kept: list[Operation] = []
    later = 0
    for move in reversed(moves):
        units = 0
        for result in move.results:
            units |= _units(result)
        if not units & later:
            kept.append(move)
        later |= units | clobbered_register_units(move)
    moves = kept
    changed: list[Block] = []
    for block in blocks:
        if len(block.ins) != 1:
            continue
        written = 0
        for operation in list(block.operations[:-1]):
            twin = next(
                (
                    move
                    for move in moves
                    if move.name is operation.name
                    and not move.has_trait(DISTINCT)
                    and move.properties == operation.properties
                    and len(move.results) == len(operation.results) == 1
                    and [o.value for o in move.operands]
                    == [o.value for o in operation.operands]
                    and assigned_register(move.results[0])
                    is assigned_register(operation.results[0])
                ),
                None,
            )
            units = _units(operation.results[0]) if len(operation.results) == 1 else 0
            if twin is not None and not written & units:
                replace_uses_with(operation.results[0], twin.results[0])
                invalidate_operation(operation)
                if block not in changed:
                    changed.append(block)
                continue
            for result in operation.results:
                written |= _units(result)
            written |= clobbered_register_units(operation)
    return changed


def _insertion_point(
    block: Block, branch: Operation, read: list[Value], written: RegisterUnits
) -> Operation:
    """Keep the branch next to its producer where possible, which
    permits fusion for a compare. The producer can also be a call if
    the branch tests its result directly. Check implicit clobbers as
    well as explicit writes, even results that nothing reads."""
    tested = next(
        (
            operand.value
            for operand in branch.operands
            if isinstance(operand, OpOperand)
        ),
        None,
    )
    if (
        tested is None
        or not isinstance(tested.owner, Operation)
        or tested.owner.block is not block
    ):
        return branch
    producer = tested.owner
    operations = block.operations
    between = operations[operations.index(producer) + 1 : operations.index(branch)]
    if any(not op.has_trait(NO_CODE) for op in between):
        return branch
    if any(value.owner in between for value in read):
        return branch
    if any(value in producer.results for value in read):
        return branch
    if clobbered_register_units(producer) & written:
        return branch
    for operand in producer.operands:
        if _units(operand.value) & written:
            return branch
    for result in producer.results:
        if _units(result) & written:
            return branch
    return producer


@managed_pass
def hoist_edge_moves(
    function: MIFunction,
    *,
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None,
    no_speculation: tuple[OperationName, ...] = (),
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    analyses.preserve_flow(am)
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    frequencies = (am or AnalysisManager(function)).get_analysis(analyses.frequencies)
    _sink_constants(function, frequencies)
    transfers = {block: _register_transfer(block) for block in function.blocks}
    live_in = _live_in_units(function, transfers)
    candidates = _Candidates(function)
    while True:
        while (block := candidates.next()) is not None:
            hoisted = _hoist(
                block, frequencies, live_in, should_schedule_adjacent, no_speculation
            )
            if hoisted is None:
                continue
            candidates.touch(hoisted.changed)
            candidates.touch(_refresh_live_in(hoisted.changed, transfers, live_in))
            candidates.touch(
                value.owner for value in hoisted.read if isinstance(value.owner, Block)
            )
        changed = _hoist_indirect(function, frequencies, live_in, no_speculation)
        if changed is None:
            break
        _refresh_live_in(changed, transfers, live_in)
        candidates.queue_all()
    # A hoisted ARBITRARY that the edge it stays on reads needs one there.
    localize_unallocated_arbitrary(function)
