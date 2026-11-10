from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass

import pytest

from graph.loops import compute_loopinfo
from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import remove_block_argument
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
from mir.register import Register, RegisterClass, RegisterUnits
from regalloc.flow import FlowInfo, compute_flow
from regalloc.liveness import compute_liveness
from regalloc.regalloc import (
    AllocState,
    Transfer,
    _coalesce_spill_slots,
    _demote_argument,
    _emit_deferred_spills,
    _evict_register,
    _seed_state,
    _stack_object,
    _yield_register,
    reconcile_edge,
)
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


@pytest.mark.parametrize("phi", [False, True])
@pytest.mark.parametrize("already_stored", [False, True])
def test_register_match_also_supplies_required_stack_copy(
    phi: bool, already_stored: bool
) -> None:
    trace = Trace()
    ctx = _context(trace)
    value = trace.value("value", R0)
    target = trace.value("argument", R0) if phi else value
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
    assert trace.emitted == (
        [] if already_stored else [f"store {trace.slot(slot)}, %value:$r0"]
    )
    assert ctx.spill_infos[target] is slot


def test_deferred_edge_store_records_where_the_slot_is_needed() -> None:
    # defer-edge-stores: the edge that brings a value in its register into
    # a block that has it in memory does not store; it is one more place
    # the slot is needed by, for deferred placement.
    trace = Trace()
    ctx = _context(trace)
    ctx.experiments = frozenset({"defer-edge-stores"})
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
    # An argument with a slot of its own is filled on the edge, as without
    # the experiment: that store moves the value into another slot.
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


@dataclass(slots=True)
class _Folds:
    """A target's `folds_reload` that folds every operand of `operations`."""

    operations: list[Operation]

    def __call__(self, operation: Operation, _index: int) -> bool:
        return any(operation is other for other in self.operations)


def _flow_folding(function: MIFunction, *operations: Operation) -> FlowInfo:
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return compute_flow(
        function,
        compute_liveness(set(), function),
        loops,
        folds_reload=_Folds(list(operations)),
    )


def test_reload_is_the_next_use_without_folds() -> None:
    fn, blocks = _function({"entry": ("next",), "next": ()})
    value = _argument(blocks["entry"])
    _define(blocks["entry"])
    _use(blocks["entry"], value)
    _use(blocks["next"], value, fixed=R1)
    for block in blocks.values():
        ahead = _flow(fn).cursor(block).lookahead(value)
        assert ahead.next_reload == ahead.next_use
        assert ahead.reload_weight == ahead.use_weight


def test_folded_read_leaves_the_reload_to_the_next_read() -> None:
    fn, blocks = _function({"entry": ("next",), "next": ()})
    value = _argument(blocks["entry"])
    folded = _use(blocks["entry"], value)
    _define(blocks["next"])
    _use(blocks["next"], value)
    ahead = _flow_folding(fn, folded).cursor(blocks["entry"]).lookahead(value)
    assert ahead.distance == 0
    # Past the fold and the branch, behind the definition of the next block.
    assert ahead.reload_distance == 3
    assert ahead.reload_weight == 1.0


def test_value_only_read_by_folds_needs_no_reload() -> None:
    fn, blocks = _function({"entry": ("next",), "next": ("last",), "last": ()})
    value = _argument(blocks["entry"])
    folded = _use(blocks["next"], value), _use(blocks["last"], value)
    ahead = _flow_folding(fn, *folded).cursor(blocks["entry"]).lookahead(value)
    assert ahead.use_weight == 1.0
    assert ahead.reload_weight == 0.0
    assert ahead.reload_distance > ahead.distance


def test_loop_reading_by_folds_takes_the_register_at_its_header() -> None:
    fn, blocks = _function({"entry": ("loop",), "loop": ("loop", "exit"), "exit": ()})
    value, unread = _argument(blocks["entry"]), _argument(blocks["entry"])
    folded = _use(blocks["loop"], value), _use(blocks["exit"], unread)
    flow = _flow_folding(fn, *folded)
    # Folds do not count for what the loop reads, from the edges into it.
    for name in ("entry", "loop"):
        ahead = flow.blocks[blocks[name]].at_exit[value]
        assert ahead.next_reload == ahead.next_use
        assert ahead.reload_weight == 1.0
    assert flow.cursor(blocks["entry"]).lookahead(unread).reload_weight == 0.0


def test_read_before_another_in_its_block_takes_the_reload() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = _argument(block)
    first = _use(block, value)
    _use(block, value)
    ahead = _flow_folding(fn, first).cursor(block).lookahead(value)
    assert ahead.reload_distance == 0
    assert ahead.reload_weight == 1.0


def test_value_read_twice_by_one_operation_does_not_fold() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = _argument(block)
    twice = _use(block, value, value)
    ahead = _flow_folding(fn, twice).cursor(block).lookahead(value)
    assert ahead.reload_distance == 0
    assert ahead.reload_weight == 1.0


def test_fixed_read_does_not_fold() -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    value = _argument(block)
    fixed = _use(block, value, fixed=R1)
    ahead = _flow_folding(fn, fixed).cursor(block).lookahead(value)
    assert ahead.reload_distance == 0
    assert ahead.reload_weight == 1.0


@pytest.mark.parametrize("experiment", [False, True])
def test_eviction_prefers_the_value_whose_next_read_folds(experiment: bool) -> None:
    fn, blocks = _function({"entry": ()})
    block = blocks["entry"]
    near, far = _argument(block), _argument(block)
    first = _define(block).owner
    assert isinstance(first, Operation)
    folded = _use(block, near)
    _define(block)
    _use(block, far)
    ctx = _context(Trace())
    if experiment:
        ctx.experiments = frozenset({"folded-reads"})
        flow = _flow_folding(fn, folded)
    else:
        flow = _flow(fn)
    state = _seed_state(
        ctx,
        block,
        AllocState(register={near: R0, far: R1}, in_memory={near, far}),
        flow.cursor(block),
    )
    register = _evict_register(state, CLS, first, set())
    # The nearer read wants its register back sooner, unless it reads the slot.
    assert register is (R0 if experiment else R1)


def test_fold_on_the_longer_way_round_a_loop_settles() -> None:
    fn, blocks = _function(
        {
            "entry": ("header",),
            "header": ("long", "short"),
            "long": ("latch",),
            "short": ("latch",),
            "latch": ("header", "exit"),
            "exit": (),
        }
    )
    value = _argument(blocks["entry"])
    for _ in range(3):
        _define(blocks["long"])
    folded = _use(blocks["long"], value)
    # The back edge is nearer than the fold: what it asks of the value must
    # not depend on how far its own answer is.
    flow = _flow_folding(fn, folded)
    for name in ("entry", "latch"):
        ahead = flow.blocks[blocks[name]].at_exit[value]
        assert ahead.next_reload == ahead.next_use
        assert ahead.reload_weight == 1.0
