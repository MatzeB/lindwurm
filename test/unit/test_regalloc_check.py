"""The value flow check accepts allocation and reports what breaks it."""

from __future__ import annotations

from dataclasses import dataclass, replace
from io import StringIO
from pathlib import Path

import pytest

import x86.regalloc
from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.registers import assigned_register as get_register_or_none
from passes.driver import cg_function
from passes.run import PassRunContext, pass_name
from regalloc.check import (
    SlotConstant,
    SlotLoad,
    SlotStore,
    Transfer,
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from scheduler.edge_moves import hoist_edge_moves
from x86.driver import context as x86_context
from x86.driver import options_of
from x86.gen.instructions import MOV32miProperties
from x86.inline_asm import InlineAsmProperties
from x86.parse import parse_mir
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers

SPILL = Path(__file__).parent.parent / "x86/regalloc/spill.ll"
ARBITRARY_VALUE = (
    Path(__file__).parent.parent / "x86/regalloc/regalloc_check_arbitrary.mi"
)
INDIRECTBR = Path(__file__).parent.parent / "x86/conditions/indirectbr.ll"


def _allocated(
    path: Path = SPILL,
    name: str | None = None,
    *,
    merge_equal_arguments: bool = True,
) -> tuple[MIFunction, ValueFlowSnapshot]:
    """A function of `path`, by default the main of
    test/x86/regalloc/spill.ll, after allocation, and the value flow before
    it. Without `merge_equal_arguments` placement leaves equal block
    arguments for the allocator."""
    with path.open(encoding="utf-8") as source:
        module = parse(source)
    assert module is not None
    function_index = next(
        index
        for index, function in enumerate(module.functions)
        if name is None or function.name == name
    )
    allocated: list[MIFunction] = []
    run_ctx = PassRunContext(stop_after=pass_name(x86_allocate_registers))

    def capture(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(x86_allocate_registers):
            assert isinstance(value, MIFunction)
            allocated.append(value)

    run_ctx.hooks_after.append(capture)
    ctx = x86_context(
        StringIO(),
        {},
        pass_context=run_ctx,
        check_regalloc=True,
        merge_equal_arguments=merge_equal_arguments,
    )
    cg_function(ctx, module.functions[function_index], function_index)
    (function,) = allocated
    # Stopping after allocation keeps the snapshot for later passes.
    snapshot = options_of(ctx).value_flow
    assert snapshot is not None
    return function, snapshot


def _operations(function: MIFunction) -> list[Operation]:
    return [operation for block in function.blocks for operation in block.operations]


def test_allocation_preserves_value_flow() -> None:
    function, snapshot = _allocated()
    classified = [VALUE_FLOW_HOOKS.classify(op) for op in _operations(function)]
    assert any(isinstance(kind, SlotStore) for kind in classified)
    assert any(isinstance(kind, SlotLoad) for kind in classified)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []


def test_wrong_hoisted_argument() -> None:
    with SPILL.with_name("hoisted_argument.mi").open(encoding="utf-8") as source:
        (function,) = parse_mir(source).functions
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    hoist_edge_moves(function)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []
    entry = function.entry()
    copy = entry.operations[0]
    assert copy.operands[0].value is entry.arguments[1]
    copy.operands[0].set(entry.arguments[3])
    (error, *_) = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert "expected %a, got %b" in error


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


def test_missing_store_of_an_arbitrary_value_is_reported() -> None:
    """Read twice, an ARBITRARY value has to reach both reads, although only
    its spill store reads it after allocation."""
    with ARBITRARY_VALUE.open(encoding="utf-8") as source:
        (function,) = parse_mir(source).functions
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    x86_allocate_registers(function)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []
    (store,) = (
        op
        for op in _operations(function)
        if isinstance(kind := VALUE_FLOW_HOOKS.classify(op), SlotStore)
        and op.operands[kind.operand].value.owner.name is ARBITRARY
    )
    invalidate_operation(store)
    (error, *_) = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert "holding nothing known" in error
    assert "no store to the slot on the path" in error


def test_a_wrong_constant_in_a_slot_is_reported() -> None:
    function, snapshot = _allocated()
    store = next(
        op
        for op in _operations(function)
        if isinstance(VALUE_FLOW_HOOKS.classify(op), SlotConstant)
    )
    properties = store.props(MOV32miProperties)
    assert isinstance(properties.src, int)
    properties.src += 1000
    errors = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert errors
    assert "holding nothing known" in errors[0]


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


def test_equal_invariant_operations_stand_in_for_each_other() -> None:
    """Edge moves merge equal constants into one of them, which then feeds
    the readers of the others: interpret of test/x86/conditions/indirectbr.ll
    sets its accumulator to zero on each switch edge."""
    function, snapshot = _allocated(INDIRECTBR, "interpret")
    zeros = [
        owner
        for name, recipes in snapshot.invariant.items()
        if name.name == "MOV32ri"
        for recipe in recipes
        if recipe.results[0].uses
        and isinstance(owner := recipe.results[0].owner, Operation)
    ]
    keep, *merged = (
        operation for operation in zeros if operation.properties == zeros[0].properties
    )
    assert merged
    entry = function.entry()
    keep.block.operations.remove(keep)
    entry.operations.insert(len(entry.operations) - 1, keep)
    keep.block = entry
    for operation in merged:
        replace_uses_with(operation.results[0], keep.results[0])
        invalidate_operation(operation)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []


EQUAL_ARGUMENTS = Path(__file__).parent.parent / "x86/regalloc/equal_arguments.ll"


def _two_register_reads(
    function: MIFunction, snapshot: ValueFlowSnapshot, equal: bool
) -> Operation:
    """An original operation that is not commutable and reads two values in
    two registers, which are equal block arguments or are not."""
    leaders = snapshot.leaders
    for operation in _operations(function):
        values = [v for v in snapshot.operands.get(operation, ()) if v is not None]
        if len(values) != 2 or operation in snapshot.commutable:
            continue
        first, second = values
        same = leaders.get(first, first) is leaders.get(second, second)
        if first is not second and same is equal:
            return operation
    raise AssertionError("no such operation")


def _exchange_register_operands(
    operation: Operation, snapshot: ValueFlowSnapshot
) -> None:
    first, second = (
        operand
        for operand, value in zip(
            operation.operands, snapshot.operands[operation], strict=False
        )
        if value is not None
    )
    a, b = first.value, second.value
    assert a is not b
    first.set(b)
    second.set(a)


def test_equal_block_arguments_stand_in_for_each_other() -> None:
    # Two arguments of the loop header receive the same on every edge, and
    # so do two of the latch that are passed back to them: a location that
    # holds one of a pair holds the other. regalloc/filled_stores.py
    # removes a store of one into the slot of the other. Placement replaces
    # such arguments unless told not to.
    function, snapshot = _allocated(
        EQUAL_ARGUMENTS, "equal", merge_equal_arguments=False
    )
    leaders = snapshot.leaders
    assert len(leaders) == 2
    for argument, leader in leaders.items():
        assert isinstance(argument.owner, Block)
        assert argument.owner is leader.owner
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []
    _exchange_register_operands(_two_register_reads(function, snapshot, True), snapshot)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []


def test_unequal_block_arguments_do_not() -> None:
    function, snapshot = _allocated(
        EQUAL_ARGUMENTS, "equal", merge_equal_arguments=False
    )
    _exchange_register_operands(
        _two_register_reads(function, snapshot, False), snapshot
    )
    errors = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert len(errors) == 2
    assert all("expected" in error for error in errors)


def test_inline_asm_operand_in_its_clobbers_is_reported() -> None:
    """Inline assembly may write a clobber before it reads its operands, so
    the check rejects a tied result left in one, as the verifier does."""
    path = Path(__file__).parent.parent / "x86/isel/inline_asm_clobbers.ll"
    function, snapshot = _allocated(path, "tie_clobber")
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS) == []
    asm = next(op for op in _operations(function) if op.name.name == "INLINEASM")
    (result,) = (r for r in asm.results if get_register_or_none(r) is not None)
    register = get_register_or_none(result)
    assert register is not None
    asm.props(InlineAsmProperties).clobbers |= register.register_units
    errors = check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    assert any("which the operation clobbers" in error for error in errors)
