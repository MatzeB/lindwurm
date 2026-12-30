"""One operation: its last uses (`_compute_last_uses()`), the register a
result wants (`_desire()`), fixed and tied operands (`_pin_fixed_and_tied()`),
the other operands (`_resolve_operands()`), the results
(`_assign_results()`) and the fold of a reload into its reader
(`_fold_reload()`), together in `_allocate_operation()`. Also the
registers a join or a loop header is expected to hold its arguments in,
which a definition in front of it reads (`_join_register_conflicts()`,
`_allocated_header_preferences()`, `_arrivals()`).

Requires scheduled MIR and a `RegAllocState` seeded from the block's entry
state (regalloc/entry.py), with the loop costs and the call reloads
prepared. Operations are allocated in block order; what an operation
leaves in memory or in other registers is reconciled on the edges later
(regalloc/reconcile.py)."""

from __future__ import annotations

import math
from collections.abc import Iterable
from typing import cast

from graph.loops import LoopRegion
from ir.ir import (
    INVALID_VALUE,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
)
from mir.arbitrary import ARBITRARY, is_arbitrary
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ClobberProperties,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    OperandConstraintType,
    RegisterClassOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from mir.mistate import StateType, type_state
from mir.registers import (
    Register,
    RegisterClass,
    RegisterUnits,
)
from mir.traits import UNSCHEDULED

from .calls import (
    _avoid_units,
    _displace_register,
    _maybe_free_unused_value,
    _spill_across_call,
    _try_preserve,
)
from .class_constraints import subclass_of
from .context import (
    CommutationInfo,
    RegAllocContext,
    RegAllocState,
    _available,
    _clobbered,
    _is_back_edge,
    _is_rematerializable,
    _iter_bits,
    _next_use_distance,
    _origin,
    get_register,
)
from .costs import (
    _edge_weight,
    _weight,
)
from .flow import (
    Hint,
)
from .liveness import (
    LiveValues,
    ValueSet,
)
from .state import (
    _assign_register,
    _available_from_class,
    _copy_value,
    _doomed,
    _free_register,
    _narrower,
    _read_copy_whole,
    _register_occupant,
    _register_occupants,
    _restore_value,
    _spill_value,
    _take_register,
)

DEBUG = False


def _reload_class(
    ctx: RegAllocContext, original: Value, register_class: RegisterClass
) -> RegisterClass:
    """Where an operand of `register_class` reloads `original`: in the
    value's own class where that is smaller, so that a later operand asking
    for the smaller class finds it there."""
    home = ctx.copy_register_class(original)
    if (
        home is not None
        and home is not register_class
        and subclass_of(home, register_class)
    ):
        return home
    return register_class


def _copy_into_class(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    operand: OpOperand,
    value: Value,
    register: Register,
    register_class: RegisterClass,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    dying: list[tuple[Value, Register]],
) -> tuple[Value, Register]:
    """Copy `value` from `register`, outside the class an operand asks
    for, into a register inside it, in front of the operation. Narrowing
    keeps values in the classes their operands need; a value restored into
    a fixed register, or one of a class two operands ask differently of,
    arrives elsewhere. The copy lives for this operand only.

    At the operand's last use the value dies at another operand that reads
    it (_hand_over_last_use()); if only earlier ones do, which pass 2 has
    placed, its register goes into `dying`, to be freed once every operand
    is."""
    target = _take_register(state, register_class, operation, pinned)
    copy = _copy_value(state, value, operation, register_class)
    if operand in last_uses:
        _hand_over_last_use(
            state,
            operand,
            _other_readers(state.ctx, operands, operand, value),
            value,
            register,
            last_uses,
            dying,
        )
    operand.set(copy)
    _read_copy_whole(operand, copy)
    _assign_register(state, copy, target)
    pinned.add(copy)
    last_uses.add(operand)
    return copy, target


def _other_readers(
    ctx: RegAllocContext, operands: list[OpOperand], operand: OpOperand, value: Value
) -> list[OpOperand]:
    """The operands other than `operand` that read `value`, in operand
    order. By origin: an operand not visited yet may still name the value as
    it was before a reload or a rename."""
    origin = _origin(ctx, value)
    return [
        other
        for other in operands
        if other is not operand
        and other.value is not INVALID_VALUE
        and other.value.type is not type_state
        and _origin(ctx, other.value) is origin
    ]


def _hand_over_last_use(
    state: RegAllocState,
    operand: OpOperand,
    others: list[OpOperand],
    value: Value,
    register: Register,
    last_uses: set[OpOperand],
    dying: list[tuple[Value, Register]] | None,
) -> None:
    """`operand`, the last use of `value` in `register`, now reads a copy or
    a restore: the value dies at the instruction, through the last of
    `others` (the other operands that read it, in operand order), or here.

    With `dying`, as in pass 2, the marker goes only to an operand after
    `operand`; one before it has been placed already, so the register goes
    into `dying` instead, to be freed once every operand is. Without, as in
    pass 1, which every operand passes through again, any other reader
    takes it."""
    if others and (dying is None or others[-1].number > operand.number):
        last_uses.add(others[-1])
    elif others:
        assert dying is not None
        dying.append((value, register))
    else:
        _free_register(state, value, register, " (last use)")


def _compute_last_uses(
    block: Block, live_outs: LiveValues
) -> tuple[set[OpOperand], dict[Value, Operation]]:
    """Last uses of values that die here, and the last local read of each value.

    Of several operands of one operation reading the same value, the rightmost
    is marked, unless one of them is tied to a result that is not early
    clobber: then that one is, so the result may take the value's register
    over, as `x * x + c` does with its multiplicand. The operation reads all
    its operands before writing the result, so the others still see the value
    (_resolve_operands()).
    """
    seen: ValueSet = set(live_outs)
    last_uses: set[OpOperand] = set()
    last_local: dict[Value, Operation] = {}
    for operation in reversed(block.operations):
        dying: dict[Value, OpOperand] = {}
        repeated = False
        for operand in reversed(operation.operands):
            value = operand.value
            if isinstance(value, Value):
                last_local.setdefault(value, operation)
            if value in dying:
                repeated = True
            elif value not in seen and isinstance(value, Value):
                seen.add(value)
                dying[value] = operand
        if repeated:
            _prefer_tied_last_uses(operation, dying)
        last_uses.update(dying.values())
    return last_uses, last_local


def _prefer_tied_last_uses(operation: Operation, dying: dict[Value, OpOperand]) -> None:
    """Move each marker in `dying` to a tied operand reading the same value."""
    results = operation.results
    operands = operation.operands
    for index, constraint in enumerate(operand_constraints(operation)):
        if not isinstance(constraint, RegisterClassOperand):
            continue
        tied_to = constraint.tied_to
        if tied_to is None:
            continue
        operand = operands[index]
        marked = dying.get(operand.value)
        if marked is None or marked is operand:
            continue
        tied_constraint = results[tied_to].type
        if (
            isinstance(tied_constraint, RegisterClassResult)
            and not tied_constraint.early_clobber
        ):
            dying[operand.value] = operand


def _desired_register(state: RegAllocState, result: Value) -> Register | None:
    return _desire(state, result)[0]


def _desire(state: RegAllocState, result: Value) -> tuple[Register | None, float]:
    """The register `result` would best be in, and how strongly its uses vote
    for it, in weighted uses: infinite for a fixed result."""
    constraint = result.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register, math.inf
    if isinstance(constraint, RegisterClassResult):
        ahead = state.next_uses.lookahead(result)
        edge_votes: dict[Register, float] = {}
        through_header = False
        for use in result.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            edge = use.owner
            boundary = state.ctx.entry_states.get(edge.dest)
            target = edge.dest.arguments[use.number]
            target_register = (
                boundary.register.get(target)
                if boundary is not None
                else state.ctx.join_preferences.get(target)
            )
            if (
                target_register is not None
                and target_register in constraint.register_class
            ):
                edge_votes[target_register] = edge_votes.get(
                    target_register, 0.0
                ) + _weight(state.ctx, edge.source)
                through_header |= (
                    boundary is not None
                    and edge.source is state.block
                    and _is_back_edge(state.ctx, edge)
                )
            elif (
                boundary is None
                and target_register is None
                and len(edge.dest.ins) > 1
                and isinstance(target.type, RegisterClassResult)
                and state.ctx.flow is not None
            ):
                # A join's home is not seeded until its first arm is allocated.
                # Its known loop-header destination can guide the definitions
                # before that, including a dying tied/commutable chain in the
                # head. Otherwise the join learns the header home too late to
                # keep that chain in the carried register.
                target_ahead = state.ctx.flow.cursor(edge.dest).lookahead(target)
                for hint in _allocated_header_preferences(state.ctx, target):
                    if hint.register in constraint.register_class and not _clobbered(
                        target_ahead.may_clobber, hint.register
                    ):
                        edge_votes[hint.register] = edge_votes.get(
                            hint.register, 0.0
                        ) + min(_edge_weight(state.ctx, edge), hint.weight)
                        through_header |= edge.source is state.block
        hints = ahead.hints
        if through_header:
            # The uses past the block are the header argument's, through the
            # back edge that leaves this block: the header has weighed them
            # when it chose its register, and counted again here they outvote
            # it for a definition that only flows there. Where the edge leaves
            # a later block, the uses up to it are the definition's own.
            cursor = state.next_uses
            to_end = cursor.block.end - cursor.position
            hints = tuple(hint for hint in hints if hint.distance < to_end)
        votes = {
            hint.register: hint.weight
            for hint in hints
            if hint.register in constraint.register_class
        }
        distances = {hint.register: hint.distance for hint in hints}
        for register, weight in edge_votes.items():
            votes[register] = votes.get(register, 0.0) + weight
        register = min(
            votes,
            key=lambda register: (
                -votes[register],
                distances.get(register, 0),
                register.name,
            ),
            default=None,
        )
        inherited = state.tied_preferences.get(result)
        if inherited is not None and inherited[1] >= votes.get(register, 0.0):
            return inherited
        if register is not None and register in constraint.register_class:
            return register, votes[register]
    return None, 0.0


def _inherit_tied_preferences(state: RegAllocState, last_uses: set[OpOperand]) -> None:
    """Pass known edge destinations backwards through dying tied operands.

    Header registers become known after immutable lookahead was computed.
    Propagate those preferences before choosing the inputs' definition
    registers, when a free compatible register may still satisfy them.
    A dying operand and its tied result can share a register; a still-live
    operand cannot. The dying operands the tied one commutes with inherit as
    well, since _pin_fixed_and_tied() commutes the operation to overwrite
    whichever of them holds the wanted register: SOR's FMA is tied to a
    loop-invariant factor, and the sum it accumulates into is what feeds the
    back edge; salsa20's `x ^= t` may keep `x` in its header register only
    if `x`, not `t`, is what the tied result overwrites. A preference never
    displaces a live value, so the operand that cannot have the register
    simply takes another. The normal availability and eviction checks still
    apply.
    """
    weight = _weight(state.ctx, state.block)
    for operation in reversed(state.block.operations):
        operands = operation.operands
        for index, constraint in enumerate(operand_constraints(operation)):
            if (
                not isinstance(constraint, RegisterClassOperand)
                or constraint.tied_to is None
            ):
                continue
            candidates = [operands[index]]
            for commutation in state.ctx.can_commute(operation):
                if commutation.index0 == index:
                    candidates.append(operands[commutation.index1])
                elif commutation.index1 == index:
                    candidates.append(operands[commutation.index0])
            register, strength = None, 0.0
            for operand in candidates:
                if operand not in last_uses or not isinstance(operand, OpOperand):
                    continue
                value = operand.value
                value_type = value.type
                if not isinstance(value_type, RegisterClassResult):
                    continue
                if register is None:
                    register, strength = _desire(
                        state, operation.results[constraint.tied_to]
                    )
                    if register is None:
                        break
                if register in value_type.register_class:
                    state.tied_preferences[value] = register, min(strength, weight)


def _commutations(
    state: RegAllocState,
    operation: MIOperation,
    index: int,
    desired_register: Register | None,
    last_uses: set[OpOperand],
) -> list[CommutationInfo]:
    """The ways to commute `operation`, one that puts an operand dying in the
    desired register in place of the tied operand `index` first. A fused
    multiply-add can exchange its tied factor for the other factor or for the
    addend: if both die here, overwriting the factor needs no copy either, but
    the sum then leaves the register the loop carries it in."""
    commutations = list(state.ctx.can_commute(operation))
    if desired_register is None or len(commutations) < 2:
        return commutations
    preferred = []
    for info in commutations:
        other = info.index1 if info.index0 == index else info.index0
        operand = operation.operands[other]
        current = (
            _current_value(state, operand.value)
            if index in (info.index0, info.index1) and operand in last_uses
            else None
        )
        if current is not None and get_register(current) is desired_register:
            preferred.append(info)
    return preferred + [info for info in commutations if info not in preferred]


def _tie_coalesces(
    state: RegAllocState,
    tied_constraint: RegisterClassResult,
    tied_avoid_units: RegisterUnits,
    current_register: Register | None,
    desired_register: Register | None,
    desired_weight: float = math.inf,
) -> bool:
    """Whether a tied result can just take over its operand's register.

    Only called for an operand at its last use, so nothing reads the register
    afterwards and the two-address operation may overwrite it in place. The copy
    the caller would otherwise insert is only worth making when it lands the
    result somewhere better: in a register the operand may not stay in, or in
    the one a later fixed-register use wants and can still have. Commuting is
    tried first, so a desired register the other operand holds is already spoken
    for by the time this runs.
    """
    if current_register is None:
        return False
    if _clobbered(tied_avoid_units, current_register) and _survivor_exists(
        tied_avoid_units, tied_constraint.register_class
    ):
        return False
    if current_register not in tied_constraint.register_class:
        return False
    if desired_register is None or desired_register is current_register:
        return True
    # The copy runs every time the operation does: a use wanting the result
    # elsewhere has to run as often to pay for it. Misc/pi counts in a loop
    # with `sbb`, its total read once after it by `printf` in RSI; copying
    # the count into RSI and back each round served that one read.
    if desired_weight < _weight(state.ctx, state.block):
        return True
    # A desired register someone else holds is not on offer here -- the tied
    # path never displaces one -- so copying would only pick an arbitrary
    # third register.
    return not _available(state.assigned_units, desired_register)


def _survivor_exists(avoid_units: RegisterUnits, register_class: RegisterClass) -> bool:
    """Whether some register of the class is outside `avoid_units`.

    A result living across a call that clobbers every register of its class,
    as SysV does all XMM registers, is spilled whichever it takes: copying it
    out of a clobbered register into another gains nothing.
    """
    return any(not _clobbered(avoid_units, register) for register in register_class)


# How many ties `_tied_chain_avoid_units()` follows.
_TIED_CHAIN_DEPTH = 4


def _tied_chain_avoid_units(state: RegAllocState, value: Value) -> RegisterUnits:
    """What the results `value` hands its register to must avoid.

    A value whose last read in this block, of any number, is a tied operand
    passes its register to that operation's result, and that one perhaps on
    to the next: the chain shares one register only if none of its values
    is clobbered there. bigfib's quotient from MULX is shifted, then the
    next digits are added to it twice; the last sum lives past the next
    MULX, which reads RDX. RDX, vacated by the MULX's factor, looked free to
    the quotient, the chain followed it into RDX, and the sum had to leave
    it again: two copies a limb where llc makes one. The chain is followed
    for a few ties within the block, each the value's last use."""
    units = 0
    current = value
    block = state.block
    positions = state.next_uses.block.positions
    for _ in range(_TIED_CHAIN_DEPTH):
        last: OpOperand | None = None
        for use in current.uses:
            if not isinstance(use, OpOperand) or use.owner.block is not block:
                last = None
                break
            if last is None or positions[use.owner] > positions[last.owner]:
                last = use
        if last is None:
            break
        operation = last.owner
        constraint = operand_constraints(operation)[last.number]
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is None
        ):
            break
        if any(
            use is not last and isinstance(use, OpOperand) and use.owner is operation
            for use in current.uses
        ):
            break
        current = operation.results[constraint.tied_to]
        if not isinstance(current.type, RegisterClassResult):
            break
        units |= state.next_uses.lookahead(current).affinity_clobbers
    return units


def _fallback_clobbers(
    state: RegAllocState,
    value: Value,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> RegisterUnits:
    """Keep cross-phi survival from evicting a loop invariant unnecessarily.

    If no preferred survivor is free, use a free register safe for this SSA
    lifetime. A different surviving register would still need a phi copy.
    Keep the existing definition policy outside loops and where this value
    itself faces the clobber.
    """
    flow = state.ctx.flow
    if not avoid_units or flow is None or flow.loops.node2loop[state.block].depth == 0:
        return avoid_units
    free = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if free is None or not _clobbered(avoid_units, free):
        return avoid_units
    actual = state.next_uses.lookahead(value).may_clobber
    fallback = _available_from_class(
        state.assigned_units,
        register_class,
        actual,
        state.ctx.cheaper_registers.get(register_class),
    )
    if fallback is not None and not _clobbered(actual, fallback):
        return actual
    return avoid_units


def _loop_local_clobbers(
    state: RegAllocState, clobbers: RegisterUnits
) -> RegisterUnits:
    """Of `clobbers`, those inside the loop being allocated.

    A value defined in a loop may take a register that is only clobbered
    after the loop is left: preserving it once at the exit costs less than
    the copy every iteration would make when its loop-carried successor,
    or the operand it is tied to, sits in that register. The loop entry
    counts survival the same way (`_loop_entry_clobbers()`), so the two
    choices agree on the register. Misc/pi counts in a loop with `sbb` and
    hands the count to `printf` in RSI once afterwards.
    """
    flow = state.ctx.flow
    if flow is None:
        return clobbers
    loop = flow.loops.node2loop.get(state.block)
    if loop is None:
        return clobbers
    return clobbers & state.ctx.loop_clobbers[loop]


def _argument_units(state: RegAllocState, result: Value) -> RegisterUnits:
    """The registers of the other arguments of blocks `result` feeds through
    an edge whose entry state is known already: a loop header's, from its
    back edge. Also those of a join whose entry state is not known yet, by
    the registers the loop header behind it holds their values in
    (_allocated_header_preferences())."""
    joins = state.ctx.flow is not None
    units: RegisterUnits = 0
    for use in result.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        dest = use.owner.dest
        boundary = state.ctx.entry_states.get(dest)
        if boundary is None:
            if joins and len(dest.ins) > 1:
                units |= _join_argument_units(state.ctx, dest, use.number)
            continue
        for number, argument in enumerate(dest.arguments):
            if number == use.number:
                continue
            register = boundary.register.get(argument)
            if register is not None:
                units |= register.register_units
    return units


def _join_argument_units(ctx: RegAllocContext, join: Block, skip: int) -> RegisterUnits:
    """The registers the loop header behind `join` holds the values of its
    arguments in, but for argument `skip`: the preferred register of each
    (its own once chosen, otherwise the header's heaviest)."""
    units: RegisterUnits = 0
    for number, argument in enumerate(join.arguments):
        if number == skip or not isinstance(argument.type, RegisterClassResult):
            continue
        register = ctx.join_preferences.get(argument)
        if register is None:
            hints = _allocated_header_preferences(ctx, argument)
            if hints:
                register = max(hints, key=lambda hint: hint.weight).register
        if register is not None:
            units |= register.register_units
    return units


def _free_beside_arguments(
    state: RegAllocState,
    result: Value,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> Register | None:
    """A free register that is no other argument's, for a value that feeds
    a block argument but cannot have that argument's register.

    The edge copies the arguments' registers in parallel. Defined in the
    register of another argument, the value has to leave it before that
    argument is written; when that argument's value is still live in the
    register this one wants, the two form a cycle, and a swap of three moves
    replaces two. Shootout/lists walks a list with the previous and the
    current node as arguments and loads the next node into the previous
    one's register. A preference among free registers only: None leaves the
    choice to `_take_register()`.
    """
    units = _argument_units(state, result)
    if units == 0:
        return None
    register = _available_from_class(
        state.assigned_units,
        register_class,
        avoid_units | units,
        state.ctx.cheaper_registers.get(register_class),
    )
    if register is None or _clobbered(avoid_units | units, register):
        return None
    return register


def _hold(state: RegAllocState, units: RegisterUnits) -> tuple[int, int]:
    """Keep every placement out of `units` until `_release()`, also out of
    those occupied now and those given up meanwhile. Returns what
    `_release()` restores; holds nest."""
    previous = state.held_units, state.held_free
    new = units & ~state.held_units
    free = new & ~state.assigned_units
    state.assigned_units |= free
    state.held_units |= new
    state.held_free |= free
    return previous


def _release(state: RegAllocState, previous: tuple[int, int]) -> None:
    held_units, held_free = previous
    state.assigned_units &= ~(state.held_free & ~held_free)
    state.held_units = held_units
    state.held_free = held_free


def _current_value(state: RegAllocState, value: Value) -> Value | None:
    """The value naming `value`'s register right now.

    Inside a block that may be a reload or rematerialization rather than the
    pre-regalloc value itself. None means the value is in its stack slot or can
    be rematerialized from its definition.
    """
    return state.current.get(_origin(state.ctx, value))


def _remap_operand(
    state: RegAllocState, operand: OpOperand
) -> tuple[Value, Register | None]:
    """Point `operand` at the value that holds it in a register right now.

    Mutates the operand if the current holder differs from the original value.
    The register is None for a state value, which has none, and for a value
    that currently exists only in its stack slot or defining recipe.
    """
    operand_value = operand.value
    value_type = operand_value.type
    if value_type is type_state:
        return operand_value, None
    if (
        isinstance(value_type, FixedRegisterResult)
        and value_type.register in state.ctx.unallocatable_modeled
    ):
        # Never allocated, so never moved: the stack pointer a dynamic
        # alloca subtracts from is where its definition put it.
        return operand_value, value_type.register
    current_value = _current_value(state, operand_value)
    if current_value is None:
        return operand_value, None
    if current_value is not operand_value:
        operand.set(current_value)
    return current_value, get_register(current_value)


def _duplicate_fixed_operands(
    operands: list[OpOperand],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    last_uses: set[OpOperand],
) -> list[tuple[OpOperand, OpOperand]]:
    """The operands that read a fixed register an earlier operand reads too,
    each with that earlier one: a tail jump whose target is also an argument.

    Both read the same value, so only the earlier one is placed: the later is
    cleared, its last use passes to the earlier, and the caller gives it the
    value the earlier one ends up with."""
    first: dict[Register, OpOperand] = {}
    duplicates: list[tuple[OpOperand, OpOperand]] = []
    for index in range(num_constraints):
        constraint = constraints[index]
        if not isinstance(constraint, FixedRegisterOperand):
            continue
        operand = operands[index]
        earlier = first.setdefault(constraint.expected_register, operand)
        if earlier is operand or earlier.value is not operand.value:
            continue
        if operand in last_uses:
            last_uses.discard(operand)
            last_uses.add(earlier)
        operand.clear()
        duplicates.append((operand, earlier))
    return duplicates


def _call_input_order(
    state: RegAllocState,
    operands: list[OpOperand],
    constraints: list[OperandConstraintType | None],
    count: int,
) -> list[int]:
    """Place each chain from its free end. A reload or recipe has no
    source register, so it follows any argument its destination holds.
    Leave independent operands in order and break cycles in pinning."""
    readers = {
        _origin(state.ctx, operands[i].value): i
        for i in range(count)
        if isinstance(constraints[i], FixedRegisterOperand)
        and operands[i].value is not INVALID_VALUE
    }
    order = []
    seen = set()
    for i in range(count):
        chain = []
        while i not in seen:
            seen.add(i)
            chain.append(i)
            constraint = constraints[i]
            if not isinstance(constraint, FixedRegisterOperand):
                break
            source = _register_occupant(state, constraint.expected_register)
            if source is None or source not in readers or _is_rematerializable(source):
                break
            i = readers[source]
        order.extend(reversed(chain))
    return order


def _pin_fixed_and_tied(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    results: list[Value],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    early_fixed_ties: dict[int, Register],
    exclusive_units: RegisterUnits,
    fixed_result_units: RegisterUnits,
) -> None:
    """Pass 1: Pin fixed registers and tied operands.

    No class operand stays in `exclusive_units`, and no tied one in
    `fixed_result_units` either, where the result would be displaced."""
    next_uses = state.next_uses
    fixed_units = 0
    tie_units = exclusive_units | fixed_result_units
    indices: Iterable[int] = range(num_constraints)
    call = state.ctx.order_call_inputs and (
        operation.name.has_trait(IS_CALL)
        or (
            isinstance(operation.name, MIOperationName)
            and operation.name.control_flow is ControlFlowShape.EXIT
        )
    )
    if early_fixed_ties:
        # Fix the early-tied homes before choosing registers for any
        # class-constrained ties using the same value.
        indices = (
            *early_fixed_ties,
            *(i for i in indices if i not in early_fixed_ties),
        )
    elif call:
        indices = _call_input_order(state, operands, constraints, num_constraints)
    for index in indices:
        operand = operands[index]
        constraint = constraints[index]
        if isinstance(constraint, StateType):
            continue
        operand_value = operand.value
        if operand_value is INVALID_VALUE:
            continue  # Another operand's duplicate.
        if is_arbitrary(operand_value):
            # Left to pass 2, which places a tied result.
            continue
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            expected_register = constraint.expected_register
            if current_register is expected_register:
                fixed_units |= expected_register.register_units
                continue
            if not _available(state.assigned_units, expected_register):
                if expected_register in state.ctx.unallocatable_modeled:
                    continue
                # Fixed inputs form a parallel assignment, including DIV's
                # implicit RAX/RDX inputs, not just call arguments. Preserve
                # a source occupying another input's destination; its operand
                # will remap or reload it when its own turn comes.
                occupants = _register_occupants(state, expected_register)
                if occupants & pinned:
                    assert not fixed_units & expected_register.register_units
                    for occupant in sorted(
                        occupants & pinned, key=state.ctx.value_order.__getitem__
                    ):
                        # A cycle needs the temporary only up to the read.
                        dying = call and any(
                            arg in last_uses
                            and arg.value is not INVALID_VALUE
                            and _origin(state.ctx, arg.value) is occupant
                            for arg in operands
                        )
                        if not _try_preserve(
                            state, occupant, operation, until_read=dying
                        ):
                            _spill_value(
                                state, occupant, operation, " (fixed input permutation)"
                            )
                _displace_register(
                    state, expected_register, operation, pinned - {operand_value}
                )
                assert _available(state.assigned_units, expected_register)
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, expected_register)
                operand.set(reloaded)
                fixed_units |= expected_register.register_units
                continue
            copy = _copy_value(state, current_value, insert_before=operation)
            if operand in last_uses:
                # Another operand that reads the value too, duplicated
                # arguments or a register operand, keeps its register until
                # the instruction; as one ahead of an early fixed tie that
                # went first, it may still name the value as it was before a
                # rename.
                _hand_over_last_use(
                    state,
                    operand,
                    _other_readers(state.ctx, operands, operand, current_value),
                    current_value,
                    current_register,
                    last_uses,
                    None,
                )
            operand.set(copy)
            _assign_register(state, copy, expected_register)
            # A value of its own, so a later operand's reload must not
            # turn it out (DIV's divisor, reloaded next to its RDX input).
            pinned.add(copy)
            last_uses.add(operand)
            fixed_units |= expected_register.register_units
            # TODO: remember that this copy exists, could potentially
            # re-use it for other things and not immediate free on the op.
            continue

        if isinstance(constraint, RegisterClassOperand):
            tied_to = constraint.tied_to
            if tied_to is None:
                continue
            last_use = operand in last_uses

            # TODO: reload if necessary?

            # Decide early on register for tied result.
            tied_result = results[tied_to]
            tied_constraint = tied_result.type
            assert isinstance(tied_constraint, RegisterClassResult)
            # The tied result inherits this operand's register, so a result
            # living across a call constrains where the operand may sit too.
            tied_avoid_units = _avoid_units(
                state, tied_result
            ) | _tied_chain_avoid_units(state, tied_result)
            local_avoid_units = _loop_local_clobbers(state, tied_avoid_units)
            desired_register, desired_weight = _desire(state, tied_result)
            if desired_register is not None and _clobbered(
                local_avoid_units | tie_units, desired_register
            ):
                desired_register = None
            # Commute when the other operand's register suits the tied result
            # better: it holds the desired register, or it dies here and can
            # simply be overwritten where this operand would need a copy.
            # Also when this operand lives on and the other is a constant in
            # no register: rebuilt in the result's register, it needs no copy.
            # Or a value that dies here and is only in its slot: it has to be
            # reloaded anyway, and reloaded into the result's register, it
            # needs no copy either.
            commuted = False
            rebuilt = False
            for commutation_info in _commutations(
                state, operation, index, desired_register, last_uses
            ):
                other: int | None
                if commutation_info.index0 == index:
                    other = commutation_info.index1
                elif commutation_info.index1 == index:
                    other = commutation_info.index0
                else:
                    other = None
                if other is not None:
                    other_operand = operands[other]
                    other_value = other_operand.value
                    assert isinstance(other_value, Value)
                    other_current = _current_value(state, other_value)
                    other_register = (
                        None if other_current is None else get_register(other_current)
                    )
                    # Both operands the same value: there is nothing to swap.
                    same = _origin(state.ctx, other_value) is _origin(
                        state.ctx, operand_value
                    )
                    if (not same and other_operand in last_uses) and (
                        other_register is desired_register
                        or (
                            not (
                                last_use
                                and _tie_coalesces(
                                    state,
                                    tied_constraint,
                                    local_avoid_units,
                                    current_register,
                                    desired_register,
                                    desired_weight,
                                )
                            )
                            and _tie_coalesces(
                                state,
                                tied_constraint,
                                local_avoid_units,
                                other_register,
                                desired_register,
                                desired_weight,
                            )
                        )
                    ):
                        commutation_info.commute(operation)
                        if not last_use:
                            last_uses.remove(other_operand)
                            last_uses.add(operand)
                        commuted = True
                        break
                    if (
                        not same
                        and not last_use
                        and current_register is not None
                        and other_register is None
                        and not is_arbitrary(other_value)
                        and _is_rematerializable(_origin(state.ctx, other_value))
                    ):
                        commutation_info.commute(operation)
                        # Last uses mark operands: the constant's moves with
                        # it, and the value now read in place keeps its
                        # register while the result's is chosen.
                        if other_operand in last_uses:
                            last_uses.remove(other_operand)
                            last_uses.add(operand)
                        pinned.add(current_value)
                        rebuilt = True
                        break
                    if (
                        not same
                        and not last_use
                        and other_operand in last_uses
                        and current_register is not None
                        and other_current is None
                        and not is_arbitrary(other_value)
                        and not _is_rematerializable(_origin(state.ctx, other_value))
                    ):
                        commutation_info.commute(operation)
                        last_uses.remove(other_operand)
                        last_uses.add(operand)
                        pinned.add(current_value)
                        rebuilt = True
                        break
            if commuted:
                # No need to update `value`, `current_register`, etc. as we
                # immediately continue.
                continue
            # Other operands reading the same value. An early-clobber result
            # overwrites its register before they are read, so they need the
            # value elsewhere: the tied operand takes a copy.
            shared = [
                other
                for other in operands[:num_constraints]
                if other is not operand
                and isinstance(
                    constraints[other.number],
                    (RegisterClassOperand, FixedRegisterOperand),
                )
                and _origin(state.ctx, other.value) is _origin(state.ctx, operand_value)
            ]
            if tied_constraint.early_clobber and shared and last_use:
                last_uses.discard(operand)
                last_uses.add(shared[-1])
                last_use = False
            if rebuilt:
                operand_value = operand.value
                current_value, current_register = _remap_operand(state, operand)
                assert current_register is None

            if (
                last_use
                and (
                    current_register is None
                    or not _clobbered(tie_units, current_register)
                )
                and _tie_coalesces(
                    state,
                    tied_constraint,
                    local_avoid_units,
                    current_register,
                    desired_register,
                    desired_weight,
                )
            ):
                # The result takes the operand's register over as-is.
                # TODO: "freeze" so reg isn't displaced by other tied ops
                continue

            if current_register is None and (
                _narrower(
                    _origin(state.ctx, operand_value), tied_constraint.register_class
                )
                or (tied_constraint.early_clobber and shared)
            ):
                # The operand reads a part of the value, the XMM register
                # inside a YMM one: restored whole first, it gives the tied
                # register a copy of that part. Or other operands read the
                # value too and the result is written before they are read:
                # restored into the result's register it would be theirs as
                # well, so it is restored for them and copied for the tie.
                original = _origin(state.ctx, operand_value)
                original_type = original.type
                assert isinstance(original_type, RegisterClassResult)
                reload_register = _take_register(
                    state,
                    _reload_class(state.ctx, original, original_type.register_class),
                    operation,
                    pinned,
                )
                current_value = _restore_value(
                    state, original, operation, reload_register
                )
                current_register = reload_register
                operand.set(current_value)
                pinned.add(current_value)

            # If this result is the next iteration's header argument,
            # move the surviving input out instead of copying it back on
            # every iteration. The operation still reads its old location.
            if (
                not last_use
                and not shared
                and current_register is not None
                and current_register is desired_register
                and current_register in constraint.register_class
                and current_register in tied_constraint.register_class
                and not operation.name.has_trait(MI_CLOBBERS)
                and not any(isinstance(c, FixedRegisterOperand) for c in constraints)
                and not _narrower(
                    _origin(state.ctx, operand_value), tied_constraint.register_class
                )
                and _carried_back(state, tied_result, operand_value)
                and _read_later_in_loop(state, _origin(state.ctx, operand_value))
                and _try_preserve(state, _origin(state.ctx, operand_value), operation)
            ):
                _assign_register(state, tied_result, current_register)
                pinned.add(tied_result)
                continue

            # Grab new or desired_register register and copy into
            copy_to_register = None
            held = _hold(state, fixed_result_units)
            if desired_register is not None:
                _claim_desired(
                    state,
                    operation,
                    tied_result,
                    desired_register,
                    pinned | {_origin(state.ctx, other.value) for other in operands},
                )
            if desired_register is not None and _available(
                state.assigned_units, desired_register
            ):
                copy_to_register = desired_register
            if copy_to_register is None:
                copy_to_register = _take_register(
                    state,
                    tied_constraint.register_class,
                    operation,
                    pinned,
                    tied_avoid_units,
                    _next_use_distance(next_uses, tied_result),
                )
            _release(state, held)

            if current_register is None:
                # Only in memory: the reload lands in the register the tied
                # result wants straight away, so no copy is needed on top.
                original = _origin(state.ctx, operand_value)
                reloaded = _restore_value(state, original, operation, copy_to_register)
                operand.set(reloaded)
                last_uses.add(operand)
                continue
            copy = _copy_value(
                state, current_value, operation, tied_constraint.register_class
            )
            if last_use:
                # Only register operands count here, `shared`.
                _hand_over_last_use(
                    state,
                    operand,
                    shared,
                    current_value,
                    current_register,
                    last_uses,
                    None,
                )
            operand.set(copy)
            _read_copy_whole(operand, copy)
            _assign_register(state, copy, copy_to_register)
            last_uses.add(operand)
            continue


def _place_arbitrary_tie(
    state: RegAllocState,
    operation: MIOperation,
    result: Value,
    pinned: ValueSet,
    forbidden: RegisterUnits,
) -> None:
    """Place the result tied to an operand that reads an ARBITRARY value,
    outside `forbidden`.

    The operand has no register (mir/arbitrary.py); it reads whatever the
    result's register holds, so the result is placed as if the operation made
    it from nothing.
    """
    constraint = result.type
    assert isinstance(constraint, RegisterClassResult)
    avoid_units = _avoid_units(state, result)
    register = _desired_register(state, result)
    held = _hold(state, forbidden)
    if (
        register is None
        or _clobbered(avoid_units, register)
        or not _available(state.assigned_units, register)
    ):
        register = _take_register(
            state,
            constraint.register_class,
            operation,
            pinned,
            avoid_units,
            _next_use_distance(state.next_uses, result),
        )
    _release(state, held)
    _assign_register(state, result, register)
    pinned.add(result)


def _resolve_operands(
    state: RegAllocState,
    operation: MIOperation,
    operands: list[OpOperand],
    results: list[Value],
    constraints: list[OperandConstraintType | None],
    num_constraints: int,
    pinned: ValueSet,
    last_uses: set[OpOperand],
    *,
    keep_dying: bool = False,
    exclusive_units: RegisterUnits = 0,
    fixed_result_units: RegisterUnits = 0,
) -> list[tuple[Value, Register]]:
    """Pass 2: Resolve remaining operands, free last uses.

    A class operand in `exclusive_units` is copied out of them, and a tied
    one also out of `fixed_result_units`, which its result must not take.

    The operation reads all its operands at once, so a register given up by a
    last use is not free until every operand is in place: a reload made for a
    later operand goes in front of the operation and would overwrite it. The
    frees are collected and done after the loop, once nothing else is placed.
    A tied operand is the exception, its register passes straight to the result
    -- which is then pinned, so that a later reload cannot turn it out either.
    So is a value copied into another register for its operand
    (`_copy_into_class()` and the copies out of `exclusive_units`): it is
    freed at once, as the operation reads the copy, and the copy is pinned.

    Returns the dying operands with the registers they gave up, in operand
    order, for the results to prefer. With `keep_dying` the caller frees
    them, after placing early-clobber results, which must not take them.
    """
    dying: list[tuple[Value, Register]] = []
    # Values whose register a tied operand at its last use passed to the
    # result, by origin: another operand reading the same value reads that
    # register before the operation writes it.
    handed_over: dict[Value, Value] = {}
    for index in range(num_constraints):
        operand = operands[index]
        constraint = constraints[index]
        operand_value = operand.value
        if handed_over and isinstance(constraint, RegisterClassOperand):
            holder = handed_over.get(_origin(state.ctx, operand_value))
            if holder is not None and constraint.tied_to is None:
                operand.set(holder)
                register = get_register(holder)
                assert register is not None
                if register not in constraint.register_class:
                    # A copy in front of the operation, which still reads
                    # the register before the result overwrites it.
                    dying.append(
                        _copy_into_class(
                            state,
                            operation,
                            operands,
                            operand,
                            holder,
                            register,
                            constraint.register_class,
                            pinned,
                            last_uses,
                            dying,
                        )
                    )
                continue
        if handed_over and isinstance(constraint, FixedRegisterOperand):
            # A fixed operand reading the value in the register the tie
            # handed over reads it there before the result is written.
            holder = handed_over.get(_origin(state.ctx, operand_value))
            if holder is not None and get_register(holder) is (
                constraint.expected_register
            ):
                operand.set(holder)
                continue
        if is_arbitrary(operand_value):
            if isinstance(constraint, RegisterClassOperand) and (
                constraint.tied_to is not None
            ):
                _place_arbitrary_tie(
                    state,
                    operation,
                    results[constraint.tied_to],
                    pinned,
                    exclusive_units | fixed_result_units,
                )
            continue
        if (
            isinstance(constraint, RegisterClassOperand)
            and constraint.tied_to is not None
            and results[constraint.tied_to] in pinned
        ):
            # Pass 1 already assigned the carried result. Remapping here
            # would read the preserved copy instead of the tied register.
            continue
        current_value, current_register = _remap_operand(state, operand)

        if isinstance(constraint, FixedRegisterOperand):
            assert isinstance(current_value, Value)
            # should already be resolved by first pass...
            assert current_register is constraint.expected_register
            if operand in last_uses:
                if current_register in state.ctx.unallocatable_modeled:
                    continue
                dying.append((current_value, current_register))
            continue

        if isinstance(constraint, RegisterClassOperand):
            register_class = constraint.register_class
            avoid = exclusive_units
            held = None
            if constraint.tied_to is not None and fixed_result_units:
                avoid |= fixed_result_units
                held = _hold(state, fixed_result_units)
            if current_register is None:
                original = _origin(state.ctx, operand_value)
                reload_register = _take_register(
                    state,
                    _reload_class(state.ctx, original, register_class),
                    operation,
                    pinned,
                )
                reloaded = _restore_value(state, original, operation, reload_register)
                operand.set(reloaded)
                current_value = reloaded
                current_register = reload_register
            elif current_register not in register_class or _clobbered(
                avoid, current_register
            ):
                current_value, current_register = _copy_into_class(
                    state,
                    operation,
                    operands,
                    operand,
                    current_value,
                    current_register,
                    register_class,
                    pinned,
                    last_uses,
                    dying,
                )
            if held is not None:
                _release(state, held)

            tied_to = constraint.tied_to
            if tied_to is None:
                if (
                    operand in last_uses
                    and current_register not in state.ctx.unallocatable_modeled
                ):
                    dying.append((current_value, current_register))
                continue
            tied_result = results[tied_to]
            tied_constraint = tied_result.type
            assert isinstance(tied_constraint, RegisterClassResult)
            if _narrower(
                _origin(state.ctx, operand_value), tied_constraint.register_class
            ):
                # The operand reads a part of its value, the XMM register
                # inside a YMM one: the tied result starts from a copy of
                # that part.
                current_value, current_register = _copy_into_class(
                    state,
                    operation,
                    operands,
                    operand,
                    current_value,
                    current_register,
                    tied_constraint.register_class,
                    pinned,
                    last_uses,
                    dying,
                )
            if operand in last_uses:
                _free_register(state, current_value, current_register, " (last use)")
                handed_over[_origin(state.ctx, operand_value)] = current_value
            # immediate allocate register to tied result
            _assign_register(state, tied_result, current_register)
            pinned.add(tied_result)
            continue

    if not keep_dying:
        for value, register in dying:
            _free_register(state, value, register, " (last use)")
    return dying


def _read_later_in_loop(state: RegAllocState, argument: Value) -> bool:
    """A pending instruction in this loop needs the old header argument.

    An exit or edge use alone need not take a preservation register here.
    Only the current block has been partly allocated. Its cursor refers to
    the original schedule and skips copies inserted during allocation.
    """
    ctx = state.ctx
    assert ctx.flow is not None
    members = ctx.loop_members[ctx.flow.loops.node2loop[state.block]]
    cursor = state.next_uses
    for use in argument.uses:
        if not isinstance(use, OpOperand):
            continue
        block = use.owner.block
        if block is state.block:
            if cursor.block.positions.get(use.owner, -1) > cursor.position:
                return True
        elif block in members and block not in ctx.allocated_blocks:
            return True
    return False


def _carried_back(state: RegAllocState, result: Value, dying: Value) -> bool:
    """Whether `result` flows back into `dying`, an argument of the header
    of the loop being allocated, through the loop's block arguments.

    Then `result` is the argument's next round, and taking its register
    saves the copy on the back edge, as `_loop_local_clobbers()` lets a
    desired register do: a clobber after the loop costs one preservation
    at the exit instead.
    """
    flow = state.ctx.flow
    if flow is None:
        return False
    loop = flow.loops.node2loop[state.block]
    argument = _origin(state.ctx, dying)
    if loop.depth == 0 or argument.owner is not loop.members[0]:
        return False
    members = state.ctx.loop_members[loop]
    pending = [result]
    seen: ValueSet = {result}
    while pending:
        value = pending.pop()
        for use in value.uses:
            if not isinstance(use, BlockEdgeOperand):
                continue
            dest = use.owner.dest
            if dest not in members:
                continue
            target = dest.arguments[use.number]
            if target is argument:
                return True
            if target not in seen and len(seen) < 32:
                seen.add(target)
                pending.append(target)
    return False


def _move_carried_value(
    state: RegAllocState, operation: Operation, result: Value, register: Register
) -> bool:
    """Move an old carried value to its home before defining its successor."""
    flow = state.ctx.flow
    if flow is None or flow.loops.node2loop[state.block].depth == 0:
        return False
    occupant = _register_occupant(state, register)
    if occupant is None:
        return False
    for use in result.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        edge = use.owner
        loop = flow.loops.node2loop[edge.dest]
        if (
            loop.depth == 0
            or loop.members[0] is not edge.dest
            or edge.source not in state.ctx.loop_members[loop]
        ):
            continue
        boundary = state.ctx.entry_states.get(edge.dest)
        if (
            boundary is None
            or boundary.register.get(edge.dest.arguments[use.number]) is not register
        ):
            continue
        if _edge_weight(state.ctx, edge) < 0.5 * _weight(state.ctx, state.block):
            continue
        for incoming, argument in zip(edge.operands, edge.dest.arguments, strict=True):
            if _origin(state.ctx, incoming.value) is not occupant:
                continue
            target = boundary.register.get(argument)
            if (
                target is not None
                and not _clobbered(
                    state.next_uses.lookahead(occupant).may_clobber, target
                )
                and _try_preserve(state, occupant, operation, target)
            ):
                return True
    return False


def _claim_desired(
    state: RegAllocState,
    operation: Operation,
    result: Value,
    register: Register,
    pinned: ValueSet,
) -> None:
    """Empty the register `result` wants where that costs nothing.

    An old carried value in it moves to its own header register
    (_move_carried_value()). Occupants with a valid slot, or that a clobber
    evicts before their next use anyway, are displaced: their register is
    worth more to a result that otherwise needs a copy on the back edge.
    """
    if _available(state.assigned_units, register) or _clobbered(
        state.held_units, register
    ):
        return
    _move_carried_value(state, operation, result, register)
    occupants = _register_occupants(state, register)
    if not occupants or not occupants.isdisjoint(pinned):
        return
    stored = {value for value in occupants if _only_stored_ahead(state, value)}
    if all(
        value in stored or value in state.in_memory or _doomed(state, value)
        for value in occupants
    ):
        for value in sorted(stored, key=lambda value: state.ctx.value_order[value]):
            # Its slot is all that is left to fill: a copy elsewhere would
            # only take another register to the back edge.
            _spill_value(state, value, operation, " (stored ahead)")
        _displace_register(state, register, operation, pinned)


def _only_stored_ahead(state: RegAllocState, value: Value) -> bool:
    """Whether all `value` still has to do in its loop is fill a slot.

    No instruction of this loop reads it any more; the back edge passes it,
    possibly through a jump-only block, to a header argument demoted to
    memory, into the slot it shares with the value. That store is due
    either way: made where its register is wanted, it frees the register
    early, while at the edge the value would hold it to the end of the
    round. Edges that leave the loop may still read the register; they
    reload instead, as rarely as they run.
    """
    ctx = state.ctx
    flow = ctx.flow
    if flow is None or value in state.in_memory or _is_rematerializable(value):
        return False
    cursor = state.next_uses
    if cursor.lookahead(value).next_use < cursor.block.end - cursor.position:
        return False
    loop = flow.loops.node2loop.get(state.block)
    if loop is None or loop.depth == 0:
        return False
    members = ctx.loop_members[loop]
    stored = False
    for edge in state.block.outs:
        on_edge = _stored_on(ctx, edge, value, members, 1)
        if on_edge is None:
            return False
        stored |= on_edge
    return stored


def _stored_on(
    ctx: RegAllocContext,
    edge: BlockEdge,
    value: Value,
    members: LoopRegion[Block],
    depth: int,
) -> bool | None:
    """Whether `edge` and the jump-only blocks after it, at most `depth`,
    store `value` into its slot, or None if one of them needs its register.

    An edge that leaves the loop of `members` needs nothing here. Within the
    loop, `value` may only pass to header arguments demoted into its slot.
    """
    dest = edge.dest
    if dest not in members:
        return False
    if any(operand.value is value for operand in edge.operands):
        return None
    leader = ctx.spill_leader.get(value, value)
    stored = False
    for transfer in ctx.pending_transfers.get(edge, ()):
        if transfer.source is value:
            if ctx.spill_leader.get(transfer.target, transfer.target) is not leader:
                return None
            stored = True
    if value not in ctx.liveness[dest].live_in:
        return stored
    if depth == 0 or len(dest.operations) != 1:
        return None
    terminator = dest.operations[0]
    if any(operand.value is value for operand in terminator.operands):
        return None
    for out in dest.outs:
        on_edge = _stored_on(ctx, out, value, members, depth - 1)
        if on_edge is None:
            return None
        stored |= on_edge
    return stored


def _assign_results(
    state: RegAllocState,
    operation: MIOperation,
    results: list[Value],
    pinned: ValueSet,
    vacated: list[tuple[Value, Register]],
) -> None:
    """Pass 3: Assign registers to results.

    A class result takes its wish if that register is free, then a register an
    operand of this operation just died in, then whatever is free. Reusing a
    dying input's register is what a two-address instruction would have
    forced; doing it by preference keeps a loop-carried value in one register
    across `x = x + 1` written as a three-address LEA, so the back edge needs
    no move, and leaves such an LEA in the shape a peephole can turn back into
    an add.
    """
    next_uses = state.next_uses
    for result in results:
        result_type = result.type
        if isinstance(result_type, FixedRegisterResult):
            register = result_type.register
            if not _available(state.assigned_units, register):
                if register in state.ctx.unallocatable_modeled:
                    continue
                # The operation is about to overwrite the register anyway, so
                # whoever is in it has to go somewhere. Reading it as an operand
                # is fine: the store goes in front of the operation.
                _displace_register(state, register, operation)
            _assign_register(state, result, register)
            # Not to be claimed by a class result of the operation after it.
            pinned.add(result)
            continue
        if isinstance(result_type, RegisterClassResult):
            tied_to = result_type.tied_to
            if tied_to is not None:
                # Should already be assigned.
                result_register = result_type._register
                assert result_register is not None
                regunit2value = state.regunit2value
                for unit_index in _iter_bits(result_register.register_units):
                    assert regunit2value.get(unit_index) is result
                continue

            # A value that stays live across a call has to survive in a
            # callee-saved register, so ignore a desired register the callee
            # would trash.
            avoid_units = _avoid_units(state, result) | _tied_chain_avoid_units(
                state, result
            )
            desired_register = _desired_register(state, result)
            can_use_desired = desired_register is not None and not _clobbered(
                _loop_local_clobbers(state, avoid_units), desired_register
            )
            if can_use_desired:
                assert desired_register is not None
                _claim_desired(state, operation, result, desired_register, pinned)
            avoid_units = _fallback_clobbers(
                state, result, result_type.register_class, avoid_units
            )
            # An operand's register that is another argument's home is no
            # reuse: the edge would have to move this value out before the
            # other one can go in.
            beside_units = _argument_units(state, result) if vacated else 0
            # Of the registers dying operands vacate, the one of the loop
            # value this result replaces on the back edge comes first: it
            # saves the copy there.
            carried = sorted(
                vacated, key=lambda pair: not _carried_back(state, result, pair[0])
            )
            reuse = next(
                (
                    vacated_register
                    for vacated_value, vacated_register in carried
                    if vacated_register in result_type.register_class
                    and not _clobbered(beside_units, vacated_register)
                    and _available(state.assigned_units, vacated_register)
                    and not _clobbered(
                        _loop_local_clobbers(state, avoid_units)
                        if _carried_back(state, result, vacated_value)
                        else avoid_units,
                        vacated_register,
                    )
                ),
                None,
            )
            if can_use_desired and _available(state.assigned_units, desired_register):
                register = desired_register
            elif reuse is not None:
                register = reuse
            else:
                register = _free_beside_arguments(
                    state, result, result_type.register_class, avoid_units
                ) or _take_register(
                    state,
                    result_type.register_class,
                    operation,
                    pinned,
                    avoid_units,
                    _next_use_distance(next_uses, result),
                    loop=next(
                        iter(state.ctx.loop_rematerialization.get(result, {})), None
                    ),
                )
            _assign_register(state, result, register)
            pinned.add(result)


def _allocate_operation(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
) -> None:
    operands = operation.operands
    results = operation.results
    constraints = operand_constraints(operation)
    num_constraints = len(constraints)
    assert num_constraints <= len(operands)

    if DEBUG:
        print(f" Allocating: {operation.name.name}")
    if operation.name is ARBITRARY and is_arbitrary(operation.results[0]):
        # Uncommitted: never live, so it gets no register (mir/arbitrary.py).
        return

    # Values this operation reads or defines, whose registers must survive until
    # it has run: making room for one operand must not evict another.
    pinned: ValueSet = set()
    for index in range(num_constraints):
        operand = operands[index]
        operand_value = operand.value
        if operand_value.type is type_state:
            continue
        pinned.add(_origin(state.ctx, operand_value))

    # Inline assembly may write its clobbers at any point, so no class
    # operand or result may sit in them; only the operands and results
    # fixed to a clobbered register do. A call writes them after reading
    # its operands and returns its results in them.
    clobbers = 0
    if operation.name.has_trait(MI_CLOBBERS) and not operation.name.has_trait(IS_CALL):
        clobbers = cast(ClobberProperties, operation.properties).clobbers
    fixed_result_units = 0
    for result in results:
        if isinstance(result.type, FixedRegisterResult):
            fixed_result_units |= result.type.register.register_units
    whole = None
    if clobbers:
        fixed_operand_units = 0
        for constraint in constraints:
            if isinstance(constraint, FixedRegisterOperand):
                fixed_operand_units |= constraint.expected_register.register_units
        whole = _hold(state, clobbers & ~fixed_operand_units & ~fixed_result_units)

    fixed_early: list[Value] = []
    early_fixed_ties: dict[int, Register] = {}
    early: list[Value] = []
    for result in results:
        constraint = result.type
        if (
            isinstance(constraint, (FixedRegisterResult, RegisterClassResult))
            and constraint.early_clobber
        ):
            if isinstance(constraint, FixedRegisterResult):
                tied = constraint.tied_to
                if tied is not None and not is_arbitrary(operands[tied].value):
                    early_fixed_ties[tied] = constraint.register
                else:
                    fixed_early.append(result)
            elif constraint.tied_to is None:
                early.append(result)
    exclusive_units = clobbers
    for register in early_fixed_ties.values():
        exclusive_units |= register.register_units
    if fixed_early:
        # Reserve these registers before placing any inputs. If an input
        # already holds one, preserve or spill it and resolve its new
        # location below.
        _assign_results(state, operation, fixed_early, pinned, [])
        pinned.update(fixed_early)

    duplicates = _duplicate_fixed_operands(
        operands, constraints, num_constraints, last_uses
    )
    _pin_fixed_and_tied(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        pinned,
        last_uses,
        early_fixed_ties,
        exclusive_units,
        fixed_result_units,
    )
    for duplicate, earlier in duplicates:
        duplicate.set(earlier.value)
    vacated = _resolve_operands(
        state,
        operation,
        operands,
        results,
        constraints,
        num_constraints,
        pinned,
        last_uses,
        keep_dying=bool(early),
        exclusive_units=exclusive_units,
        fixed_result_units=fixed_result_units,
    )
    if fixed_early or early:
        results = [
            result
            for result in results
            if result not in fixed_early and result not in early
        ]
    fixed = [r for r in results if isinstance(r.type, FixedRegisterResult)]
    others = [r for r in results if not isinstance(r.type, FixedRegisterResult)]
    if early:
        # Written before the operands are read: placed while every operand
        # still holds its register, and none reused. Not in a register a
        # later fixed result or a clobber of this operation takes either
        # (`={dx},=&r` of inline assembly around cpuid).
        _reserved_assign(state, operation, early, pinned, [], fixed)
        for value, register in vacated:
            _free_register(state, value, register, " (last use)")
    # A fixed result writes its register whatever holds it, so it goes
    # first, and the others take neither its register nor a clobbered one:
    # a class result there would be displaced by a copy in front of the
    # operation, which reads it before it is defined, or overwritten.
    _assign_results(state, operation, fixed, pinned, vacated)
    _reserved_assign(state, operation, others, pinned, vacated, [])
    if whole is not None:
        _release(state, whole)

    # free unused registers
    for result in operation.results:
        _maybe_free_unused_value(state, result)

    if operation.name.has_trait(MI_CLOBBERS):
        _spill_across_call(state, operation)


def _reserved_assign(
    state: RegAllocState,
    operation: MIOperation,
    results: list[Value],
    pinned: ValueSet,
    vacated: list[tuple[Value, Register]],
    fixed: list[Value],
) -> None:
    """`_assign_results()` of `results` in none of the registers that the
    clobbers of `operation` or the `fixed` results still to be placed
    write, free or occupied (_hold()). A call's results come back after its
    clobbers, in any of their registers; those of inline assembly are
    written beside them."""
    if not results:
        return
    units = (
        0 if operation.name.has_trait(IS_CALL) else clobbered_register_units(operation)
    )
    for result in fixed:
        constraint = result.type
        assert isinstance(constraint, FixedRegisterResult)
        units |= constraint.register.register_units
    held = _hold(state, units)
    _assign_results(state, operation, results, pinned, vacated)
    _release(state, held)


def _arrivals(
    ctx: RegAllocContext, block: Block, value: Value
) -> dict[Register, float]:
    """The registers `value` arrives in on the allocated edges into `block`,
    each with the summed frequency of those edges, in the order of the
    edges; for an argument, those of the values the edges pass it. The
    allocated edges are those whose source has an exit state: at a block's
    entry, its allocated predecessors."""
    arrivals: dict[Register, float] = {}
    for edge in block.ins:
        boundary = ctx.exit_states.get(edge.source)
        if boundary is None:
            continue
        incoming = edge.operands[value.number].value if value.owner is block else value
        register = boundary.register.get(incoming)
        if register is not None:
            arrivals[register] = arrivals.get(register, 0.0) + _edge_weight(ctx, edge)
    return arrivals


def _join_register_conflicts(
    ctx: RegAllocContext, argument: Value, register: Register
) -> bool:
    """Whether the join of `argument` will give `register` to another of
    its arguments.

    Moving several join arguments independently to their header homes can
    turn their existing incoming placement into a register permutation, so
    a register another argument is expected in is not claimed for a
    backedge hint. An edge that brings another argument there while the
    join holds that argument elsewhere does not count: it costs its own
    transfer whatever `argument` gets, and among the hundreds of edges into
    the latch of an interpreter's dispatch loop there always is one. The
    claims are kept until another block is allocated: every definition in
    front of the join asks.
    """
    block = argument.owner
    assert isinstance(block, Block)
    if "join-hint-any-edge" in ctx.experiments:
        return _arrives_in_register(ctx, block, argument, register)
    stamp = len(ctx.exit_states)
    cached = ctx.join_claims.get(block)
    if cached is None or cached[0] != stamp:
        cached = stamp, _join_claims(ctx, block)
        ctx.join_claims[block] = cached
    for other, units in cached[1].items():
        if other is not argument and _clobbered(units, register):
            return True
    return False


def _arrives_in_register(
    ctx: RegAllocContext, block: Block, argument: Value, register: Register
) -> bool:
    """Whether another argument of `block` arrives in `register` on any
    allocated incoming edge."""
    for edge in block.ins:
        boundary = ctx.exit_states.get(edge.source)
        if boundary is None:
            continue
        for incoming, other in zip(edge.operands, block.arguments, strict=True):
            if other is argument:
                continue
            home = boundary.register.get(incoming.value)
            if home is not None and _clobbered(home.register_units, register):
                return True
    return False


def _join_claims(ctx: RegAllocContext, block: Block) -> dict[Value, RegisterUnits]:
    """Per argument of `block`, the units of the registers the join is
    expected to hold it in.

    An argument that feeds allocated loop headers claims their registers,
    wherever it arrives: the header's vote carries all that flows through
    the join and decides the join for it too, and an edge that brings it
    elsewhere, the first one allocated or a rare one, would otherwise keep
    every argument of the join from its header's register. Any other
    argument claims the registers it arrives in on the allocated edges with
    the greatest frequency together.
    """
    claims: dict[Value, RegisterUnits] = {}
    for argument in block.arguments:
        by_register = _arrivals(ctx, block, argument)
        if not by_register:
            continue
        units: RegisterUnits = 0
        for home, _ in _header_registers(ctx, argument):
            units |= home.register_units
        if not units:
            most = max(by_register.values())
            for home, weight in by_register.items():
                if weight == most:
                    units |= home.register_units
        claims[argument] = units
    return claims


def _header_registers(
    ctx: RegAllocContext, argument: Value
) -> list[tuple[Register, float]]:
    """The registers of the allocated loop headers that `argument` feeds on
    back edges, each with its edge's frequency."""
    assert ctx.flow is not None
    found: list[tuple[Register, float]] = []
    for use in argument.uses:
        if not isinstance(use, BlockEdgeOperand):
            continue
        edge = use.owner
        boundary = ctx.entry_states.get(edge.dest)
        if boundary is None:
            continue
        loop = ctx.flow.loops.node2loop[edge.dest]
        if (
            loop.depth == 0
            or loop.members[0] is not edge.dest
            or edge.source not in ctx.loop_members[loop]
        ):
            continue
        register = boundary.register.get(edge.dest.arguments[use.number])
        if register is not None:
            found.append((register, _edge_weight(ctx, edge)))
    return found


def _allocated_header_preferences(
    ctx: RegAllocContext, argument: Value
) -> tuple[Hint, ...]:
    """The known registers a join's value feeds on loop backedges.

    This complements `_carried_preferences()`: the header has already
    chosen a location, and the join should keep the same variable there.
    An edge may read the argument in a later split block, without another
    SSA definition between the join and the header.
    """
    assert ctx.flow is not None
    block = argument.owner
    assert isinstance(block, Block)
    loop = ctx.flow.loops.node2loop[block]
    if loop.depth and loop.members[0] is block:
        # A header's own carried value must not become a preference for its
        # preheader definition. This query describes an ordinary join only.
        return ()
    return tuple(
        Hint(register, 0, weight)
        for register, weight in _header_registers(ctx, argument)
        if not _join_register_conflicts(ctx, argument, register)
    )


def _fold_reload(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
    later_reads: dict[Value, Operation],
) -> MIOperation:
    """Read an operand straight from its stack slot rather than reloading it.

    An operand whose value is in memory only, and which nothing else in the
    block reads, would take a register -- and maybe turn another value out
    of it -- for this read alone. If the target has a memory form for it, the
    operation takes that instead, as libfirm's memory-operand walker does
    after spilling (`check_for_memory_operands()`). Reads in later blocks are
    not considered: a value back in a register there is reloaded there.
    Targets may fold repeated inputs together (such as TEST x,x); their
    fold hook must reject a partial fold that still needs the same reload.
    Repeated inputs must die here: otherwise folding merely moves their
    reload to a successor and can disturb boundary residency and spilling.

    A tied operand has no memory form, as the result overwrites it. Where
    the operation commutes it with an untied operand whose value dies here,
    the two swap: the result overwrites that value instead, which costs
    nothing, and the slot is read in the untied position. LLVM's
    `foldMemoryOperand()` commutes the same way.
    """
    if operation.name.has_trait(UNSCHEDULED) or operation.name is ARBITRARY:
        return operation
    constraints = operand_constraints(operation)
    for index, constraint in enumerate(constraints):
        if (
            not isinstance(constraint, RegisterClassOperand)
            or constraint.tied_to is not None
        ):
            continue
        folded = _fold_operand_reload(state, last_uses, operation, index, later_reads)
        if folded is not None:
            return folded
    for commutation in state.ctx.can_commute(operation):
        # Swapping back must restore the operation: only plain swaps.
        if type(commutation) is not CommutationInfo:
            continue
        for tied, untied in (
            (commutation.index0, commutation.index1),
            (commutation.index1, commutation.index0),
        ):
            tied_constraint = constraints[tied]
            untied_constraint = constraints[untied]
            if (
                not isinstance(tied_constraint, RegisterClassOperand)
                or tied_constraint.tied_to is None
                or not isinstance(untied_constraint, RegisterClassOperand)
                or untied_constraint.tied_to is not None
                or operation.operands[untied] not in last_uses
            ):
                continue
            _commute_reload(commutation, operation, last_uses)
            folded = _fold_operand_reload(
                state, last_uses, operation, untied, later_reads
            )
            if folded is not None:
                return folded
            _commute_reload(commutation, operation, last_uses)
    return operation


def _commute_reload(
    commutation: CommutationInfo, operation: Operation, last_uses: set[OpOperand]
) -> None:
    """Swap the operands of `commutation`; whether an operand is a value's
    last use goes with the value."""
    first = operation.operands[commutation.index0]
    second = operation.operands[commutation.index1]
    assert isinstance(first, OpOperand)
    assert isinstance(second, OpOperand)
    first_dies = first in last_uses
    second_dies = second in last_uses
    commutation.commute(operation)
    if first_dies != second_dies:
        if first_dies:
            last_uses.discard(first)
            last_uses.add(second)
        else:
            last_uses.discard(second)
            last_uses.add(first)


def _fold_operand_reload(
    state: RegAllocState,
    last_uses: set[OpOperand],
    operation: MIOperation,
    index: int,
    later_reads: dict[Value, Operation],
) -> MIOperation | None:
    """`operation` with operand `index` read from its slot, where its value
    is in memory only and nothing later in the block reads it, and the
    target folds it; None otherwise (see `_fold_reload()`)."""
    ctx = state.ctx
    operands = operation.operands
    value = operands[index].value
    if is_arbitrary(value):
        return None
    original = _origin(ctx, value)
    if (
        original in state.register
        or original not in state.in_memory
        or original not in ctx.spill_infos
        or _is_rematerializable(original)
    ):
        return None
    same_value = [
        operand for operand in operands if _origin(ctx, operand.value) is original
    ]
    if any(operand.value is not value for operand in same_value) or (
        len(same_value) > 1 and not any(operand in last_uses for operand in same_value)
    ):
        return None
    if original in later_reads:
        return None
    dying = [(i, operand) for i, operand in enumerate(operands) if operand in last_uses]
    folded = ctx.fold_reload(
        operation,
        index,
        ctx.spill_infos[original],
        frozenset(i for i, _ in dying),
        _registers_living_on(state, operation, last_uses),
    )
    if folded is None:
        return None
    replacement, moved = folded
    # A call read through its slot is still the call the exchange prices.
    position = ctx.call_positions.pop(operation, None)
    if position is not None:
        ctx.call_positions[replacement] = position
    # Reading the slot may have set up the frame in front of everything.
    state.instructions_inserted = True
    if DEBUG:
        print(f"  Folded the reload of {original}")
    # The operands that were last uses are the replacement's now.
    for old, operand in dying:
        last_uses.discard(operand)
        if old in moved:
            last_uses.add(replacement.operands[moved[old]])
    return replacement


def _registers_living_on(
    state: RegAllocState, operation: MIOperation, last_uses: set[OpOperand]
) -> frozenset[Register]:
    """The registers whose values live on past `operation`: everything in a
    register now but what `operation` reads last. A value live into the block
    from a predecessor counts as well as one defined in it, and a value read
    in a later block as well as one read later in this one."""
    dying = {
        _origin(state.ctx, operand.value)
        for operand in operation.operands
        if operand in last_uses
    }
    return frozenset(
        register for value, register in state.register.items() if value not in dying
    )
