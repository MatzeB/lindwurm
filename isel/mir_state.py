"""Read selection dependencies from generic MIR's explicit state edges.

Nothing here reads the order of a block's operation list: generic MIR is
not scheduled, and where a rewrite put an operation says nothing.
`standing_states()` gives every operation the state it stands at instead.
An effect stands at the state it reads. A pure operation is computed where
it is first needed, so it stands where the earliest of its users in the
block stands, and at the end of the block if nothing in the block reads it;
the scheduler places operands in front of their first user the same way.
Local folding takes this as a conservative filter: ordinary sibling loads
may be crossed when their explicit input states match. Contracting a load
checks both data and state dependencies before excluding its output from a
join. sink_load_state() moves an ordinary load to a later state of its
block when the shared contents query (isel/memory_disambiguate.py) shows
that nothing in between writes its bytes, so that a fold can take it there.
"""

from __future__ import annotations

from collections.abc import Container, Iterable
from typing import cast

from ir.ir import TERMINATOR, Block, Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    accesses_disjoint,
    load_unchanged_at,
)
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout, LayoutError
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE
from mir.mifunction import MIFunction
from mir.mistate import (
    STATE_JOIN,
    join_states,
    optional_input_state,
    state_operand,
    state_result,
    type_state,
)

# What stands nowhere: placeholders and the joins of states.
_NO_STANDING = (ARBITRARY, ARBITRARY_STATE, STATE_JOIN)


def stands_with_readers(operation: Operation) -> bool:
    """Whether `operation` has a place among the effects of its block: it
    reads a state, ends the block, or is a comparison that the terminator
    reads, whose flags do not keep. Any other pure operation is computed
    wherever between its operands and its readers suits, so a load can
    fold into it where the load stands."""
    if _read_state(operation) is not None or operation.has_trait(TERMINATOR):
        return True
    return operation.name in (generic_ops.I_ICmp, generic_ops.I_FCmp) and any(
        isinstance(use, OpOperand) and use.owner.has_trait(TERMINATOR)
        for result in operation.results
        for use in result.uses
    )


def load_fold_crosses_barrier(
    standing: dict[Operation, Value | None],
    load: Operation,
    consumer: Operation,
) -> bool:
    """Whether an effect stands between `load` and a consumer of its block
    that has a place among the effects (stands_with_readers()).

    Such a consumer has to stand at the state the load reads, or behind
    nothing but the load and reads of that same state: equal input states
    prove that the reads belong to one parallel group. Serial loads, calls,
    stores and unknown effects are barriers. A consumer without a place
    crosses nothing. This does not replace the data/state dependency cycle
    check.
    """
    if consumer.block is load.block and not stands_with_readers(consumer):
        return False
    if consumer.block is not load.block:
        return True
    incoming = optional_input_state(load)
    assert incoming is not None
    state = standing.get(consumer)
    if state is None:
        return True
    pending = [state]
    while pending:
        value = pending.pop()
        if value is incoming:
            continue
        owner = value.owner
        if isinstance(owner, Operation) and owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in owner.operands)
        elif (
            not isinstance(owner, Operation)
            or owner.name is not generic_ops.I_Load
            or owner.props(generic_ops.MemoryAccessProperties).ordering is not None
            or owner.props(generic_ops.MemoryAccessProperties).volatile
            or optional_input_state(owner) is not incoming
        ):
            return True
    return False


def load_fold_would_cycle(
    load: Operation,
    consumer: Operation,
    *,
    data_inputs: tuple[Value, ...] | None = None,
) -> bool:
    """Check other data inputs against a load moved into its consumer.

    Generic MIR is unscheduled: list order cannot exclude a later definition
    which consumes the load's state. Folding across it would close a cycle.
    Consumer state is handled separately by state contraction.

    A selector absorbing intermediate pure operations can supply the exact
    replacement inputs. For example, a signed FMA reads the input of FNeg,
    not its result; that direct loaded operand is the one being folded.
    """
    if data_inputs is None:
        data_inputs = tuple(operand.value for operand in consumer.operands)
    return _depends_on(
        (
            value
            for value in data_inputs
            if value.type is not type_state and value.owner is not load
        ),
        load,
    )


def _depends_on(values: Iterable[Value], load: Operation) -> bool:
    """Whether one of `values`, which an operation of the load's block reads,
    is made by `load` or of what it makes.

    The walk goes backwards from `values`. It ends at the state the load
    reads, since nothing the load depends on depends on the load; without
    that end it would follow the effects back to the start of the block for
    every load. It ends at definitions of other blocks as well: one that
    read the load would stand below the load's block, not above it.
    """
    incoming = optional_input_state(load)
    pending = list(values)
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value is incoming or value in seen:
            continue
        seen.add(value)
        owner = value.owner
        if owner is load:
            return True
        if isinstance(owner, Operation) and owner.block is load.block:
            pending.extend(operand.value for operand in owner.operands)
    return False


def _state_ranks(block: Block) -> dict[Value, int]:
    """How far each state made in `block` is from the states the block
    starts with, by the longest way: a state has a higher rank than every
    state it comes after."""
    ranks: dict[Value, int] = {}
    for operation in block.operations:
        for result in operation.results:
            if result.type is not type_state or result in ranks:
                continue
            stack = [result]
            while stack:
                value = stack[-1]
                owner = value.owner
                if not isinstance(owner, Operation) or owner.block is not block:
                    ranks[value] = 0
                    stack.pop()
                    continue
                inputs = [
                    operand.value
                    for operand in owner.operands
                    if operand.value.type is type_state
                ]
                missing = [state for state in inputs if state not in ranks]
                if missing:
                    stack.extend(missing)
                    continue
                ranks[value] = 1 + max((ranks[state] for state in inputs), default=-1)
                stack.pop()
    return ranks


def _end_state(block: Block) -> Value | None:
    """The state `block` ends with: what its terminator reads, or hands to
    its first edge."""
    if not block.operations:
        return None
    state = _read_state(block.operations[-1])
    if state is not None:
        return state
    for edge in block.outs:
        for operand in edge.operands:
            if operand.value.type is type_state:
                return operand.value
    return None


def _read_state(operation: Operation) -> Value | None:
    """The one state `operation` reads; None for a pure operation, and for
    one that reads an arbitrary state: it waits for nothing, as a builtin
    call without effects does."""
    states = [o.value for o in operation.operands if o.value.type is type_state]
    if len(states) != 1:
        return None
    (state,) = states
    if isinstance(state.owner, Operation) and state.owner.name is ARBITRARY_STATE:
        return None
    return state


def _earlier(
    first: Value | None, second: Value | None, ranks: dict[Value, int]
) -> Value | None:
    """The earlier of two states of a block; None is no state at all. Two
    parallel reads of one state are both behind that state, which is then
    the answer: neither read is in front of the other."""
    if first is None:
        return second
    if second is None or first is second:
        return first
    difference = ranks.get(first, 0) - ranks.get(second, 0)
    if difference:
        return first if difference < 0 else second
    owners = (first.owner, second.owner)
    if all(isinstance(owner, Operation) for owner in owners):
        read = _read_state(cast(Operation, owners[0]))
        if read is not None and read is _read_state(cast(Operation, owners[1])):
            return read
    return first


def _users_in(operation: Operation, block: Block) -> tuple[list[Operation], bool]:
    """The operations of `block` that read a result of `operation`, and
    whether anything else does: an edge or another block."""
    users: list[Operation] = []
    elsewhere = False
    for result in operation.results:
        for use in result.uses:
            if isinstance(use, OpOperand) and use.owner.block is block:
                users.append(use.owner)
            else:
                elsewhere = True
    return users, elsewhere


def standing_states(graph: MIFunction) -> dict[Operation, Value | None]:
    """The state each operation stands at, for conservative matching; it is
    not state wiring.

    An operation that reads a state stands there. A pure operation stands
    where the earliest of its users in the block does, and at the end of
    the block where an edge or another block reads it or nothing does. None
    is a block that ends without a state. The order of the operation lists
    is not read.
    """
    result: dict[Operation, Value | None] = {}
    for block in graph.blocks[:-1]:
        ranks = _state_ranks(block)
        end = _end_state(block)
        for operation in block.operations:
            if operation in result or operation.name in _NO_STANDING:
                continue
            stack = [operation]
            while stack:
                current = stack[-1]
                if current in result:
                    stack.pop()
                    continue
                state = _read_state(current)
                if state is not None or current.has_trait(TERMINATOR):
                    result[current] = state if state is not None else end
                    stack.pop()
                    continue
                users, elsewhere = _users_in(current, block)
                users = [user for user in users if user.name not in _NO_STANDING]
                missing = [user for user in users if user not in result]
                if missing:
                    stack.extend(missing)
                    continue
                rest = users if elsewhere or not users else users[1:]
                standing = end if elsewhere or not users else result[users[0]]
                for user in rest:
                    standing = _earlier(standing, result[user], ranks)
                result[current] = standing
                stack.pop()
    return result


def contract_load_state(load: Operation, consumer: Operation) -> Value | None:
    """The consumer input with a folded load replaced by that load's input."""
    reference = optional_input_state(consumer)
    assert reference is not None
    retained = contract_load_inputs(load, [reference])
    if retained is None:
        return None
    if len(retained) == 1 and retained[0] is reference:
        return reference
    return join_states(consumer.block, retained)


def contract_load_inputs(
    load: Operation, references: list[Value]
) -> list[Value] | None:
    """Contract a load without creating a join during operand choice.
    Pass the retained inputs to the next contraction for parallel loads.
    """
    outputs = [value for value in load.results if value.type is type_state]
    if not outputs:
        return references
    (output,) = outputs
    incoming = optional_input_state(load)
    assert incoming is not None
    pending = list(references)
    retained: list[Value] = []
    while pending:
        value = pending.pop()
        if value is output:
            retained.append(incoming)
        elif isinstance(value.owner, Operation) and value.owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in value.owner.operands)
        else:
            retained.append(value)
    # Retained dependencies must not transitively consume the load's data or
    # state output: otherwise folding would introduce a dependency cycle.
    if _depends_on(retained, load):
        return None
    return retained


def _reads_load_after(target: Value, load: Operation, work: int) -> bool | None:
    """Whether what `target` depends on in the load's block reads the load's
    value, which moving the load to `target` would make a cycle; None when
    the walk runs out of budget. The load's own state output does not count:
    moving the load hands its users its input state instead."""
    output = state_result(load)
    incoming = optional_input_state(load)
    pending = [target]
    seen: set[Value] = set()
    remaining = work
    while pending:
        value = pending.pop()
        if value in seen or value is incoming:
            continue
        seen.add(value)
        remaining -= 1
        if remaining < 0:
            return None
        owner = value.owner
        if not isinstance(owner, Operation) or owner.block is not load.block:
            continue
        if owner is load:
            if value is not output:
                return True
            continue
        pending.extend(operand.value for operand in owner.operands)
    return False


def sink_load_state(
    load: Operation,
    target: Value,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    selected: Container[Operation],
) -> bool:
    """Move an ordinary load to read at `target`, a later state of its block.

    The load's bytes must be the same at `target` (load_unchanged_at()), and
    the effects ordered after the load must all come before `target`, so
    that the load stays after them. The users of the load's output state
    then take its input state, and the load reads at `target`; the effects
    that used `target` take it joined with the load's output, so that a
    later write of its bytes still waits for the read. Readers of `target`
    stay parallel to the load. Effects already selected (`selected`) after
    `target` keep their state, which only an ordinary store of other bytes
    may; any other selected effect after `target`, a selected one before it
    (a folded load can carry data inputs the graph does not show), an edge,
    or a data dependency of `target` on the load's value, which would be a
    cycle, refuses the move. Returns whether the
    load reads at `target`.
    """
    if not unordered_load(load):
        return False
    incoming = optional_input_state(load)
    if incoming is None:
        return False
    if target is incoming:
        return True
    output = state_result(load)
    if not load_unchanged_at(load, target, layout, policy):
        return False
    if any(
        not isinstance(use, OpOperand)
        or use.owner.block is not load.block
        or use.owner in selected
        for use in output.uses
    ):
        return False
    later: list[OpOperand] = []
    for use in target.uses:
        if not isinstance(use, OpOperand):
            return False
        if unordered_load(use.owner):
            continue
        if use.owner in selected:
            # Its selected instruction keeps the state it has; that is
            # enough for a store that cannot write the load's bytes.
            if not _writes_elsewhere(use.owner, load, layout, policy):
                return False
            continue
        later.append(use)
    # load_unchanged_at() reached the load's input on every path from
    # `target`; an effect after the load that `target` does not wait for
    # would lose its order with the read.
    work = policy.move_work
    if _reads_load_after(target, load, work) is not False or not _orders_before(
        output, target, load, selected, work
    ):
        return False
    for use in list(output.uses):
        use.set(incoming)
    state_operand(load).set(target)
    block = load.block
    joined = join_states(block, (target, output))
    for use in later:
        use.set(joined)
    return True


def _writes_elsewhere(
    store: Operation, load: Operation, layout: DataLayout, policy: DisambiguationPolicy
) -> bool:
    """Whether `store` is an ordinary store the alias query keeps off the
    load's bytes."""
    if store.name is not generic_ops.I_Store:
        return False
    props = store.props(generic_ops.MemoryAccessProperties)
    if props.volatile or props.ordering is not None:
        return False
    value, destination = store.operands[0].value, store.operands[1].value
    try:
        written = layout.store_size(g.value_type(value))
        read = layout.store_size(g.value_type(load.results[0]))
    except LayoutError:
        return False
    return accesses_disjoint(
        load.operands[0].value,
        read,
        destination,
        written,
        layout,
        policy,
        load.props(generic_ops.MemoryAccessProperties),
        props,
    )


def _orders_before(
    output: Value,
    target: Value,
    load: Operation,
    selected: Container[Operation],
    work: int,
) -> bool:
    """Whether every user of the load's output state is something `target`
    waits for: walking back from `target` over states reaches each one.
    None of the effects in between may be selected: a selected load may be
    folded into an instruction with data inputs the generic graph does not
    show, which the moved load could feed."""
    users = {use.owner for use in output.uses if isinstance(use, OpOperand)}
    pending = [target]
    seen: set[Value] = set()
    remaining = work
    while pending:
        value = pending.pop()
        if value in seen or value is output:
            continue
        seen.add(value)
        remaining -= 1
        if remaining < 0:
            return False
        owner = value.owner
        if not isinstance(owner, Operation) or owner.block is not load.block:
            continue
        if owner in selected:
            return False
        users.discard(owner)
        pending.extend(
            operand.value
            for operand in owner.operands
            if operand.value.type is type_state
        )
    return not users
