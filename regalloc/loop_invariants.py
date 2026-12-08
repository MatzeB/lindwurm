"""Carry loop invariants in a register of their own through hot loops.

Run on scheduled MIR right before allocation; the CFG must not change between
this and the allocator's loop and frequency analysis. For each chosen value
read inside a single-entry loop, the header gets a new argument that the entry
edge feeds the value and every back edge the argument itself, and the loop's
reads take the argument instead. The allocator places the argument like any
loop phi, in whatever register it likes, so the value is restored once on the
way in rather than at every read, and not only into the register it was
defined in. The loop's register pressure (analysis/register_pressure.py)
bounds how many values a loop takes. See doc/regalloc.md.
"""

from __future__ import annotations

from collections.abc import Callable
from copy import copy
from dataclasses import dataclass

from analysis.block_frequency import BlockFrequencyInfo
from analysis.register_pressure import RegisterPressure
from graph.loops import Loop, LoopInfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    value_block,
)
from ir.mutate import invalidate_operation
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_predecessors,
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
from regalloc.liveness import compute_liveness


@dataclass(slots=True)
class CarriedValue:
    """A header argument standing in for a value throughout `loop`: `value`
    is what the edge into the loop passes it, holding the same bits."""

    value: Value
    loop: Loop[Block]


def _members(loop: Loop[Block], cache: dict[Loop[Block], set[Block]]) -> set[Block]:
    members = cache.get(loop)
    if members is None:
        members = set()
        for member in loop.members:
            if isinstance(member, Loop):
                members |= _members(member, cache)
            else:
                members.add(member)
        cache[loop] = members
    return members


def _reads(value: Value, members: set[Block]) -> list[OpOperand | BlockEdgeOperand]:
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


def carry_loop_invariants(
    function: MIFunction,
    pressure: RegisterPressure,
    loop_info: LoopInfo[Block],
    frequencies: BlockFrequencyInfo[Block],
    register_class: Callable[[Value], RegisterClass | None],
    stand_in: Callable[[Value, RegisterClass], RegisterClassResult],
    rematerializable: Callable[[Value], bool],
    rematerialize: Callable[[Operation, Value], Value],
    is_constant_pool_load: Callable[[Operation], bool],
    fold_constant: Callable[[Operation, int, Value], object | None] | None = None,
) -> tuple[dict[Value, CarriedValue], bool]:
    """Split chosen invariants at their loop headers. Return the new header
    arguments, and whether the function changed at all.

    Outer loops choose first, nearest the entry. A loop's room for invariants
    is its bank capacity less the pressure of what it computes itself: its
    peak less the values live through it, all of which are live at every
    point in it. Invariants an enclosing loop carries already take their share.
    The rest goes to the invariants the loop reads most often, as long as that
    beats restoring them at their reads. `pressure` is that of the function
    as it is (`compute_register_pressure()`). `register_class` says where a
    copy of a value may live, None for nowhere, and `stand_in` the type of
    a header argument for it there.

    A value the allocator rebuilds from its definition, carried only through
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
    if dispatch_block(function) is not None:
        # A stand-in could flow along an abnormal edge into a block entered
        # with every register clobbered (doc/returns_twice.md).
        return {}, False
    banks = pressure.banks
    liveness = compute_liveness(set(), function)
    cache: dict[Loop[Block], set[Block]] = {}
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
        members = _members(loop, cache)
        header = loop.members[0]
        assert isinstance(header, Block)
        entries = [
            edge
            for member in members
            for edge in member.ins
            if edge.source not in members
        ]
        outer = carried_in.get(loop.parent, set()) if loop.parent else set()
        carried_in[loop] = set(outer)
        if len(entries) != 1 or entries[0].dest is not header:
            continue
        entry_weight = frequencies.bounded_weight(entries[0].source)
        if frequencies.bounded_weight(header) <= entry_weight:
            continue
        live_through = [
            value
            for value in liveness[header].live_in
            if isinstance(value.type, (RegisterClassResult, FixedRegisterResult))
        ]
        clobbered = 0
        for block in members:
            for operation in block.operations:
                if operation.has_trait(MI_CLOBBERS):
                    clobbered |= clobbered_register_units(operation)
        enclosing = (
            _members(loop.parent, cache)
            if loop.parent is not None and loop.parent.depth > 0
            else None
        )
        candidates: list[tuple[float, int, Value]] = []
        for value in live_through:
            if value in outer or is_arbitrary(value):
                continue
            recipe = rematerializable(value)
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
            peak = max(pressure.blocks[block][bank.name].count for block in members)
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

    by_value: dict[Value, list[Loop[Block]]] = {}
    for loop, value in chosen:
        if rematerializable(value):
            _rebuild(loop, value, rematerialize)
        else:
            by_value.setdefault(value, []).append(loop)
    carried: dict[Value, CarriedValue] = {}
    for value, loops in by_value.items():
        carried.update(_split(function, value, loops, register_class, stand_in))
    folded = False
    if fold_constant is not None:
        for loop, value in left_out:
            folded |= _fold_reads(value, _members(loop, cache), fold_constant)
    return carried, bool(chosen) or folded


def _fold_reads(
    value: Value,
    members: set[Block],
    fold_constant: Callable[[Operation, int, Value], object | None],
) -> bool:
    """Read `value` from memory in each instruction of `members` that reads
    it and has a memory form for it; whether any did."""
    folded = False
    for use in list(value.uses):
        if (
            isinstance(use, OpOperand)
            and use.owner.block in members
            and use.value is value
            and fold_constant(use.owner, use.number, value) is not None
        ):
            folded = True
    return folded


def _rebuild(
    loop: Loop[Block],
    value: Value,
    rematerialize: Callable[[Operation, Value], Value],
) -> None:
    """Have the loop read a clone of `value`'s definition made on its way in."""
    members = _members(loop, {})
    (entry,) = (
        edge for member in members for edge in member.ins if edge.source not in members
    )
    clone = rematerialize(entry.source.terminator(), value)
    for use in _reads(value, members):
        use.set(clone)
    if not value.uses:
        assert isinstance(value.owner, Operation)
        invalidate_operation(value.owner)


def _split(
    function: MIFunction,
    value: Value,
    loops: list[Loop[Block]],
    register_class: Callable[[Value], RegisterClass | None],
    stand_in: Callable[[Value, RegisterClass], RegisterClassResult],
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
    old_arguments = {block: len(block.arguments) for block in function.blocks}
    construct = SSAConstruct()
    assert isinstance(value, Value)
    definition = value_block(value)
    assert definition is not INVALID_BLOCK
    ssa_write(ssa_values(construct, definition), 0, value)
    arguments: list[tuple[Loop[Block], Value]] = []
    for loop in loops:
        header = loop.members[0]
        assert isinstance(header, Block)
        argument = header.add_argument(stand_in(value, cls))
        for edge in header.ins:
            assert len(edge.operands) == argument.number
            edge.add_operand()
        ssa_write(ssa_values(construct, header), 0, argument)
        arguments.append((loop, argument))
    for block in function.blocks:
        ssa_seal_predecessors(ssa_values(construct, block))

    def read(block: Block) -> Value:
        return ssa_read(ssa_values(construct, block), 0, stand_in(value, cls))

    for use in uses:
        assert isinstance(use, (OpOperand, BlockEdgeOperand))
        use.set(read(_read_block(use)))
    carried: dict[Value, CarriedValue] = {}
    for loop, argument in arguments:
        assert isinstance(argument.owner, Block)
        members = _members(loop, {})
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
    for block, count in old_arguments.items():
        for argument in block.arguments[count:]:
            argument.type = copy(argument.type)
    return carried
