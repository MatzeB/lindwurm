"""The value flow check accepts allocation and reports what breaks it."""

from __future__ import annotations

from dataclasses import dataclass, replace
from io import StringIO
from pathlib import Path

import pytest

import x86.regalloc
from cg_test import CGContext, cg_function
from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.run import PassRunContext, pass_name
from regalloc.check import (
    SlotLoad,
    SlotStore,
    Transfer,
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


@dataclass(slots=True)
class _Narrowed:
    """VALUE_FLOW_HOOKS.classify, with `store` keeping the low 32 bits only,
    as a `movl` into a 4-byte slot would."""

    store: Operation

    def __call__(self, operation: Operation) -> Transfer | None:
        kind = VALUE_FLOW_HOOKS.classify(operation)
        if operation is self.store:
            assert isinstance(kind, SlotStore)
            return SlotStore(kind.slot, kind.operand, 32)
        return kind


def _wide_spill(function: MIFunction) -> Operation:
    """A spill store of a value of 64 bits whose slot something reloads."""
    reloaded = {
        kind.slot
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW_HOOKS.classify(op), SlotLoad)
    }
    return next(
        op
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW_HOOKS.classify(op), SlotStore)
        and kind.slot in reloaded
        and kind.bits is None
        and VALUE_FLOW_HOOKS.value_bits(op.operands[kind.operand].value) is None
    )


def _whole(_function: MIFunction) -> set[Value]:
    """narrow_reads() that finds no value read narrow only."""
    return set()


def test_truncated_wide_value_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    # Without narrow_reads(), spill.ll spills whole registers only, the
    # caller's callee-saved ones and accumulators read by 32-bit LEAs: a
    # 32-bit store into such a slot loses half of a value.
    monkeypatch.setattr(x86.regalloc, "narrow_reads", _whole)
    function, snapshot = _allocated()
    hooks = replace(VALUE_FLOW_HOOKS, classify=_Narrowed(_wide_spill(function)))
    errors = check_value_flow(function, snapshot, hooks)
    assert errors
    assert "(low 32 bits)" in "\n".join(errors)


def _returned_narrow(value: Value) -> int | None:
    """32 bits for the arguments of the exit block, which receive what the
    function returns, 64 for everything else."""
    owner = value.owner
    return 32 if isinstance(owner, Block) and not owner.outs else 64


def test_truncation_is_accepted_by_narrow_reads(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # The same store, with every operand reading 32 bits only and the
    # returned value being 32 bits: what it truncates is read as a narrow
    # value only.
    monkeypatch.setattr(x86.regalloc, "narrow_reads", _whole)
    function, snapshot = _allocated()
    store = _wide_spill(function)
    hooks = replace(
        VALUE_FLOW_HOOKS,
        classify=_Narrowed(store),
        operand_bits=lambda *_: 32,
        value_bits=_returned_narrow,
    )
    assert check_value_flow(function, snapshot, hooks) == []
    # Returning all 64 bits, it is not.
    hooks.value_bits = lambda _: 64
    errors = check_value_flow(function, snapshot, hooks)
    assert "(low 32 bits)" in "\n".join(errors)
