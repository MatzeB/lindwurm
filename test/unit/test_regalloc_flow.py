from __future__ import annotations

from collections.abc import Iterable, Mapping
from dataclasses import dataclass, replace
from random import Random

import pytest

from graph.loops import compute_loopinfo, loop_regions
from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import remove_block_argument
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
    operand_constraints,
)
from mir.registers import Register, RegisterClass, RegisterUnits
from regalloc.context import AllocState, Transfer
from regalloc.deferred_spills import _emit_deferred_spills
from regalloc.entry import _demote_argument, _slot_needed_after, _yield_register
from regalloc.flow import (
    _NEVER,
    EMPTY,
    LOOP_EXIT_PENALTY,
    NO_NEXT_USE,
    FlowInfo,
    Hint,
    Summary,
    _merged,
    _seen_from,
    compute_flow,
)
from regalloc.liveness import compute_liveness
from regalloc.post import _coalesce_spill_slots
from regalloc.reconcile import reconcile_edge
from regalloc.regalloc import _seed_state
from regalloc.state import _evict_register, _stack_object
from test.unit.test_reconcile import R0 as TRACE_R0
from test.unit.test_reconcile import Trace, _context


def _register(name: str, unit: int) -> Register:
    return Register(name=name, register_units=1 << unit, asmname=name, sub_registers={})


R0 = _register("r0", 0)
R1 = _register("r1", 1)
R2 = _register("r2", 2)
R3 = _register("r3", 3)
R4 = _register("r4", 4)


def _register_class(name: str, *members: Register) -> RegisterClass:
    return RegisterClass(
        name=name,
        register_units=sum(register.register_units for register in members),
        allocatable=True,
        alignment=8,
        size_bits=64,
        members=members,
    )


CLS = _register_class("cls", R0, R1, R2, R3)
OTHER = _register_class("other", R4)


@dataclass(slots=True, unsafe_hash=True)
class _ClobberProperties(MIOperationProperties):
    clobbers: RegisterUnits = 0


USE = mioperation_name("use", "use", MIOperationProperties, ())
DEFINE = mioperation_name("define", "define", MIOperationProperties, ())
CALL = mioperation_name("call", "call", _ClobberProperties, (MI_CLOBBERS,))
BRANCH = mioperation_name(
    "branch",
    "branch",
    MIOperationProperties,
    (TERMINATOR,),
    control_flow=ControlFlowShape.JUMP,
)


def _function(
    graph: Mapping[str, tuple[str, ...]],
) -> tuple[MIFunction, dict[str, Block]]:
    """A function with one terminator per block, branching as `graph` says."""
    function = MIFunction(container=None)
    blocks = {name: Block(parent=function) for name in graph}
    function.blocks.extend(blocks.values())
    for name, successors in graph.items():
        block = blocks[name]
        set_value_name(block, name)
        terminator = Operation(BRANCH, block, MIOperationProperties())
        block.operations.append(terminator)
        for successor in successors:
            block.add_successor(blocks[successor])
    return function, blocks


def _use(block: Block, *values: Value, fixed: Register | None = None) -> Operation:
    """Read `values` in front of the terminator; the last one in `fixed`."""
    operation = Operation(USE, block, MIOperationProperties())
    for index, value in enumerate(values):
        if fixed is not None and index == len(values) - 1:
            add_mi_operand(operation, FixedRegisterOperand(fixed), value)
        else:
            add_mi_operand(operation, RegisterClassOperand(CLS), value)
    block.operations.insert(len(block.operations) - 1, operation)
    return operation


def _define(block: Block, register_class: RegisterClass = CLS) -> Value:
    operation = Operation(DEFINE, block, MIOperationProperties())
    block.operations.insert(len(block.operations) - 1, operation)
    return operation.add_result(RegisterClassResult(register_class))


def _call(block: Block, *registers: Register) -> Operation:
    clobbers = 0
    for register in registers:
        clobbers |= register.register_units
    operation = Operation(CALL, block, _ClobberProperties(clobbers=clobbers))
    block.operations.insert(len(block.operations) - 1, operation)
    return operation


def _argument(block: Block, register_class: RegisterClass = CLS) -> Value:
    return block.add_argument(RegisterClassResult(register_class))


def _flow(function: MIFunction) -> FlowInfo:
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return compute_flow(function, compute_liveness(set(), function), loops)


def test_displaced_demoted_phi_is_filled_by_its_incoming_transfers() -> None:
    function, blocks = _function({"entry": ("join",), "join": ()})
    source = _argument(blocks["entry"])
    argument = _argument(blocks["join"])
    edge = blocks["entry"].outs[0]
    edge.add_operand(source)
    trace = Trace()
    context = _context(trace)
    context.value_order[argument] = 0
    _demote_argument(context, blocks["join"], argument)
    assert context.pending_transfers[edge][0].target is argument
    # A later boundary drops a register copy of this memory-defined value.
    _yield_register(context, AllocState(), argument)
    _emit_deferred_spills(context, function)
    assert not trace.emitted  # In particular, no store from the removed phi.


def test_fixed_value_lookahead_includes_clobbers_of_its_copy_registers() -> None:
    function, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = block.add_argument(FixedRegisterResult(R0))
    _call(block, R1, R2)
    _use(block, value, fixed=R0)
    loops = compute_loopinfo(block, predecessor_blocks, successor_blocks)
    liveness = compute_liveness(set(), function)
    pinned = compute_flow(function, liveness, loops).cursor(block).lookahead(value)
    movable = (
        compute_flow(function, liveness, loops, copy_register_class=lambda _: CLS)
        .cursor(block)
        .lookahead(value)
    )
    assert pinned.may_clobber == 0
    assert movable.may_clobber == R1.register_units | R2.register_units
    assert movable.local_before_use == movable.may_clobber
    assert movable.desired_register is R0


def test_cursor_passes_old_uses_and_ignores_inserted_operations() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = _argument(block)
    first = _use(block, value, value)
    _define(block)
    middle = _define(block).owner
    assert isinstance(middle, Operation)
    _define(block)
    _use(block, value, fixed=R2)
    cursor = _flow(fn).cursor(block)
    cursor.move(first)
    assert cursor.lookahead(value).distance == 0
    cursor.move(middle)
    assert cursor.lookahead(value).distance == 2
    inserted = _use(block, value, fixed=R0)
    cursor.move(inserted)
    assert cursor.lookahead(value).distance == 2
    assert cursor.lookahead(value).desired_register is R2


def test_repeated_clobbers_share_a_suffix_until_the_next_read() -> None:
    function, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = _argument(block)
    _call(block, R0)
    last = _call(block, R0, R1)
    first_read = _use(block, value, fixed=R2)
    _call(block, R0)
    _call(block, R0)
    _use(block, value, fixed=R1)
    flow = _flow(function)
    positions, _ = flow.blocks[block].suffixes[value]
    assert len(positions) == 4  # Two reads and one clobber before each.
    cursor = flow.cursor(block)
    assert cursor.lookahead(value).distance == 2
    assert (
        cursor.lookahead(value).local_before_use
        == R0.register_units | R1.register_units
    )
    cursor.move(last)
    assert cursor.lookahead(value).distance == 1
    cursor.move(first_read)
    assert cursor.lookahead(value).local_before_use == 0
    assert cursor.lookahead(value).desired_register is R2


def test_phi_transfer_is_separate_from_instruction_use_and_is_snapshotted() -> None:
    fn, blocks = _function({"entry": ("exit",), "exit": ()})
    source = _argument(blocks["entry"])
    target = _argument(blocks["exit"])
    edge = blocks["entry"].outs[0]
    edge.add_operand(source)
    _define(blocks["exit"])
    _use(blocks["exit"], target, fixed=R1)
    cursor = _flow(fn).cursor(blocks["entry"])

    remove_block_argument(target)
    ahead = cursor.lookahead(source)
    assert ahead.transfer == 4
    assert ahead.distance == 2
    assert ahead.desired_register is R1


def test_successor_clobber_union_is_not_an_inevitable_eviction() -> None:
    fn, blocks = _function({"entry": ("hot", "cold"), "hot": (), "cold": ()})
    value = _argument(blocks["entry"])
    _use(blocks["hot"], value)
    call = _call(blocks["cold"], R0)
    use = _use(blocks["cold"], value)
    flow = _flow(fn)
    ahead = flow.cursor(blocks["entry"]).lookahead(value)
    assert ahead.may_clobber == R0.register_units
    assert ahead.local_before_use == 0
    cold = flow.cursor(blocks["cold"])
    cold.move(call)
    assert cold.lookahead(value).local_before_use == R0.register_units
    cold.move(use)
    assert cold.lookahead(value).may_clobber == 0


def test_fixed_read_conflicts_exclude_the_reader_and_other_register_classes() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    first, second, other = _argument(block), _argument(block), _argument(block, OTHER)
    _use(block, first, fixed=R1)
    _use(block, second, other)
    flow = _flow(fn).cursor(block)
    assert flow.lookahead(first).may_clobber == 0
    assert flow.lookahead(first).desired_register is R1
    assert flow.lookahead(second).local_before_use == R1.register_units
    assert flow.lookahead(other).may_clobber == 0


def test_terminator_result_is_defined_after_its_clobbers_and_before_edge_read() -> None:
    fn, blocks = _function({"entry": ("exit",), "exit": ()})
    block = blocks["entry"]
    term = block.terminator()
    term.name = CALL
    term.properties = _ClobberProperties(clobbers=R0.register_units)
    result = term.add_result(RegisterClassResult(CLS))
    blocks["exit"].add_argument(FixedRegisterResult(R0))
    block.outs[0].add_operand(result)
    flow = _flow(fn)
    ahead = flow.cursor(block).lookahead(result)
    assert ahead.may_clobber == 0
    assert ahead.desired_register is R0
    assert ahead.next_use == 4
    assert result not in flow.entries[block]


def test_long_tied_chain_is_iterative() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = original = _argument(block)
    for _ in range(1500):
        operation = _use(block, value)
        operand_constraints(operation)[0] = RegisterClassOperand(CLS, tied_to=0)
        value = operation.add_result(RegisterClassResult(CLS, tied_to=0))
    _use(block, value, fixed=R3)
    cursor = _flow(fn).cursor(block)
    assert cursor.lookahead(original).desired_register is R3
    for operation in block.operations:
        cursor.move(operation)
        for result in operation.results:
            assert cursor.lookahead(result).desired_register is R3


def test_changed_exit_reaches_the_values_tied_to_it() -> None:
    fn, blocks = _function({"entry": ("loop",), "loop": ("loop", "exit"), "exit": ()})
    loop = blocks["loop"]
    wanted, tied = _argument(loop), _argument(loop)
    blocks["entry"].outs[0].add_operand(_argument(blocks["entry"]))
    blocks["entry"].outs[0].add_operand(_argument(blocks["entry"]))
    _use(blocks["exit"], wanted, fixed=R2)
    value = tied
    for _ in range(2):
        operation = _use(loop, value)
        operand_constraints(operation)[0] = RegisterClassOperand(CLS, tied_to=0)
        value = operation.add_result(RegisterClassResult(CLS, tied_to=0))
    # Only the back edge says that the tied chain ends in R2, after the
    # first visit of the loop.
    loop.outs[0].add_operand(value)
    loop.outs[0].add_operand(tied)
    flow = _flow(fn)
    ahead = flow.cursor(loop).lookahead(tied)
    assert ahead.desired_register is R2
    # Two rounds of two uses and the branch, then the read past the loop.
    assert ahead.hints[0].distance == 2 * 3 * 4 + 4 * LOOP_EXIT_PENALTY + 1
    assert ahead.distance == 0


def test_parallel_edges_pass_their_own_values() -> None:
    fn, blocks = _function({"entry": ("exit", "exit"), "exit": ()})
    entry, exit_block = blocks["entry"], blocks["exit"]
    first, second, through = _argument(entry), _argument(entry), _argument(entry)
    target = _argument(exit_block)
    entry.outs[0].add_operand(first)
    entry.outs[1].add_operand(second)
    _use(exit_block, through)
    _call(exit_block, R0)
    _use(exit_block, target, fixed=R1)
    cursor = _flow(fn).cursor(entry)
    ahead = cursor.lookahead(first)
    assert ahead == cursor.lookahead(second)
    assert ahead.desired_register is R1
    assert ahead.transfer == 4
    assert cursor.lookahead(through).distance == 1


def test_closed_cycle_converges_and_liveness_reaches_its_predecessor() -> None:
    fn, blocks = _function({"entry": ("loop",), "loop": ("loop",)})
    value = _argument(blocks["entry"])
    _use(blocks["loop"], value, fixed=R2)
    live = compute_liveness(set(), fn)
    assert value in live[blocks["entry"]].live_out
    flow = _flow(fn)
    assert flow.cursor(blocks["entry"]).lookahead(value).desired_register is R2


def test_phi_clobbers_do_not_extend_the_source_register_lifetime() -> None:
    fn, blocks = _function({"entry": ("exit",), "exit": ()})
    value = _argument(blocks["entry"])
    target = _argument(blocks["exit"])
    blocks["entry"].outs[0].add_operand(value)
    _call(blocks["exit"], R0)
    _use(blocks["exit"], target)
    flow = _flow(fn)
    assert flow.cursor(blocks["entry"]).lookahead(value).may_clobber == 0
    assert (
        flow.cursor(blocks["entry"]).lookahead(value).affinity_clobbers
        == R0.register_units
    )
    assert (
        flow.cursor(blocks["exit"]).lookahead(target).may_clobber == R0.register_units
    )


@pytest.mark.parametrize("overlap", [False, True])
def test_phi_slot_coalescing_checks_the_whole_live_range(overlap: bool) -> None:
    fn, blocks = _function({"entry": ("loop",), "loop": ("loop", "exit"), "exit": ()})
    initial = _argument(blocks["entry"])
    argument = _argument(blocks["loop"])
    blocks["entry"].outs[0].add_operand(initial)
    operation = _use(blocks["loop"], argument)
    result = operation.add_result(RegisterClassResult(CLS))
    if overlap:
        _use(blocks["loop"], argument)
    blocks["loop"].outs[0].add_operand(result)
    _use(blocks["exit"], result)
    ctx = _context(Trace())
    ctx.liveness = compute_liveness(set(), fn)
    _coalesce_spill_slots(ctx, fn)
    assert (ctx.spill_leader[argument] is ctx.spill_leader[result]) == (not overlap)


def test_slot_group_merge_checks_more_than_its_edge_endpoints() -> None:
    fn, blocks = _function({"entry": ("exit",), "exit": ()})
    source = _argument(blocks["entry"])
    first, second = _argument(blocks["exit"]), _argument(blocks["exit"])
    edge = blocks["entry"].outs[0]
    edge.add_operand(source)
    edge.add_operand(source)
    _use(blocks["exit"], first, second)
    ctx = _context(Trace())
    ctx.liveness = compute_liveness(set(), fn)
    _coalesce_spill_slots(ctx, fn)
    assert ctx.spill_leader[first] is ctx.spill_leader[source]
    assert ctx.spill_leader[first] is not ctx.spill_leader[second]


def test_coalesced_memory_edge_needs_no_load_or_store() -> None:
    trace = Trace()
    ctx = _context(trace)
    source, target = trace.value("source"), trace.value("target")
    ctx.spill_leader[target] = source
    _stack_object(ctx, source)
    _, blocks = _function({"entry": ()})
    reconcile_edge(
        ctx,
        AllocState(in_memory={source}),
        AllocState(in_memory={target}),
        [Transfer(source, target)],
        blocks["entry"].terminator(),
    )
    assert not trace.emitted


@pytest.mark.parametrize(
    ("phi", "shared", "already_stored"),
    [
        (False, True, True),
        (True, True, True),
        (True, False, False),
        (True, False, True),
    ],
)
def test_register_match_also_supplies_required_stack_copy(
    phi: bool, shared: bool, already_stored: bool
) -> None:
    # The target wants the value in its register and in a slot. A slot the
    # value has filled already serves; an argument's slot of its own takes a
    # store on the edge, whether or not the value's slot is filled. A slot
    # the value has yet to fill is left to deferred placement, the test
    # below.
    trace = Trace()
    ctx = _context(trace)
    value = trace.value("value", R0)
    target = trace.value("argument", R0) if phi else value
    if shared:
        ctx.spill_leader[target] = value
    slot = _stack_object(ctx, value)
    _, blocks = _function({"entry": ()})
    reconcile_edge(
        ctx,
        AllocState(
            register={value: R0}, in_memory={value} if already_stored else set()
        ),
        AllocState(register={target: R0}, in_memory={target}),
        [Transfer(value, target)],
        blocks["entry"].terminator(),
    )
    if shared:
        assert not trace.emitted
        assert ctx.spill_infos[target] is slot
    else:
        own = ctx.spill_infos[target]
        assert own is not slot
        assert trace.emitted == [f"store {trace.slot(own)}, %value:$r0"]


def test_deferred_edge_store_records_where_the_slot_is_needed() -> None:
    # The edge that brings a value in its register into a block that has
    # it in memory does not store; it is one more place the slot is needed
    # by, for deferred placement.
    trace = Trace()
    ctx = _context(trace)
    value = trace.value("value", R0)
    _stack_object(ctx, value)
    _, blocks = _function({"entry": ()})
    terminator = blocks["entry"].terminator()
    reconcile_edge(
        ctx,
        AllocState(register={value: R0}),
        AllocState(register={value: R0}, in_memory={value}),
        [Transfer(value, value)],
        terminator,
    )
    assert not trace.emitted
    assert value in ctx.displaced
    assert len(ctx.displaced_edges[value]) == 1
    assert ctx.displaced_edges[value][0].insertion_point() is terminator
    # The same for a block argument that shares the slot of what the edge
    # passes it: the slot is the passed value's own.
    shared = trace.value("shared", R0)
    ctx.spill_leader[shared] = value
    reconcile_edge(
        ctx,
        AllocState(register={value: R0}),
        AllocState(register={shared: R0}, in_memory={shared}),
        [Transfer(value, shared)],
        terminator,
    )
    assert not trace.emitted
    assert len(ctx.displaced_edges[value]) == 2
    assert ctx.spill_infos[shared] is ctx.spill_infos[value]
    # An argument with a slot of its own is filled on the edge: that store
    # moves the value into another slot.
    other = trace.value("other", R0)
    reconcile_edge(
        ctx,
        AllocState(register={value: R0}),
        AllocState(register={other: R0}, in_memory={other}),
        [Transfer(value, other)],
        terminator,
    )
    assert len(trace.emitted) == 1
    assert trace.emitted[0].startswith("store ")


def test_register_match_records_deferred_stack_requirement() -> None:
    trace = Trace()
    ctx = _context(trace)
    value = trace.value("value", R0)
    ctx.displaced.add(value)
    _stack_object(ctx, value)
    _, blocks = _function({"entry": ()})
    terminator = blocks["entry"].terminator()
    reconcile_edge(
        ctx,
        AllocState(register={value: R0}),
        AllocState(register={value: R0}, in_memory={value}),
        [Transfer(value, value)],
        terminator,
    )
    # A register-only predecessor of a register+memory join needs a store
    # even though no register move is required. Deferred placement must see
    # this edge, or a later eviction may reload an uninitialized slot.
    assert not trace.emitted
    assert len(ctx.displaced_edges[value]) == 1
    assert ctx.displaced_edges[value][0].insertion_point() is terminator


def test_memory_phi_supplies_both_register_and_distinct_stack_slot() -> None:
    trace = Trace()
    ctx = _context(trace)
    source, target = trace.value("source"), trace.value("target", TRACE_R0)
    source_slot = _stack_object(ctx, source)
    target_slot = _stack_object(ctx, target)
    _, blocks = _function({"entry": ()})
    reconcile_edge(
        ctx,
        AllocState(in_memory={source}),
        AllocState(register={target: TRACE_R0}, in_memory={target}),
        [Transfer(source, target)],
        blocks["entry"].terminator(),
    )
    assert len(trace.emitted) == 3
    assert trace.emitted[0].endswith(f", {trace.slot(source_slot)}")
    assert trace.emitted[1].startswith(f"store {trace.slot(target_slot)}, ")
    assert trace.emitted[2].endswith(f", {trace.slot(source_slot)}")


def test_eviction_prices_existing_stack_copy_before_next_use_distance() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    near, far = _argument(block), _argument(block)
    use = _use(block, near)
    _define(block)
    _use(block, far)
    ctx = _context(Trace())
    flow = _flow(fn)
    state = _seed_state(
        ctx,
        block,
        AllocState(register={near: R0, far: R1}, in_memory={near}),
        flow.cursor(block),
    )
    register = _evict_register(state, CLS, use, set())
    assert register is R0
    assert far in state.register


def test_self_phi_still_records_an_edge_transfer() -> None:
    fn, blocks = _function({"entry": ("loop",), "loop": ("loop",)})
    source = _argument(blocks["entry"])
    argument = _argument(blocks["loop"])
    blocks["entry"].outs[0].add_operand(source)
    blocks["loop"].outs[0].add_operand(argument)
    _use(blocks["loop"], argument)
    ahead = _flow(fn).cursor(blocks["loop"]).lookahead(argument)
    assert ahead.transfer == 8


def test_phi_clobber_preference_propagates_around_loop() -> None:
    fn, blocks = _function(
        {
            "entry": ("header",),
            "header": ("body",),
            "body": ("header", "exit"),
            "exit": (),
        }
    )
    initial = _argument(blocks["entry"])
    header = _argument(blocks["header"])
    body = _argument(blocks["body"])
    blocks["entry"].outs[0].add_operand(initial)
    blocks["header"].outs[0].add_operand(header)
    blocks["body"].outs[0].add_operand(body)
    _use(blocks["header"], header)
    _call(blocks["body"], R0, R1)
    _use(blocks["body"], body)
    ahead = _flow(fn).cursor(blocks["header"]).lookahead(header)
    assert ahead.may_clobber == 0
    assert ahead.local_before_use == 0
    assert ahead.affinity_clobbers == R0.register_units | R1.register_units


def test_slot_cost_keeps_first_pending_edge_order(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    function, blocks = _function(
        {
            "entry": ("head",),
            "head": ("big", "a", "b"),
            "big": ("head",),
            "a": ("head",),
            "b": ("head",),
        }
    )
    head = blocks["head"]
    source = _argument(blocks["entry"])
    first, second = _argument(head), _argument(head)
    big = blocks["big"]
    arbitrary = Operation(ARBITRARY, big, ArbitraryProperties(CLS))
    big.operations.insert(0, arbitrary)
    unused = arbitrary.add_result(RegisterClassResult(CLS))
    for edge in head.ins:
        edge.add_operand(unused if edge.source is big else source)
        edge.add_operand(source)
    ctx = _context(Trace())
    ctx.flow = _flow(function)
    ctx.loop_members = loop_regions(ctx.flow.loops.root)
    _demote_argument(ctx, head, first)
    _demote_argument(ctx, head, second)
    # The first demotion skipped the big edge. Its weight comes last,
    # so the other two contributions survive rounding. Entry never counts.
    monkeypatch.setattr(
        "regalloc.entry._edge_weight",
        lambda _ctx, edge: float(2**53) if edge.source is big else 1.0,
    )
    assert _slot_needed_after(ctx, head, source, second) == (float(2**53 + 2), 0.0)


def _eager_merge(old: Summary, path: Summary, distance: int) -> Summary:
    """Move every position eagerly, then join the two complete summaries."""
    nearest = min(old.next_use, min(_NEVER, path.next_use + distance))
    transfer = min(old.transfer, min(_NEVER, path.transfer + distance))
    hints = list(old.hints)
    hints.extend(
        Hint(h.register, min(_NEVER, h.distance + distance), h.weight)
        for h in path.hints
    )
    best = {}
    for hint in sorted(hints, key=lambda h: (-h.weight, h.distance)):
        best.setdefault(hint.register, hint)
    return Summary(
        nearest,
        transfer,
        max(old.use_weight, path.use_weight),
        old.may_clobber | path.may_clobber,
        old.affinity_clobbers | path.affinity_clobbers,
        0,
        tuple(sorted(best.values(), key=lambda h: h.register.name)),
    )


def _check_eager_flow(actual: FlowInfo) -> None:
    """Use the same local events, but sweep every value and edge to convergence."""
    blocks = {
        b: replace(data, incoming=[], suffixes={}, defined_hints={}, at_exit={})
        for b, data in actual.blocks.items()
    }
    reference = FlowInfo(blocks, {b: {} for b in blocks}, actual.loops)
    reference.connect()
    changed = True
    while changed:
        changed = False
        for block, data in blocks.items():
            for value in data.results_first(
                (*data.events, *data.live_in, *data.arguments)
            ):
                summary = (
                    data.walk(value)
                    if value in data.events
                    else data.at_exit.get(value, EMPTY)
                )
                if summary == EMPTY or (
                    value not in data.live_in and value not in data.arguments
                ):
                    continue
                reference.entries[block][value] = summary
                for edge in data.incoming:
                    path = summary
                    sources: Iterable[Value] = (value,)
                    if value not in data.live_in:
                        sources = edge.transfers.get(value, ())
                        path = replace(path, transfer=_NEVER, may_clobber=0)
                        if isinstance(value.type, FixedRegisterResult):
                            path = replace(path, next_use=_NEVER, use_weight=0.0)
                    for source in sources:
                        exits = edge.source.at_exit
                        old = exits.get(source, EMPTY)
                        merged = _eager_merge(old, path, edge.distance)
                        if merged != old:
                            exits[source] = merged
                            changed = True
    for block, data in blocks.items():
        assert data.at_exit == actual.blocks[block].at_exit
        assert reference.entries[block] == actual.entries[block]
        assert data.suffixes == actual.blocks[block].suffixes


def test_flow_matches_eager_sweeps_on_random_graphs() -> None:
    rng = Random(4711)  # noqa: S311 -- reproducible CFGs
    for trial in range(40):
        names = list("abcdef")
        graph = {"entry": ("a", "b") if trial % 2 else ("a",)}
        for i, name in enumerate(names):
            graph[name] = (
                *names[i + 1 : i + 2],
                *rng.choices(names, k=rng.randrange(3)),
            )
        # Every odd trial includes a cycle with two independent entries.
        graph["b"] += ("a",)
        function, blocks = _function(graph)
        live = [_argument(blocks["entry"]) for _ in range(3)]
        for name in names:
            block = blocks[name]
            arg = (
                _argument(block)
                if rng.randrange(2)
                else block.add_argument(FixedRegisterResult(R2))
            )
            values = [*live, arg]
            for _ in range(rng.randrange(4)):
                reg = rng.choice(CLS.members)
                kind = rng.randrange(4)
                if kind == 0:
                    _call(block, reg)
                elif kind == 1:
                    tied = _use(block, rng.choice(values))
                    operand_constraints(tied)[0] = RegisterClassOperand(CLS, tied_to=0)
                    values.append(tied.add_result(RegisterClassResult(CLS, tied_to=0)))
                else:
                    _use(block, rng.choice(values), fixed=reg)
            for edge in block.outs:
                edge.add_operand(rng.choice(values))
        for edge in blocks["entry"].outs:
            edge.add_operand(rng.choice(live))
        _check_eager_flow(_flow(function))


def test_flow_saturates_before_moving_to_a_cursor() -> None:
    old = Summary(hints=(Hint(R0, _NEVER, 1.0),))
    path = Summary(_NEVER - 1, _NEVER - 2, hints=(Hint(R0, _NEVER - 1, 1.0),))
    merged = _merged(old, path.next_use, path.transfer, 0.0, 0, 0, path.hints, 4)
    assert merged == _eager_merge(old, path, 4)
    assert _seen_from(merged, 4) == old
    assert merged.distance == NO_NEXT_USE
