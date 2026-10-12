"""The value flow check accepts allocation and reports what breaks it."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

from cg_test import CGContext, cg_function
from ir.ir import Operation
from ir.mutate import invalidate_operation
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.run import PassRunContext, pass_name
from regalloc.check import (
    SlotLoad,
    SlotStore,
    ValueFlowSnapshot,
    check_value_flow,
)
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers

SPILL = Path(__file__).parent.parent / "x86/regalloc/spill.ll"


def _allocated() -> tuple[MIFunction, ValueFlowSnapshot]:
    """The main of test/x86/regalloc/spill.ll after allocation, and the value
    flow before it."""
    with SPILL.open() as source:
        module = parse(source)
    assert module is not None
    allocated: list[MIFunction] = []
    run_ctx = PassRunContext(stop_after=pass_name(x86_allocate_registers))

    def capture(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(x86_allocate_registers):
            assert isinstance(value, MIFunction)
            allocated.append(value)

    run_ctx.hooks_after.append(capture)
    ctx = CGContext(StringIO(), {}, pass_context=run_ctx, check_regalloc=True)
    cg_function(ctx, module.functions[0], 0)
    (function,) = allocated
    # Stopping after allocation keeps the snapshot for later passes.
    assert ctx.value_flow is not None
    return function, ctx.value_flow


def _operations(function: MIFunction) -> list[Operation]:
    return [operation for block in function.blocks for operation in block.operations]


def test_allocation_preserves_value_flow() -> None:
    function, snapshot = _allocated()
    classified = [VALUE_FLOW_HOOKS.classify(op) for op in _operations(function)]
    assert any(isinstance(kind, SlotStore) for kind in classified)
    assert any(isinstance(kind, SlotLoad) for kind in classified)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []


def test_missing_spill_store_is_reported() -> None:
    function, snapshot = _allocated()
    reloaded = {
        kind.slot
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW_HOOKS.classify(op), SlotLoad)
    }
    store = next(
        op
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW_HOOKS.classify(op), SlotStore)
        and kind.slot in reloaded
    )
    # Its state result orders nothing a later access depends on.
    assert all(not result.uses for result in store.results)
    invalidate_operation(store)
    errors = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert errors
    assert "holding nothing known" in errors[0]
    assert "no store to the slot on the path" in "\n".join(errors)


def test_exchanged_operands_are_reported() -> None:
    function, snapshot = _allocated()
    operation = next(
        op
        for op in _operations(function)
        if op in snapshot.operands
        and op not in snapshot.commutable
        and sum(value is not None for value in snapshot.operands[op]) == 2
        and len({operand.value for operand in op.operands}) == 2
    )
    first, second = (
        operand
        for operand, value in zip(
            operation.operands, snapshot.operands[operation], strict=True
        )
        if value is not None
    )
    a, b = first.value, second.value
    first.set(b)
    second.set(a)
    errors = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert len(errors) == 2
    assert all("expected" in error for error in errors)
