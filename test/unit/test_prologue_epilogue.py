"""Frame lowering produces ordinary allocated, serializable x86 operations."""

from __future__ import annotations

from io import StringIO
from pathlib import Path
from typing import cast
from unittest.mock import patch

import pytest

from ir.ir import Block, Operation, OpOperand
from llvm_parse.parser import parse
from mir.mifunction import (
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    Property,
)
from mir.mioperation import ControlFlowShape, MIOperationName
from mir.mistack import FRAME_SETUP, StackObject, frame_setup
from mir.mistate import StateType
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from mir_print.print import print_function
from regalloc.callee_saves import callee_saves
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.callee_saves import PUSH_ORDER, X86_CALLEE_SAVE_HOOKS
from x86.cost import estimate_layout_cost
from x86.emit import x86_emit_function
from x86.frame import spill_slots, stack_addresses, x86_layout_frame
from x86.gen.instructions import (
    I_ADD64ri32,
    I_MOV64mr,
    I_MOV64rm,
    I_POP64r,
    I_PUSH64r,
    I_SUB64ri32,
)
from x86.gen.registers import R_EFLAGS, R_R15, R_RSP
from x86.isel.lowering import lower_to_x86
from x86.operands import ImmediateSource2Properties
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.policy import x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import x86_allocate_registers


def _laid_out(source: str, name: str | None = None) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(
        f
        for f in module.functions
        if f.basic_blocks and (name is None or f.name == name)
    )
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    x86_place_operations(function)
    x86_schedule(function)
    x86_split_critical_edges(function)
    x86_allocate_registers(function)
    x86_layout_frame(function)
    _verify(function)
    return function


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)


@pytest.mark.parametrize(
    ("source", "exits", "framed"),
    [
        ("define i64 @f() { ret i64 42 }", 1, False),
        (
            "define i64 @f(i64 %a, i64 %b, i64 %c, i64 %d, "
            "i64 %e, i64 %f, i64 %g) { ret i64 %g }",
            1,
            False,
        ),
        ("declare void @g() define void @f() { call void @g() ret void }", 1, False),
        (
            "declare i64 @g() define i64 @f() { "
            "%v = call i64 @g() %r = add i64 %v, 1 ret i64 %r }",
            1,
            True,
        ),
        (
            "declare void @g() define void @f() { "
            "call void @g() call void @g() ret void }",
            1,
            True,
        ),
        ("declare void @g() define void @f() { call void @g() unreachable }", 0, True),
        (
            """declare i64 @g()
            define i64 @f() {
                %v = call i64 @g()
                %c = icmp eq i64 %v, 0
                br i1 %c, label %yes, label %no
            yes: ret i64 42
            no: ret i64 7
            }""",
            2,
            True,
        ),
        (
            """define i64 @f(i64 %x) {
                %slot = alloca i64
                store i64 %x, ptr %slot
                %v = load i64, ptr %slot
                ret i64 %v
            }""",
            1,
            True,
        ),
    ],
)
def test_lowering_exposes_adjustments_and_preserves_roundtrip(
    source: str, exits: int, framed: bool
) -> None:
    function = _laid_out(source)
    assert bool(function.frame_size) is framed
    assert function.has_property(FRAME_LAYOUTED)
    x86_prologue_epilogue(function)
    assert function.has_property(FRAME_LOWERED)
    assert function._frame_setup is None
    assert not stack_addresses(function)
    operations = [op for block in function.blocks for op in block.operations]
    assert not any(op.name is FRAME_SETUP for op in operations)
    prologues = [op for op in operations if op.name is I_SUB64ri32]
    epilogues = [op for op in operations if op.name is I_ADD64ri32]
    assert len(prologues) == int(framed)
    assert len(epilogues) == (exits if framed else 0)
    for adjustment in (*prologues, *epilogues):
        assert (
            cast(ImmediateSource2Properties, adjustment.properties).src2
            == function.frame_size
        )
        assert assigned_register(adjustment.operands[0].value) is R_RSP
        assert assigned_register(adjustment.results[0]) is R_RSP
        assert assigned_register(adjustment.results[1]) is R_EFLAGS
        assert isinstance(adjustment.results[2].type, StateType)
    if framed:
        entry_rsp = prologues[0].operands[0].value
        assert isinstance(entry_rsp.owner, Block)
        assert entry_rsp.uses == [prologues[0].operands[0]]
        for edge in function.exit().ins:
            terminator = edge.source.terminator()
            assert isinstance(terminator.name, MIOperationName)
            assert terminator.name.control_flow is ControlFlowShape.EXIT
            epilogue = edge.source.operations[-2]
            assert epilogue in epilogues
            assert any(arg.value is epilogue.results[0] for arg in edge.operands)
            assert any(arg.value is epilogue.results[2] for arg in terminator.operands)
    _verify(function)
    layout_blocks(function)
    text = StringIO()
    print_function(print_context(text), function)
    (parsed,) = parse_mir_fragment(StringIO(text.getvalue()))
    _verify(parsed)
    assert parsed.has_property(FRAME_LAYOUTED)
    assert parsed.has_property(FRAME_LOWERED)
    original, roundtrip = StringIO(), StringIO()
    x86_emit_function(original, "f", function)
    x86_emit_function(roundtrip, "f", parsed)
    assert original.getvalue() == roundtrip.getvalue()
    assert estimate_layout_cost(function).static == estimate_layout_cost(parsed).static
    with pytest.raises(AssertionError, match="already lowered"):
        frame_setup(parsed)


def test_setup_state_uses_are_replaced_by_prologue_state() -> None:
    function = _laid_out("""
        define i64 @f(i64 %x) {
            %slot = alloca i64
            store i64 %x, ptr %slot
            %v = load i64, ptr %slot
            ret i64 %v
        }
    """)
    state = frame_setup(function)
    uses = list(state.uses)
    assert uses
    x86_prologue_epilogue(function)
    prologue = next(op for op in function.entry().operations if op.name is I_SUB64ri32)
    assert not state.uses
    assert all(
        isinstance(use, OpOperand) and use.value is prologue.results[2] for use in uses
    )
    _verify(function)


def test_verifier_detects_old_rsp_live_across_prologue() -> None:
    function = _laid_out(
        "declare i64 @g() define i64 @f() { %r = call i64 @g() ret i64 42 }"
    )
    x86_prologue_epilogue(function)
    prologue = next(op for op in function.entry().operations if op.name is I_SUB64ri32)
    epilogue = next(op for op in function.entry().operations if op.name is I_ADD64ri32)
    epilogue.operands[0].set(prologue.operands[0].value)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any("Register overlap" in error for error in ctx.errors)


_ALLOCA = """
    define i64 @f(i64 %x) {
        %slot = alloca i64
        store i64 %x, ptr %slot
        %v = load i64, ptr %slot
        ret i64 %v
    }
"""


def test_layout_offsets_roundtrip_before_lowering() -> None:
    function = _laid_out(_ALLOCA)
    text = StringIO()
    print_function(print_context(text), function)
    assert "offset=" in text.getvalue()
    (parsed,) = parse_mir_fragment(StringIO(text.getvalue()))
    _verify(parsed)
    x86_prologue_epilogue(parsed)
    _verify(parsed)
    assert not stack_addresses(parsed)


@pytest.mark.parametrize(
    "problem", ["missing_offset", "outside_frame", "negative_size"]
)
def test_verifier_checks_frame_layout_guarantees(problem: str) -> None:
    function = _laid_out(_ALLOCA)
    _, _, properties = stack_addresses(function)[0]
    address = properties.address
    assert address is not None
    (slot,) = address.frame_objects()
    assert slot is not None
    if problem == "missing_offset":
        slot.offset = None
        expected = "no valid frame offset"
    elif problem == "outside_frame":
        slot.offset = function.frame_size
        expected = "outside the frame"
    else:
        function.frame_size = -1
        expected = "negative size"
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any(expected in error for error in ctx.errors)


def test_verifier_rejects_symbolic_addresses_after_lowering() -> None:
    function = _laid_out(_ALLOCA)
    operation, name, properties = stack_addresses(function)[0]
    original_address = properties.address
    x86_prologue_epilogue(function)
    getattr(operation.properties, name).address = original_address
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any("symbolic frame address" in error for error in ctx.errors)


@pytest.mark.parametrize("required", [SCHEDULED, REGISTERS_ASSIGNED, FRAME_LAYOUTED])
def test_verifier_checks_lowered_frame_prerequisites(required: Property) -> None:
    function = _laid_out(_ALLOCA)
    x86_prologue_epilogue(function)
    function.properties.remove(required)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any(
        f"FRAME_LOWERED requires {required.name}" in error for error in ctx.errors
    )


_PUSH_POP = (Path(__file__).parents[1] / "x86/frame_layout/push_pop.ll").read_text(
    encoding="utf-8"
)
_BINARYTREES = (Path(__file__).parents[1] / "x86/emit/binarytrees.ll").read_text(
    encoding="utf-8"
)


def _pushed_slots(function: MIFunction) -> list[StackObject]:
    """The pushed slots, the first push's first."""
    slots: dict[StackObject, StackObject] = {}
    for _, _, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        if slot.pushed is not None:
            slots[slot] = slot
    return sorted(slots.values(), key=lambda slot: -(slot.offset or 0))


@pytest.mark.parametrize("name", ["three", "two"])
def test_layout_puts_pushed_slots_at_the_top(name: str) -> None:
    function = _laid_out(_PUSH_POP, name)
    slots = _pushed_slots(function)
    # Allocation may choose additional callee-saved registers. Frame layout
    # must put every selected push at the top, in ABI push order.
    assert len(slots) >= 2
    registers = [slot.pushed for slot in slots]
    assert registers == [register for register in PUSH_ORDER if register in registers]
    assert [slot.offset for slot in slots] == [
        function.frame_size - 8 * (index + 1) for index in range(len(slots))
    ]


@pytest.mark.parametrize("name", ["three", "two", "tail", "wrapped"])
def test_pushes_and_pops_replace_spills_and_reloads(name: str) -> None:
    function = _laid_out(_PUSH_POP, name)
    registers = [slot.pushed for slot in _pushed_slots(function)]
    assert registers
    rest = function.frame_size - 8 * len(registers)
    x86_prologue_epilogue(function)
    _verify(function)
    operations = [op for block in function.blocks for op in block.operations]
    pushes = [op for op in operations if op.name is I_PUSH64r]
    assert [assigned_register(push.operands[2].value) for push in pushes] == registers
    (setup_block,) = {push.block for push in pushes}
    assert (setup_block is function.entry()) == (name != "wrapped")
    # The pushes fill the slots and the pops empty them: nothing else does.
    assert not any(op.name in (I_MOV64mr, I_MOV64rm) for op in operations)
    assert [
        cast(ImmediateSource2Properties, op.properties).src2
        for op in operations
        if op.name is I_SUB64ri32
    ] == ([rest] if rest else [])
    # Each teardown ends its block: before the return or tail call, or with
    # shrink-wrapping on the edge back to the return the paths share. What
    # the block hands on in a pushed register is what its pop restored.
    teardowns = list(
        dict.fromkeys(op.block for op in operations if op.name is I_POP64r)
    )
    returns = len(function.exit().ins)
    assert len(teardowns) == (1 if name == "wrapped" else returns)
    for block in teardowns:
        tail = block.operations[-1 - len(registers) : -1]
        assert [op.name for op in tail] == [I_POP64r] * len(registers)
        assert [assigned_register(op.results[1]) for op in tail] == registers[::-1]
        for edge in block.outs:
            for operand in edge.operands:
                value = operand.value
                if assigned_register(value) in registers:
                    assert isinstance(value.owner, Operation) and value.owner in tail


def test_pushed_slots_roundtrip_through_mir() -> None:
    function = _laid_out(_PUSH_POP, "three")
    text = StringIO()
    print_function(print_context(text), function)
    assert "pushed=$x.r15" in text.getvalue()
    (parsed,) = parse_mir_fragment(StringIO(text.getvalue()))
    _verify(parsed)
    assert [slot.pushed for slot in _pushed_slots(parsed)] == [
        slot.pushed for slot in _pushed_slots(function)
    ]
    for lowered in (function, parsed):
        x86_prologue_epilogue(lowered)
        _verify(lowered)
        layout_blocks(lowered)
    original, roundtrip = StringIO(), StringIO()
    x86_emit_function(original, "f", function)
    x86_emit_function(roundtrip, "f", parsed)
    assert original.getvalue() == roundtrip.getvalue()
    assert "pushq" in original.getvalue()


@pytest.mark.parametrize("name", ["cold", "half"])
def test_callee_saves_spilled_on_a_conditional_path_stay_spills(name: str) -> None:
    function = _laid_out(_PUSH_POP, name)
    # The incoming argument now survives the mandatory entry call in a
    # callee-saved register. Registers borrowed only by the cold loop must
    # still use conditional stores and reloads instead of entry pushes.
    slots = spill_slots(function)
    conditional = [
        save
        for save in callee_saves(function, slots, X86_CALLEE_SAVE_HOOKS)
        if save.slot.pushed is None
    ]
    assert conditional
    assert all(
        store.block is not function.entry()
        for save in conditional
        for store in slots[save.slot].stores
    )
    x86_prologue_epilogue(function)
    _verify(function)
    operations = [op for block in function.blocks for op in block.operations]
    assert all(
        store in operations for save in conditional for store in slots[save.slot].stores
    )
    assert all(
        load in operations for save in conditional for load in slots[save.slot].loads
    )


def test_rare_call_does_not_force_unconditional_fixed_value_preservation() -> None:
    function = _laid_out("""
        declare void @callee()
        define i64 @rare(i64 %a, i1 %first, i1 %second) {
        entry:
          br i1 %first, label %next, label %done
        next:
          br i1 %second, label %call, label %done
        call:
          call void @callee()
          br label %done
        done:
          ret i64 %a
        }
    """)
    assert not _pushed_slots(function)


def test_values_carried_round_loops_are_recognized_and_removed() -> None:
    """binarytrees' main carries the caller's R15 through block arguments
    round its loops, which feed each other on the back edges."""
    # Keep redundant allocator arguments so this tests the callee-save
    # recognizer's cyclic dataflow independently of trivial-phi cleanup.
    # Explicitly select push conversion: whether this allocation makes it
    # profitable is covered by the conditional-save tests, not this fixture.
    with (
        patch("regalloc.regalloc._simplify_boundary_parameters"),
        patch(
            "x86.frame._pushes",
            side_effect=lambda function, _policy, _analysis: callee_saves(
                function, spill_slots(function), X86_CALLEE_SAVE_HOOKS
            ),
        ),
    ):
        function = _laid_out(_BINARYTREES, "main")
    saves = callee_saves(function, spill_slots(function), X86_CALLEE_SAVE_HOOKS)
    save = next(save for save in saves if save.register is R_R15)
    fixed = (function.entry(), function.exit())
    carried = [
        value
        for value in save.values
        if isinstance(value.owner, Block) and value.owner not in fixed
    ]
    assert len(carried) > 1
    assert any(
        edge.operands[argument.number].value in carried
        for argument in carried
        if isinstance(argument.owner, Block)
        for edge in argument.owner.ins
    )
    x86_prologue_epilogue(function)
    _verify(function)
    assert all(
        isinstance(argument.owner, Block) and argument not in argument.owner.arguments
        for argument in carried
    )


def test_shrink_wrap_after_unframed_irreducible_loop() -> None:
    # Two loop entries retain cyclic RSP block arguments before the save point.
    function = _laid_out("""
declare void @g()
define i32 @f(ptr %p, ptr %q, i1 %which) {
entry: br i1 %which, label %a, label %b
a:
    %v = load volatile i32, ptr %p
    %c = icmp eq i32 %v, 0
    br i1 %c, label %b, label %end
b:
    %w = load volatile i32, ptr %q
    %d = icmp eq i32 %w, 0
    br i1 %d, label %a, label %end
end:
    %t = load volatile i32, ptr %p
    %e = icmp eq i32 %t, 1
    br i1 %e, label %cold, label %exit
cold:
    call void @g()
    call void @g()
    br label %exit
exit: ret i32 42
}
    """)
    x86_prologue_epilogue(function)
    _verify(function)
    prologues = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is I_SUB64ri32
    ]
    assert len(prologues) == 1
    assert prologues[0].block is not function.entry()
    assert isinstance(prologues[0].operands[0].value.owner, Block)
    assert prologues[0].operands[0].value.owner is not function.entry()


def test_shrink_wrap_after_many_unframed_joins() -> None:
    source = [
        "declare void @g()",
        "define i32 @f(ptr %p, i1 %which) {",
        "entry: br label %test0",
    ]
    for i in range(600):
        source.extend(
            (
                f"test{i}: br i1 %which, label %left{i}, label %right{i}",
                f"left{i}: store volatile i32 1, ptr %p",
                f"br label %test{i + 1}",
                f"right{i}: store volatile i32 2, ptr %p",
                f"br label %test{i + 1}",
            )
        )
    source.extend(
        (
            "test600: br i1 %which, label %cold, label %exit",
            "cold: call void @g()",
            "call void @g()",
            "br label %exit",
            "exit: ret i32 42",
            "}",
        )
    )
    function = _laid_out("\n".join(source))
    x86_prologue_epilogue(function)
    _verify(function)
    (prologue,) = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is I_SUB64ri32
    ]
    assert prologue.block is not function.entry()
    assert prologue.operands[0].value.owner is function.entry()
