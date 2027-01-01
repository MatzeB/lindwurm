"""Carry loop invariants in a register of their own through hot loops.

Run on scheduled MIR right before allocation; the CFG must not change between
this and the allocator's loop and frequency analysis. For each chosen value
read inside a single-entry loop, the header gets a new argument that the entry
edge feeds the value and every back edge the argument itself, and the loop's
reads take the argument instead. The allocator places the argument like any
loop phi, in whatever register it likes, so the value is restored once on the
way in rather than at every read, and not only into the register it was
defined in. The loop's register pressure (analysis/register_pressure.py)
bounds how many values a loop takes. See doc/regalloc_entries.md.
"""

from __future__ import annotations

from collections.abc import Callable
from copy import copy
from dataclasses import dataclass

from analysis.block_frequency import BlockFrequencyInfo
from analysis.register_pressure import RegisterPressure
from graph.loops import (
    Loop,
    LoopInfo,
    LoopRegion,
    loop_regions,
    loops_with_boundary_edges,
)
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation
from ir.ssa_construction import (
    SSAConstruct,
    ssa_arguments,
    ssa_read,
    ssa_values,
    ssa_write,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.registers import RegisterClass
from mir.returns_twice import dispatch_block
from regalloc.liveness import LivenessInfo


@dataclass(slots=True)
class CarriedValue:
    """A header argument standing in for a value throughout `loop`: `value`
    is what the edge into the loop passes it, holding the same bits."""

    value: Value
    loop: Loop[Block]


def _reads(
    value: Value, members: LoopRegion[Block]
) -> list[OpOperand | BlockEdgeOperand]:
    """The reads of `value` inside the loop, edge operands out of it included."""
    reads: list[OpOperand | BlockEdgeOperand] = []
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            if use.owner.source in members:
                reads.append(use)
        else:
            assert isinstance(use, OpOperand)
            if use.owner.block in members:
                reads.append(use)
    return reads


def _fixed(use: OpOperand | BlockEdgeOperand) -> bool:
    """Whether the read wants one particular register."""
    if isinstance(use, BlockEdgeOperand):
        destination = use.owner.dest.arguments[use.number]
        return isinstance(destination.type, FixedRegisterResult)
    constraint = operand_constraints(use.owner)[use.number]
    return isinstance(constraint, FixedRegisterOperand)


def _read_block(use: OpOperand | BlockEdgeOperand) -> Block:
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source
    block = use.owner.block
    assert block is not INVALID_BLOCK
    return block


def _loop_pressure(
    regions: dict[Loop[Block], LoopRegion[Block]], pressure: RegisterPressure
) -> tuple[dict[Loop[Block], int], dict[Loop[Block], dict[str, int]]]:
    clobbers: dict[Loop[Block], int] = {}
    peaks: dict[Loop[Block], dict[str, int]] = {}
    for loop in regions:
        if loop.parent is None:
            continue
        clobbered = 0
        peak = dict.fromkeys((bank.name for bank in pressure.banks), 0)
        for member in loop.members:
            if isinstance(member, Loop):
                clobbered |= clobbers[member]
                counts = peaks[member]
                for bank in peak:
                    peak[bank] = max(peak[bank], counts[bank])
            else:
                for operation in member.operations:
                    if operation.has_trait(MI_CLOBBERS):
                        clobbered |= clobbered_register_units(operation)
                for bank in peak:
                    peak[bank] = max(peak[bank], pressure.blocks[member][bank].count)
        clobbers[loop] = clobbered
        peaks[loop] = peak
    return clobbers, peaks


def carry_loop_invariants(
    function: MIFunction,
    pressure: RegisterPressure,
    liveness: LivenessInfo,
    loop_info: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block],
    register_class: Callable[[Value], RegisterClass | None],
    stand_in: Callable[[Value, RegisterClass], RegisterClassResult],
    rematerializable: Callable[[Value], bool],
    rematerialize: Callable[[Operation, Value], Value],
    is_constant_pool_load: Callable[[Operation], bool],
    fold_constant: Callable[[Operation, int, Value], object | None] | None = None,
    *,
    rebuild: bool = True,
) -> tuple[dict[Value, CarriedValue], set[Block]]:
    """Split chosen invariants at their loop headers. Return the new header
    arguments and blocks whose instructions or arguments changed.

    Outer loops choose first, nearest the entry. A loop's room for invariants
    is its bank capacity less the pressure of what it computes itself: its
    peak less the values live through it, all of which are live at every
    point in it. Invariants an enclosing loop carries already take their share.
    The rest goes to the invariants the loop reads most often, as long as that
    beats restoring them at their reads. `pressure` is that of the function
    as it is (`compute_register_pressure()`), using the same `liveness`.
    `register_class` says where a copy of a value may live, None for
    nowhere, and `stand_in` the type of a header argument for it there.

    With rebuild=False, leave rematerializable values to allocation.
    By default a value rebuilt from its definition, carried only through
    loops that clobber no register of its class (no calls), gets no header
    argument,
    which could only be stored once evicted: `rematerialize` clones its
    definition at the end of the block that enters the loop instead, and the
    loop reads the clone. The clone can be rebuilt as well, and the original
    stays for the reads outside the loop, where dropping it costs nothing.
    An inner loop leaves a constant-pool load defined outside its enclosing
    loop in place, so entering the inner loop cannot repeat the load on
    every outer round.

    With `fold_constant`, a rematerializable candidate the room leaves out
    has its reads in the loop take their memory form instead, where the
    target has one (as `RegAllocContext.fold_constant`): kept in a register
    it would be rebuilt on every round anyway.

    A function with abnormal edges carries nothing.
    """
    if not any(isinstance(member, Loop) for member in loop_info.root.members):
        return {}, set()
    if dispatch_block(function) is not None:
        # A stand-in could flow along an abnormal edge into a block entered
        # with every register clobbered (doc/returns_twice.md).
        return {}, set()
    banks = pressure.banks
    regions = loop_regions(loop_info.root)
    entered = set(
        loops_with_boundary_edges(regions, predecessor_blocks, exclude_header=True)
    )
    clobbers, peaks = _loop_pressure(regions, pressure)
    order: dict[Value, int] = {
        value: index
        for index, value in enumerate(
            value
            for block in function.blocks
            for value in (
                *block.arguments,
                *(
                    result
                    for operation in block.operations
                    for result in operation.results
                ),
            )
        )
    }
    chosen: list[tuple[Loop[Block], Value]] = []
    left_out: list[tuple[Loop[Block], Value]] = []
    carried_in: dict[Loop[Block], set[Value]] = {}

    pending = [loop_info.root]
    while pending:
        loop = pending.pop()
        loops = [member for member in loop.members if isinstance(member, Loop)]
        pending.extend(reversed(loops))
        if loop.depth == 0:
            continue
        members = regions[loop]
        header = loop.members[0]
        assert isinstance(header, Block)
        outer = carried_in.get(loop.parent, set()) if loop.parent else set()
        carried_in[loop] = set(outer)
        if loop in entered:
            continue
        entries = [edge for edge in header.ins if edge.source not in members]
        if len(entries) != 1:
            continue
        entry_weight = frequencies.bounded_weight(entries[0].source)
        if frequencies.bounded_weight(header) <= entry_weight:
            continue
        live_through = [
            value
            for value in liveness[header].live_in
            if isinstance(value.type, (RegisterClassResult, FixedRegisterResult))
        ]
        clobbered = clobbers[loop]
        enclosing = (
            regions[loop.parent]
            if loop.parent is not None and loop.parent.depth > 0
            else None
        )
        candidates: list[tuple[float, int, Value]] = []
        for value in live_through:
            if value in outer or is_arbitrary(value):
                continue
            recipe = rematerializable(value)
            if recipe and not rebuild:
                continue
            if (
                recipe
                and enclosing is not None
                and isinstance(value.owner, Operation)
                and value.owner.block not in enclosing
                and is_constant_pool_load(value.owner)
            ):
                continue
            cls = register_class(value)
            if cls is None:
                continue
            if recipe and cls.register_units & clobbered:
                # The allocator keeps loop constants in registers the call
                # does not clobber already. A clone made on the way in got
                # one it does, and was rebuilt on every round
                # (test/x86/regalloc_loops/regalloc_loop_constants.ll).
                # Inline assembly that clobbers only the flags leaves the
                # class alone, as does a call that clobbers only vectors.
                continue
            reads = _reads(value, members)
            if recipe:
                # A read in a fixed register gets a copy or its own clone
                # either way.
                reads = [use for use in reads if not _fixed(use)]
            weight = sum(frequencies.bounded_weight(_read_block(use)) for use in reads)
            if weight > entry_weight:
                candidates.append((-weight, order[value], value))
        candidates.sort()
        for bank in banks:
            through = [value for value in live_through if bank.domain(value.type)]
            peak = peaks[loop][bank.name]
            room = len(bank.registers) - (peak - len(through))
            room -= sum(1 for value in through if value in outer)
            for _, _, value in candidates:
                if not bank.domain(value.type):
                    continue
                if room <= 0:
                    if fold_constant is not None and rematerializable(value):
                        left_out.append((loop, value))
                    continue
                chosen.append((loop, value))
                carried_in[loop].add(value)
                room -= 1

    changed: set[Block] = set()
    by_value: dict[Value, list[Loop[Block]]] = {}
    for loop, value in chosen:
        if rematerializable(value):
            _rebuild(loop, regions[loop], value, rematerialize, changed)
        else:
            by_value.setdefault(value, []).append(loop)
    carried: dict[Value, CarriedValue] = {}
    for value, loops in by_value.items():
        carried.update(_split(value, loops, regions, register_class, stand_in, changed))
    if fold_constant is not None:
        for loop, value in left_out:
            _fold_reads(value, regions[loop], fold_constant, changed)
    return carried, changed


def _fold_reads(
    value: Value,
    members: LoopRegion[Block],
    fold_constant: Callable[[Operation, int, Value], object | None],
    changed: set[Block],
) -> None:
    """Read the constant from memory wherever the target has a memory form."""
    for use in list(value.uses):
        if isinstance(use, OpOperand) and use.value is value:
            block = use.owner.block
            if (
                block in members
                and fold_constant(use.owner, use.number, value) is not None
            ):
                changed.add(block)


def _rebuild(
    loop: Loop[Block],
    members: LoopRegion[Block],
    value: Value,
    rematerialize: Callable[[Operation, Value], Value],
    changed: set[Block],
) -> None:
    """Have the loop read a clone of `value`'s definition made on its way in."""
    header = loop.members[0]
    assert isinstance(header, Block)
    (entry,) = (edge for edge in header.ins if edge.source not in members)
    changed.add(entry.source)
    clone = rematerialize(entry.source.terminator(), value)
    for use in _reads(value, members):
        changed.add(_read_block(use))
        use.set(clone)
    if not value.uses:
        assert isinstance(value.owner, Operation)
        changed.add(value.owner.block)
        invalidate_operation(value.owner)


def _split(
    value: Value,
    loops: list[Loop[Block]],
    regions: dict[Loop[Block], LoopRegion[Block]],
    register_class: Callable[[Value], RegisterClass | None],
    stand_in: Callable[[Value, RegisterClass], RegisterClassResult],
    changed: set[Block],
) -> dict[Value, CarriedValue]:
    """Give `value` a new definition at each loop header and rebuild SSA.

    Every read takes the nearest definition, so after a loop the argument
    carries on where the loop exits, joined with the value by a new argument
    where a path around the loop meets it. The value then dies on the edge
    into the loop rather than living through it next to its own copy.
    """
    cls = register_class(value)
    assert cls is not None
    uses = list(value.uses)
    # Every write comes before the first read. Only the blocks between the
    # definitions and the reads are looked at: a function can have thousands of
    # loops that carry a value each.
    construct = SSAConstruct(sealed=True)
    assert isinstance(value, Value)
    definition = value_block(value)
    assert definition is not INVALID_BLOCK
    ssa_write(ssa_values(construct, definition), 0, value)
    arguments: list[tuple[Loop[Block], Value]] = []
    for loop in loops:
        header = loop.members[0]
        assert isinstance(header, Block)
        changed.add(header)
        argument = header.add_argument(stand_in(value, cls))
        for edge in header.ins:
            assert len(edge.operands) == argument.number
            edge.add_operand()
        ssa_write(ssa_values(construct, header), 0, argument)
        arguments.append((loop, argument))

    def read(block: Block) -> Value:
        return ssa_read(ssa_values(construct, block), 0, stand_in(value, cls))

    for use in uses:
        assert isinstance(use, (OpOperand, BlockEdgeOperand))
        block = _read_block(use)
        replacement = read(block)
        if replacement is not use.value:
            changed.add(block)
        use.set(replacement)
    carried: dict[Value, CarriedValue] = {}
    for loop, argument in arguments:
        assert isinstance(argument.owner, Block)
        members = regions[loop]
        entry: Value | None = None
        for edge in argument.owner.ins:
            incoming = read(edge.source)
            edge.operands[argument.number].set(incoming)
            if incoming is not argument and edge.source not in members:
                entry = incoming
        assert entry is not None
        carried[argument] = CarriedValue(entry, loop)
    # SSA construction shares the supplied type among the arguments it
    # discovers from one read; allocation assigns each its own register.
    for argument in (*carried, *ssa_arguments(construct)):
        argument.type = copy(argument.type)
    return carried
