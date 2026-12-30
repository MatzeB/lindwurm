"""Frame readiness survives selection, late spills, scheduling and MIR text."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation
from ir_transform.placement import place_operations
from llvm_parse.parser import parse
from mir.arbitrary import ARBITRARY_STATE
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties, add_mi_operand
from mir.mistack import FRAME_SETUP, StackObject, frame_setup
from mir.mistate import type_state
from mir.traits import UNSCHEDULED
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from scheduler.block_layout import layout_blocks
from scheduler.schedule import schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.combine import x86_combine
from x86.cost import X86CostModel
from x86.cse import X86CSE
from x86.emit import x86_emit_function
from x86.frame import stack_addresses, x86_layout_frame
from x86.gen.instructions import I_LEA64r, I_MOV64mr, I_MOV64rm
from x86.isel.lowering import lower_to_x86
from x86.mutate import make_jump, reload, spill
from x86.policy import x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _select(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f.basic_blocks)
    return lower_to_x86(llvm_function, x86_policy(llvm_function))


def _errors(function: MIFunction) -> str:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return "\n".join(ctx.errors)


def _schedule(function: MIFunction) -> None:
    x86_combine(function)
    place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())
    schedule_function(function, UNSPILLABLE_REGISTERS)
    for block in split_critical_edges(function):
        make_jump(block)


def test_alloca_accesses_depend_on_one_shared_setup() -> None:
    function = _select("""
        define i64 @test(i64 %value) {
            %a = alloca i64
            %b = alloca i64
            store i64 %value, ptr %a
            store i64 %value, ptr %b
            ; Volatile, or the store to %a forwards its value past %b's.
            %result = load volatile i64, ptr %a
            ret i64 %result
        }
    """)
    state = frame_setup(function)
    assert isinstance(state.owner, Operation)
    setup = state.owner
    assert setup.operands[0].value is function.entry().arguments[0]
    # The loads and stores address the slots directly, without a LEA.
    accesses = [op for op, _, _ in stack_addresses(function)]
    assert [op.name for op in accesses].count(I_MOV64mr) == 2
    assert [op.name for op in accesses].count(I_MOV64rm) == 1
    assert not any(op.name is I_LEA64r for op in function.entry().operations)
    assert all(any(arg.value is state for arg in op.operands) for op in accesses)
    _schedule(function)
    assert (
        next(op for op in function.entry().operations if op.name is not ARBITRARY_STATE)
        is setup
    )
    assert not _errors(function)


def test_leaf_stays_frameless_until_spills_request_setup() -> None:
    function = _select("define i64 @leaf(i64 %x) { ret i64 %x }")
    _schedule(function)
    assert function._frame_setup is None
    before = next(
        op for op in function.entry().operations if not op.has_trait(UNSCHEDULED)
    )
    slot = StackObject(8, 8)
    stored = spill(before, function.entry().arguments[-1], slot)
    loaded = reload(before, slot)
    assert isinstance(stored.owner, Operation) and isinstance(loaded.owner, Operation)
    state = frame_setup(function)
    assert stored.owner.operands[0].value is state
    assert loaded.owner.operands[0].value is state
    assert [op for op in function.entry().operations if op.name is not ARBITRARY_STATE][
        :3
    ] == [function._frame_setup, stored.owner, loaded.owner]
    assert not _errors(function)


def test_parsed_setup_is_reused() -> None:
    function = _select(
        "declare void @callee() "
        "define void @f() { notail call void @callee() ret void }"
    )
    output = StringIO()
    print_function(print_context(output), function)
    (parsed,) = parse_mir_fragment(StringIO(output.getvalue()))
    setup = next(op for op in parsed.entry().operations if op.name is FRAME_SETUP)
    assert frame_setup(parsed) is setup.results[0]
    assert frame_setup(parsed) is setup.results[0]
    assert sum(op.name is FRAME_SETUP for op in parsed.entry().operations) == 1
    assert not _errors(parsed)


def test_setup_without_entry_state_uses_arbitrary_state() -> None:
    function = MIFunction(container=None)
    function.blocks.append(Block(parent=function))
    state = frame_setup(function)
    assert isinstance(state.owner, Operation)
    source = state.owner.operands[0].value
    assert isinstance(source.owner, Operation) and source.owner.name is ARBITRARY_STATE
    assert function.entry().operations == [source.owner, state.owner]


def test_allocator_creates_setup_before_entry_spills() -> None:
    source = (Path(__file__).parents[1] / "x86/regalloc/spill.ll").read_text(
        encoding="utf-8"
    )
    function = _select(source)
    _schedule(function)
    assert function._frame_setup is None
    x86_allocate_registers(function)
    state = frame_setup(function)
    assert isinstance(state.owner, Operation)
    spills = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name in (I_MOV64mr, I_MOV64rm)
    ]
    assert spills
    assert all(op.operands[0].value is state for op in spills)
    entry_instructions = [
        op for op in function.entry().operations if op.name is not ARBITRARY_STATE
    ]
    assert entry_instructions[0] is state.owner
    assert not _errors(function)
    x86_layout_frame(function)
    assert function.frame_size > 0
    assert X86CostModel(instruction=3)(state.owner) == 0
    x86_prologue_epilogue(function)
    layout_blocks(function)
    output = StringIO()
    x86_emit_function(output, "main", function)
    assert output.getvalue().count("subq\t$") == 1
    assert not _errors(function)


@pytest.mark.parametrize("problem", ["late", "duplicate", "missing"])
def test_verifier_rejects_invalid_frame_setup(problem: str) -> None:
    function = _select(
        "declare void @callee() define i64 @leaf() { call void @callee() ret i64 42 }"
    )
    state = frame_setup(function)
    assert isinstance(state.owner, Operation)
    setup = state.owner
    _schedule(function)
    if problem == "late":
        function.entry().operations.remove(setup)
        function.entry().operations.insert(-1, setup)
        expected = "used before"
    elif problem == "duplicate":
        duplicate = Operation(FRAME_SETUP, function.entry(), MIOperationProperties())
        add_mi_operand(duplicate, type_state, function.entry().arguments[0])
        duplicate.add_result(type_state)
        function.entry().operations.insert(0, duplicate)
        expected = "multiple g.frame_setup"
    else:
        function.frame_size = 8
        function.entry().operations.remove(setup)
        setup.operands[0].clear()
        expected = "Nonempty frame requires g.frame_setup"
    assert expected in _errors(function)


def test_setup_may_follow_unrelated_instructions() -> None:
    function = _select("define i64 @leaf() { ret i64 42 }")
    state = frame_setup(function)
    assert isinstance(state.owner, Operation)
    _schedule(function)
    function.entry().operations.remove(state.owner)
    function.entry().operations.insert(-1, state.owner)
    assert not _errors(function)
