"""Edge reconciliation: the moves, stores, restores and recreations that take
each value from where its edge's source leaves it to where the destination
expects it (`reconcile_edge()`, `_reconcile_from()`), placed in front of the
source's terminator, also in front of a shared branch, where what another
successor would see is refused (`_check_shared_branch_store()`).

Requires the entry and exit states of both ends of every edge, so it runs
after the walk over the blocks, and after
`_keep_unused_loop_values_in_memory()` (regalloc/post.py) has settled what
loops keep. A store it leaves to a slot's deferred placement is only
recorded (`RegAllocContext.displaced_edges`), so deferred spill placement
(regalloc/deferred_spills.py) runs after it."""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    OpOperand,
    Value,
)
from mir.arbitrary import is_arbitrary
from mir.mifunction import (
    get_value_name,
)
from mir.mioperation import (
    FixedRegisterResult,
    MIOperationName,
    RegisterClassResult,
    WriteRegister,
)
from mir.mistack import StackObject
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
)

from .context import (
    AllocState,
    RegAllocContext,
    SpillPoint,
    Transfer,
    _block_arguments,
    _clobbered,
    _edge_operand_values,
    _is_rematerializable,
    _origin,
    _SuccessorReads,
    _tracked,
    get_register,
)
from .state import (
    _stack_object,
    duplicate_value,
)

DEBUG = False


def _check_shared_branch_store(
    ctx: RegAllocContext,
    block: Block,
    stored: Value,
    slot_value: Value,
    edge: BlockEdge | None,
) -> None:
    """Refuse a store in front of the shared branch of `block` that another
    successor would find in a slot it reads.

    `stored` goes into the slot of `slot_value`; `edge` is the edge the store
    belongs to, None for a deferred spill, which every successor sees. Slots
    are compared by spill leader, values by origin; a successor's block
    argument expects the value its edge passes. Splitting edges before
    allocation would be the answer (doc/regalloc.md, "Edge reconciliation"):
    allocation no longer makes a block of its own for an edge.
    """
    leader = ctx.spill_leader.get(slot_value, slot_value)
    origin = _origin(ctx, stored)
    for out in block.outs:
        if out is edge:
            continue
        state = ctx.entry_states.get(out.dest)
        if state is None:
            continue
        expected: dict[Value, Value] | None = None
        for value in state.in_memory:
            if ctx.spill_leader.get(value, value) is not leader:
                continue
            if expected is None:
                expected = {t.target: t.source for t in _edge_transfers(ctx, out)}
            wanted = expected.get(value, value)
            if _origin(ctx, wanted) is not origin:
                raise AssertionError(
                    f"{get_value_name(block)}: storing "
                    f"{get_value_name(origin)} into the slot of "
                    f"{get_value_name(leader)} in front of the shared branch "
                    f"overwrites {get_value_name(_origin(ctx, wanted))}, which "
                    f"{get_value_name(out.dest)} reads from it; the edge needs "
                    "a block of its own, split before allocation "
                    '(doc/regalloc.md, "Edge reconciliation")'
                )


def _emit_store(
    ctx: RegAllocContext,
    at: Operation,
    value: Value,
    target: Value,
    shared_edge: BlockEdge | None = None,
    origin: Value | None = None,
) -> None:
    """Store `value`'s register into `target`'s slot, creating it if needed.

    Unlike an eviction this store cannot move: it belongs to one edge, and the
    loads that read it may sit on that same edge. `shared_edge` is the edge
    when its source has other successors, which must not see the store;
    `origin` the value stored when `value` is a reload of it.
    """
    if shared_edge is not None:
        _check_shared_branch_store(
            ctx, shared_edge.source, origin or value, target, shared_edge
        )
    ctx.spill(at, value, _stack_object(ctx, target))


def _emit_restore(
    ctx: RegAllocContext, at: Operation, source: Value, register: Register
) -> Value:
    """Restore `source` into `register` from its slot or defining recipe."""
    if _is_rematerializable(source):
        reloaded = ctx.rematerialize(at, source)
    else:
        stack_object = ctx.spill_infos[source]
        reloaded = ctx.reload(at, stack_object)
    _set_register(ctx, reloaded, register)
    return reloaded


def _on_cycle(
    moves: dict[Register, Transfer],
    holder: Callable[[Value], Register | None],
    start: Register,
) -> bool:
    """Whether the move into `start` waits on a chain of moves that comes
    back to the register it reads: each move waits on the one that reads
    its target."""
    source = holder(moves[start].source)
    readers = {holder(transfer.source): target for target, transfer in moves.items()}
    register: Register | None = start
    for _ in range(len(moves)):
        register = readers.get(register)
        if register is None:
            return False
        if register is source:
            return True
    return False


def _set_register(ctx: RegAllocContext, value: Value, register: Register) -> None:
    """Give a value the edge code made the register it is in.

    A value recreated for an edge starts in the class of the one it stands
    for, which that one's readers may have narrowed: x86's store of a high
    byte takes no address in R8 to R15. They do not read the new value, whose
    register is the block argument's, so it may be in any register its
    instruction writes, in another encoding too (`wider_result`)."""
    value_type = value.type
    assert isinstance(value_type, RegisterClassResult)
    if register not in value_type.register_class:
        value_type.register_class = ctx.wider_result(value) or _written_class(value)
    assert register in value_type.register_class
    value_type._register = register


def _written_class(value: Value) -> RegisterClass:
    """The register class the opcode defining `value` declares for it."""
    operation = value.owner
    assert isinstance(operation, Operation)
    name = operation.name
    assert isinstance(name, MIOperationName)
    for spec in name.operands_results:
        if isinstance(spec, WriteRegister) and spec.result_index == value.number:
            assert isinstance(spec.constraint, RegisterClass)
            return spec.constraint
    raise AssertionError(f"{name} declares no register for result {value.number}")


def _emit_move(
    ctx: RegAllocContext, at: Operation, value: Value, register: Register
) -> Value:
    """Copy `value` into `register` as a new value."""
    copy = duplicate_value(ctx, at, value)
    _set_register(ctx, copy, register)
    return copy


def reconcile_edge(
    ctx: RegAllocContext,
    source: AllocState,
    target: AllocState,
    transfers: list[Transfer],
    at: Operation,
    reserved: set[Register] = frozenset(),  # ty: ignore[invalid-parameter-default]
    shared_edge: BlockEdge | None = None,
) -> None:
    """Emit the moves that turn `source` into `target` along one edge.

    Everything goes in front of `at`, the source block's terminator, also
    when it is a shared branch: `shared_edge` is then the edge, whose stores
    no other successor may find (`_check_shared_branch_store()`). `reserved`
    names registers
    still read by the terminator or needed by another successor. Their aliases
    may not be borrowed either (e.g. RAX while a tail call needs AL).

    Registers and slots both participate in a parallel copy. Order stack
    writes after all pending reads of their old contents, including final
    register loads. Break a slot dependency cycle with an edge-local temporary,
    or an early load when its destination register is free. Stack copies finish
    before the register permutation; final loads use the preserved sources.
    Scratch-register evictions use private slots whenever the value's ordinary
    slot may be overwritten by this edge, never a coalesced destination slot.
    """
    stores: list[Transfer] = []
    memory_moves: list[Transfer] = []
    loads: list[tuple[Transfer, Register]] = []
    moves: dict[Register, Transfer] = {}
    # Values that are already in the register the target wants them in. Nothing
    # has to be emitted for them, but their registers are in use all the same.
    in_place: dict[Register, Transfer] = {}
    reserved_units = 0
    for register in reserved:
        reserved_units |= register.register_units
    # Copies made to break a cycle, and the registers they are in.
    copied: dict[Value, Register] = {}
    # Registers moves have filled already, which no scratch use may touch.
    arrived_units = 0

    def holder(value: Value) -> Register | None:
        return copied.get(value) or source.register.get(value)

    def transfer_memory(transfer: Transfer, source_register: Register | None) -> None:
        """Satisfy the destination's stack copy independently of its register.

        A join can inherit both copies from one predecessor even when another
        has only the register. Subsequent eviction may rely on the stack copy,
        so matching registers alone is not sufficient to reconcile that edge.
        """
        if transfer.source in source.in_memory and ctx.spill_leader.get(
            transfer.source, transfer.source
        ) is ctx.spill_leader.get(transfer.target, transfer.target):
            # Record the target alias for later reloads without allocating
            # slots for unrelated transfers while merely inspecting them.
            _stack_object(ctx, transfer.target)
            return
        if transfer.source is transfer.target and (
            transfer.source in source.in_memory
            or transfer.source in ctx.displaced
            or _is_rematerializable(transfer.source)
        ):
            # The same slot is already filled -- by this point, or from the
            # definition for a value some boundary displaced -- or the
            # successor can recreate the same SSA value whenever it needs it.
            if (
                transfer.source in ctx.displaced
                and source_register is not None
                and transfer.source not in source.in_memory
                and not _is_rematerializable(transfer.source)
            ):
                # The edge first needs a valid stack copy here, whether or
                # not it keeps the register: deferred placement may store it
                # ahead of whatever register moves this edge still emits.
                operations = at.block.operations
                index = operations.index(at)
                ctx.displaced_edges.setdefault(transfer.source, []).append(
                    SpillPoint(
                        at.block,
                        operations[index - 1] if index else None,
                        source.representative(transfer.source),
                    )
                )
            return
        if (
            source_register is not None
            and transfer.source not in ctx.filled_on_entry
            and not _is_rematerializable(transfer.source)
            and ctx.spill_leader.get(transfer.source, transfer.source)
            is ctx.spill_leader.get(transfer.target, transfer.target)
        ):
            # The value's own slot, which it may share with the argument it
            # is passed to, and which another path may fill: an eviction
            # there, whose store deferred placement has yet to put. A store
            # that dominates this edge serves it as well, since nothing else
            # is stored into the slot while the value lives. So the edge is
            # one more place the slot is needed by, as for a value a boundary
            # displaced, rather than the place of a store of its own.
            _stack_object(ctx, transfer.target)
            _stack_object(ctx, transfer.source)
            ctx.displaced.add(transfer.source)
            operations = at.block.operations
            index = operations.index(at)
            ctx.displaced_edges.setdefault(transfer.source, []).append(
                SpillPoint(
                    at.block,
                    operations[index - 1] if index else None,
                    source.representative(transfer.source),
                )
            )
            return
        if source_register is not None:
            stores.append(transfer)
        else:
            memory_moves.append(transfer)

    for transfer in transfers:
        source_register = source.register.get(transfer.source)
        target_register = target.register.get(transfer.target)
        transfer_source = transfer.source
        if transfer_source.owner is at:
            # Defined by the terminator itself, after all edge moves execute.
            # The registers must already agree; nothing emitted in front of the
            # terminator can fix a mismatch.
            assert source_register is target_register and target_register is not None
            if transfer.operand is not None:
                transfer.operand.set(source.representative(transfer.source))
            continue
        if target_register is None or transfer.target in target.in_memory:
            transfer_memory(transfer, source_register)
        if target_register is None:
            continue
        if source_register is target_register:
            # Matching registers still need the actual incoming SSA definition.
            if transfer.operand is not None:
                transfer.operand.set(source.representative(transfer.source))
            in_place[target_register] = transfer
            continue
        if _clobbered(reserved_units, target_register):
            # Python's -O must not turn this into wrong code.
            raise AssertionError(
                f"{get_value_name(at.block)}: ${target_register.name} is "
                "reserved at the terminator (read by it or by another "
                "successor); the edge needs a block of its own, split before "
                'allocation (doc/regalloc.md, "Edge reconciliation")'
            )
        if source_register is None:
            loads.append((transfer, target_register))
        else:
            assert target_register not in moves, "two values into one register"
            moves[target_register] = transfer

    # A recipe on a cycle of register moves would go through a scratch
    # register; recreated after the moves instead, it breaks the cycle for
    # the same one instruction a copy costs. With `edge_recipes` every short
    # recipe is recreated where the edge needs it, so that the definition
    # the copy read need not stay live up to the edge. They go in front of
    # the other loads, right behind the moves: edges whose only difference
    # is such a recipe then end in the same code and share its tail.
    recreated: list[tuple[Transfer, Register]] = []
    for target_register, transfer in list(moves.items()):
        if (
            _is_rematerializable(transfer.source)
            and not ctx.long_recreation(transfer.source)
            and (ctx.edge_recipes or _on_cycle(moves, holder, target_register))
        ):
            del moves[target_register]
            recreated.append((transfer, target_register))
    loads[:0] = recreated

    # These are physical storage identities, not phi/value identities: distinct
    # values can share a slot, and loop arguments overwrite their old instance.
    written_slots = {_stack_object(ctx, t.target) for t in (*stores, *memory_moves)}
    saved_slots: dict[StackObject, StackObject] = {}
    parked: dict[Value, StackObject] = {}

    def read_slot(value: Value) -> StackObject | None:
        if _is_rematerializable(value):
            return None
        slot = parked.get(value) or ctx.spill_infos[value]
        return saved_slots.get(slot, slot)

    def restore(value: Value, register: Register) -> Value:
        slot = read_slot(value)
        if slot is None:
            return _emit_restore(ctx, at, value, register)
        loaded = ctx.reload(at, slot)
        _set_register(ctx, loaded, register)
        return loaded

    def finish_load(transfer: Transfer, register: Register) -> None:
        loaded = restore(transfer.source, register)
        if transfer.operand is not None:
            transfer.operand.set(loaded)

    def park(value: Value) -> None:
        """Preserve a register source without overwriting another edge value."""
        if value in parked or _is_rematerializable(value):
            return
        if value in source.in_memory and ctx.spill_infos[value] not in written_slots:
            parked[value] = ctx.spill_infos[value]
            return
        # A private slot also avoids corrupting an already completed stack
        # destination when a later register cycle needs to park a source.
        slot = ctx.make_spill_slot(value)
        ctx.spill(at, source.representative(value), slot)
        parked[value] = slot

    def blocked_registers() -> RegisterUnits:
        """Registers that may not be overwritten right now.

        What another successor still needs, what is already sitting where the
        target wants it, and what a pending move has yet to read.
        """
        blocked = reserved_units | arrived_units
        for transfer in stores:
            register = holder(transfer.source)
            assert register is not None
            blocked |= register.register_units
        for register in in_place:
            blocked |= register.register_units
        for transfer in moves.values():
            register = holder(transfer.source)
            if register is not None:
                blocked |= register.register_units
        return blocked

    def swap_into(target_register: Register) -> bool:
        nonlocal arrived_units
        """Swap the value bound for `target_register` with the one in it, which
        another pending move reads, if the target can swap the two."""
        transfer = moves[target_register]
        source_register = holder(transfer.source)
        occupant = next(
            (
                (register, other)
                for register, other in moves.items()
                if holder(other.source) is target_register
            ),
            None,
        )
        if source_register is None or occupant is None:
            return False
        swapped = ctx.swap(
            at,
            source.representative(transfer.source),
            source.representative(occupant[1].source),
        )
        if swapped is None:
            return False
        arrived, displaced = swapped
        _set_register(ctx, arrived, target_register)
        _set_register(ctx, displaced, source_register)
        del moves[target_register]
        arrived_units |= target_register.register_units
        if transfer.operand is not None:
            transfer.operand.set(arrived)
        other_register, other = occupant
        if other_register is source_register:
            # A cycle of two: the occupant has arrived as well.
            del moves[other_register]
            arrived_units |= other_register.register_units
            if other.operand is not None:
                other.operand.set(displaced)
            return True
        # The occupant now waits in the register this one left.
        copied[displaced] = source_register
        moves[other_register] = Transfer(displaced, other.target, other.operand)
        return True

    def cycle_register(transfer: Transfer) -> Register | None:
        """A register to take one value of a cycle out of the way: one that
        no pending register move writes either. Final loads run after the
        permutation, so their destinations can be borrowed until then."""
        # The search covers the class a copy of the source may use, not the
        # target's: an edge into a narrower class finds a register outside
        # it as well, and takes three copies rather than a target swap.
        # A fixed target, such as a returned value, can wait in any register
        # a copy of its source may use, where parking it would store it:
        # a value already in its slot, or one recreated, costs one restore
        # after the moves, a register two copies.
        if not isinstance(transfer.target.type, RegisterClassResult) and (
            _is_rematerializable(transfer.source)
            or (
                transfer.source in source.in_memory
                and ctx.spill_infos[transfer.source] not in written_slots
            )
        ):
            return None
        busy = blocked_registers() | arrived_units
        for register in moves:
            busy |= register.register_units
        for register in scratch_class(transfer):
            if not _clobbered(ctx.unallocatable_units | busy, register):
                return register
        return None

    def via_memory(target_register: Register) -> None:
        """Free a register source, then restore its transfer after the moves."""
        transfer = moves.pop(target_register, None) or in_place.pop(target_register)
        park(transfer.source)
        loads.append((transfer, target_register))

    def scratch_class(transfer: Transfer) -> RegisterClass:
        value_type = transfer.source.type
        # A fixed argument can pass through any register a copy may use.
        register_class = (
            value_type.register_class
            if isinstance(value_type, RegisterClassResult)
            else ctx.copy_register_class(transfer.source)
        )
        assert register_class is not None
        return register_class

    def can_load_early(transfer: Transfer, register: Register) -> bool:
        # Do not occupy the last scratch register in a bank while stack copies
        # or other endangered loads may still need it. Ordinary sources can be
        # parked, but an early arrival must remain at its final register.
        busy = ctx.unallocatable_units | reserved_units | arrived_units
        busy |= register.register_units
        remaining = [
            *memory_moves,
            *(
                t
                for t, _ in loads
                if t is not transfer and read_slot(t.source) in written_slots
            ),
        ]
        return all(
            any(not _clobbered(busy, r) for r in scratch_class(t)) for t in remaining
        )

    def scratch_register(transfer: Transfer) -> Register:
        """A register free to clobber, for a value that has to pass through one."""
        register_class = scratch_class(transfer)
        while True:
            blocked = blocked_registers()
            for register in register_class:
                if _clobbered(ctx.unallocatable_units, register):
                    continue
                if not _clobbered(blocked, register):
                    return register
            # Save a source in this bank. Stores are still pending here, so
            # they too can keep a register busy and may need a memory source.
            usable_units = 0
            for register in register_class:
                if not _clobbered(ctx.unallocatable_units | reserved_units, register):
                    usable_units |= register.register_units
            victim = next(
                (
                    register
                    for register, candidate in (*moves.items(), *in_place.items())
                    if (occupied := holder(candidate.source)) is not None
                    and _clobbered(usable_units, occupied)
                ),
                None,
            )
            if victim is not None:
                via_memory(victim)
                continue
            store_index = next(
                (
                    index
                    for index, candidate in enumerate(stores)
                    if (occupied := holder(candidate.source)) is not None
                    and _clobbered(usable_units, occupied)
                ),
                None,
            )
            assert store_index is not None, "no register to move memory through"
            candidate = stores.pop(store_index)
            park(candidate.source)
            memory_moves.append(candidate)

    while stores or memory_moves:
        reads = {
            slot
            for t in (*memory_moves, *(t for t, _ in loads))
            if (slot := read_slot(t.source)) is not None
        }
        ready_store = next(
            (
                i
                for i, t in enumerate(stores)
                if _stack_object(ctx, t.target) not in reads
            ),
            None,
        )
        if ready_store is not None:
            transfer = stores.pop(ready_store)
            _emit_store(
                ctx,
                at,
                source.representative(transfer.source),
                transfer.target,
                shared_edge,
                transfer.source,
            )
            continue
        ready_memory = next(
            (
                i
                for i, t in enumerate(memory_moves)
                if _stack_object(ctx, t.target) not in reads
                or _stack_object(ctx, t.target) is read_slot(t.source)
            ),
            None,
        )
        if ready_memory is not None:
            transfer = memory_moves.pop(ready_memory)
            slot = _stack_object(ctx, transfer.target)
            if slot is read_slot(transfer.source):
                continue
            if shared_edge is not None:
                _check_shared_branch_store(
                    ctx,
                    shared_edge.source,
                    transfer.source,
                    transfer.target,
                    shared_edge,
                )
            if _is_rematerializable(transfer.source) and ctx.spill_constant(
                at, transfer.source, slot
            ):
                continue
            scratch = scratch_register(transfer)
            loaded = restore(transfer.source, scratch)
            ctx.spill(at, loaded, slot)
            continue
        # A final load may be the last reader blocking a stack write. Loading
        # early costs nothing extra if its register is no longer a source.
        blocked = blocked_registers()
        early = next(
            (
                i
                for i, (t, register) in enumerate(loads)
                if read_slot(t.source) in written_slots
                and not _clobbered(blocked, register)
                and can_load_early(t, register)
            ),
            None,
        )
        if early is not None:
            transfer, register = loads.pop(early)
            finish_load(transfer, register)
            arrived_units |= register.register_units
            continue
        # Slot cycles, or a load whose register still feeds a pending store:
        # preserve one old slot and redirect every remaining read of it.
        destinations = {_stack_object(ctx, t.target) for t in (*stores, *memory_moves)}
        transfer = next(
            t
            for t in (*memory_moves, *(t for t, _ in loads))
            if read_slot(t.source) in destinations
        )
        slot = read_slot(transfer.source)
        assert slot is not None
        scratch = scratch_register(transfer)
        loaded = ctx.reload(at, slot)
        _set_register(ctx, loaded, scratch)
        temporary = ctx.make_spill_slot(transfer.source)
        ctx.spill(at, loaded, temporary)
        saved_slots[slot] = temporary

    while moves:
        blocked = blocked_registers()
        ready = [register for register in moves if not _clobbered(blocked, register)]
        if not ready:
            # Prefer ordinary copies through a free register. A target swap
            # can decode to several dependent micro-operations (x86 XCHG),
            # whereas register copies may be eliminated by register renaming.
            # A fixed target, such as a returned value, keeps the swap where
            # the target has one: a free register for it costs three copies.
            target_register = next(iter(moves))
            transfer = moves[target_register]
            if not isinstance(transfer.target.type, RegisterClassResult) and swap_into(
                target_register
            ):
                continue
            scratch = cycle_register(transfer)
            if scratch is not None:
                copy = _emit_move(
                    ctx, at, source.representative(transfer.source), scratch
                )
                copied[copy] = scratch
                moves[target_register] = Transfer(
                    copy, transfer.target, transfer.operand
                )
                continue
            if swap_into(target_register):
                continue
            via_memory(target_register)
            continue
        for target_register in ready:
            transfer = moves.pop(target_register)
            moved = _emit_move(
                ctx, at, source.representative(transfer.source), target_register
            )
            arrived_units |= target_register.register_units
            if transfer.operand is not None:
                transfer.operand.set(moved)

    for transfer, target_register in loads:
        finish_load(transfer, target_register)


def _edge_transfers(ctx: RegAllocContext, edge: BlockEdge) -> list[Transfer]:
    """Everything that has to arrive at `edge.dest` through `edge`.

    Values living straight through transfer to themselves; a block argument is a
    rename, from the operand feeding it on this edge. Arguments that were
    demoted to memory kept their transfer when the operand was removed.
    """
    block = edge.dest
    transfers = list(ctx.pending_transfers.get(edge, ()))
    for value in ctx.liveness[block].live_in:
        if _tracked(ctx, value):
            parameter = ctx.boundary_parameters.get(block, {}).get(value)
            operand = edge.operands[parameter.number] if parameter is not None else None
            transfers.append(Transfer(value, value, operand))
    for argument in _block_arguments(ctx, block):
        operand = edge.operands[argument.number]
        operand_value = operand.value
        assert isinstance(operand_value, Value)
        if is_arbitrary(operand_value):
            # Any bits will do: the argument keeps what its register holds.
            continue
        transfers.append(Transfer(operand_value, argument, operand))
    return transfers


def _reserved_registers(ctx: RegAllocContext, edge: BlockEdge) -> set[Register]:
    """Registers at the end of `edge.source` that `edge` may not touch.

    Edge moves run before the terminator, so its direct inputs (including tail
    call arguments) must survive. A branch with two successors also has to
    keep the other successor's values intact.
    """
    predecessor = edge.source
    terminator = predecessor.terminator()
    # A read of an ARBITRARY value takes any bits, those of an edge move too.
    direct = {
        get_register(operand.value)
        for operand in terminator.operands
        if isinstance(operand, OpOperand)
        and isinstance(operand.value.type, (FixedRegisterResult, RegisterClassResult))
        and not is_arbitrary(operand.value)
    }
    if len(predecessor.outs) <= 1:
        return direct
    exit_state = ctx.exit_states.get(predecessor)
    if exit_state is None:
        return direct
    reads = ctx.successor_reads.get(predecessor)
    if reads is None:
        reads = ctx.successor_reads[predecessor] = _SuccessorReads()
        for outgoing in predecessor.outs:
            reads.adjust_edge(ctx, outgoing, 1)
    live = ctx.liveness[edge.dest].live_in
    operands = _edge_operand_values(edge)
    return direct | {
        register
        for value, register in exit_state.register.items()
        if reads.counts.get(value, 0) > (value in live or value in operands)
    }


def _reconcile_from(ctx: RegAllocContext, edge: BlockEdge) -> None:
    """Emit the code for `edge` before its source terminator."""
    predecessor, block = edge.source, edge.dest
    if DEBUG:
        print(f"Reconcile {get_value_name(predecessor)} -> {get_value_name(block)}")
    source = ctx.exit_states[predecessor]
    reserved = _reserved_registers(ctx, edge)
    reads = ctx.successor_reads.get(predecessor)
    operands = _edge_operand_values(edge) if reads is not None else set()
    reconcile_edge(
        ctx,
        source,
        ctx.entry_states[block],
        _edge_transfers(ctx, edge),
        predecessor.terminator(),
        reserved,
        edge if len(predecessor.outs) > 1 else None,
    )
    if reads is not None:
        # Reconciliation mutates only the operands of this edge. The cached
        # live-ins are fixed throughout reconciliation.
        reads.update_operands(
            ctx.liveness[block].live_in, operands, _edge_operand_values(edge)
        )

    # Transfers execute before the shared branch, so a live-through restore
    # for one successor is also available to its siblings. Reuse that SSA
    # definition instead of defining the same register twice before the branch.
    # _reserved_registers() then protects it while reconciling later edges.
    if len(predecessor.outs) > 1:
        for value, parameter in ctx.boundary_parameters.get(block, {}).items():
            register = ctx.entry_states[block].register.get(value)
            if register is not None and value not in source.register:
                source.register[value] = register
                source.current[value] = edge.operands[parameter.number].value
