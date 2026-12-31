"""The value flow check of AArch64 allocation (regalloc/check.py): a load of
an incoming stack argument the allocator recreates is that argument, and
only that one; an inserted 32-bit copy stands for an original one of the
same value."""

from __future__ import annotations

from copy import copy
from io import StringIO

from aarch64.driver import AARCH64_DRIVER, AArch64Options
from aarch64.gen import instructions as i
from aarch64.regalloc import VALUE_FLOW, aarch64_allocate_registers
from aarch64.stack import (
    STACK_LOAD,
    StackProperties,
    make_spill_slot,
    reload,
    spill,
)
from ir.ir import Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationProperties,
    add_mi_operand,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.mistate import input_state, state_result
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name
from regalloc.check import (
    SlotLoad,
    SlotStore,
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from scheduler.schedule import schedule_function

# %i and %j arrive on the stack and are read again after the calls; %p
# lives across the second call in a spill slot.
SOURCE = """target triple = "aarch64-unknown-linux-gnu"
declare void @g()
define i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g,
              i64 %h, i64 %i, i64 %j) nounwind {
  %1 = add i64 %i, %j
  %2 = icmp eq i64 %1, %a
  br i1 %2, label %x, label %y
x:
  call void @g()
  br label %y
y:
  %p = phi i64 [ %b, %x ], [ %1, %0 ]
  call void @g()
  %3 = add i64 %p, %i
  %4 = xor i64 %3, %j
  ret i64 %4
}
"""


def _allocated(source: str = SOURCE) -> tuple[MIFunction, ValueFlowSnapshot]:
    """`@f` after allocation, and its value flow before."""
    module = parse(StringIO(source), resolve_target=resolve_target)
    assert module is not None
    scheduled: list[MIFunction] = []
    run_ctx = PassRunContext(stop_after=pass_name(schedule_function))

    def capture(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(schedule_function):
            assert isinstance(value, MIFunction)
            scheduled.append(value)

    run_ctx.hooks_after.append(capture)
    ctx = CGContext(
        StringIO(),
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(),
        pass_context=run_ctx,
    )
    index = next(k for k, fn in enumerate(module.functions) if fn.name == "f")
    cg_function(ctx, module.functions[index], index)
    (function,) = scheduled
    snapshot = snapshot_value_flow(function, VALUE_FLOW)
    aarch64_allocate_registers(function)
    return function, snapshot


def _operations(function: MIFunction) -> list[Operation]:
    return [op for block in function.blocks for op in block.operations]


def _incoming_loads(function: MIFunction) -> list[Operation]:
    return [
        op
        for op in _operations(function)
        if op.name is STACK_LOAD
        and op.props(StackProperties).slot.incoming_offset is not None
    ]


def test_recreated_incoming_argument_is_accepted() -> None:
    function, snapshot = _allocated()
    slots = [op.props(StackProperties).slot for op in _incoming_loads(function)]
    # Both arguments are loaded again after the calls.
    assert len(slots) > len(set(slots)) == 2
    assert check_value_flow(function, snapshot, VALUE_FLOW) == []


def test_load_of_another_incoming_slot_is_reported() -> None:
    function, snapshot = _allocated()
    loads = _incoming_loads(function)
    first, second = dict.fromkeys(op.props(StackProperties).slot for op in loads)
    # A load after the calls reads %j's slot where %i was loaded before.
    recreated = [op for op in loads if op.props(StackProperties).slot is first][-1]
    recreated.props(StackProperties).slot = second
    errors = check_value_flow(function, snapshot, VALUE_FLOW)
    assert errors
    assert "holding nothing known" in errors[0]


def test_load_of_a_narrower_incoming_slot_is_reported() -> None:
    function, snapshot = _allocated()
    loads = _incoming_loads(function)
    slot = loads[-1].props(StackProperties).slot
    assert isinstance(slot, StackObject)
    narrow = StackObject(4, 4)
    narrow.incoming_offset = slot.incoming_offset
    loads[-1].props(StackProperties).slot = narrow
    assert check_value_flow(function, snapshot, VALUE_FLOW)


def test_reload_without_store_is_reported() -> None:
    function, snapshot = _allocated()
    reloaded = {
        kind.slot
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW.classify(op), SlotLoad)
    }
    store = next(
        op
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW.classify(op), SlotStore)
        and kind.slot in reloaded
        # A spill of the allocator, not the save of LR before it.
        and op not in snapshot.operation_names
    )
    # Whatever its state ordered follows the store's own input state.
    replace_uses_with(state_result(store), input_state(store))
    invalidate_operation(store)
    errors = check_value_flow(function, snapshot, VALUE_FLOW)
    assert errors
    assert "no store to the slot on the path" in "\n".join(errors)


# %z is an original 32-bit copy of %a, read whole by the add and the return.
ZEXT = """target triple = "aarch64-unknown-linux-gnu"
declare void @g(i64)
define i64 @f(i32 %a, i64 %b) nounwind {
  %z = zext i32 %a to i64
  %s = add i64 %z, %b
  call void @g(i64 %s)
  ret i64 %z
}
"""


def test_inserted_narrow_copy_stands_for_the_original() -> None:
    """hoist_edge_moves merges equal copies on the edges of a branch into
    one: an inserted `mov w23, w25` may then feed the readers of an
    original `mov w23, w25` (mafft's Fgetlag). Both compute the same."""
    function, snapshot = _allocated(ZEXT)
    (original,) = (
        op
        for op in _operations(function)
        if op.name is i.I_ORRWrs and op in snapshot.operation_names
    )
    block = original.block
    props = copy(original.props(MIOperationProperties))
    props.operand_constraints = []
    inserted = Operation(original.name, block, props)
    for constraint, operand in zip(
        operand_constraints(original), original.operands, strict=True
    ):
        assert constraint is not None
        add_mi_operand(inserted, constraint, operand.value)
    result = inserted.add_result(original.results[0].type)
    block.operations.insert(block.operations.index(original), inserted)
    replace_uses_with(original.results[0], result)
    invalidate_operation(original)
    assert check_value_flow(function, snapshot, VALUE_FLOW) == []


def test_argument_slot_is_not_its_zero_extending_copy() -> None:
    """An incoming `i32` may carry anything in its upper half, its copy
    `%z` has zeros there: a reload of the argument's slot where the add
    reads `%z` whole is reported, as it would be after a store of `%z`
    removed for repeating a store of the argument."""
    function, snapshot = _allocated(ZEXT)
    (copy,) = (
        op
        for op in _operations(function)
        if op.name is i.I_ORRWrs and op in snapshot.operation_names
    )
    argument = copy.operands[1].value
    reader = next(
        use.owner
        for use in copy.results[0].uses
        if isinstance(use, OpOperand) and use.owner.name is i.I_ADDXrs
    )
    slot = make_spill_slot(argument)
    spill(reader, argument, slot)
    loaded = reload(reader, slot)
    for operand in reader.operands:
        if operand.value is copy.results[0]:
            operand.set(loaded)
    errors = check_value_flow(function, snapshot, VALUE_FLOW)
    assert errors
    assert "expected %18" in errors[0]
