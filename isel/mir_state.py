"""Read selection dependencies from generic MIR's explicit state edges.

No state is inferred from operation order. The previous effect is retained
only as a conservative filter for local folding: ordinary sibling loads may
be crossed when their explicit input states match. Contracting a load checks
both data and state dependencies before excluding its output from a join.
sink_load_state() moves an ordinary load to a later state of its block when
the shared contents query (isel/memory_disambiguate.py) shows that nothing
in between writes its bytes, so that a fold can take it there.
"""

from __future__ import annotations

from collections.abc import Container

from ir.ir import Operation, OpOperand, Value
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
from mir.mistate import optional_input_state, state_operand, state_result, type_state
from mir.state_join import STATE_JOIN, join_states


def load_fold_crosses_barrier(
    previous_effect: dict[Operation, Operation | None],
    load: Operation,
    consumer: Operation,
) -> bool:
    """Allow only pure operations and ordinary sibling reads before a user.

    Equal input states prove that intervening reads belong to the same
    parallel group. Serial loads, calls, stores and unknown effects remain
    barriers. This does not replace the data/state dependency cycle check:
    MIR operation order is not a schedule.
    """
    if consumer.block is not load.block:
        return True
    incoming = optional_input_state(load)
    assert incoming is not None
    previous = previous_effect.get(consumer)
    while previous is not load:
        if (
            previous is None
            or previous.name is not generic_ops.I_Load
            or previous.props(generic_ops.MemoryAccessProperties).ordering is not None
            or previous.props(generic_ops.MemoryAccessProperties).volatile
            or optional_input_state(previous) is not incoming
        ):
            return True
        previous = previous_effect.get(previous)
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
    pending = [
        value
        for value in data_inputs
        if value.type is not type_state and value.owner is not load
    ]
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            if value.owner is load:
                return True
            pending.extend(operand.value for operand in value.owner.operands)
    return False


def previous_effects(graph: MIFunction) -> dict[Operation, Operation | None]:
    """Index preceding effects for conservative matching, not state wiring."""
    result: dict[Operation, Operation | None] = {}
    for block in graph.blocks[:-1]:
        previous = None
        for operation in block.operations:
            if operation.name in (ARBITRARY, ARBITRARY_STATE, STATE_JOIN):
                continue
            result[operation] = previous
            if any(value.type is type_state for value in operation.results):
                previous = operation
    return result


def contract_load_state(load: Operation, consumer: Operation) -> Value | None:
    """The consumer input with a folded load replaced by that load's input."""
    reference = optional_input_state(consumer)
    assert reference is not None
    outputs = [value for value in load.results if value.type is type_state]
    if not outputs:
        return reference
    (output,) = outputs
    incoming = optional_input_state(load)
    assert incoming is not None
    pending = [reference]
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
    pending = list(retained)
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            if value.owner is load:
                return None
            pending.extend(operand.value for operand in value.owner.operands)
    return join_states(consumer.block, retained)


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
