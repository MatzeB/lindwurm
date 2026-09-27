"""Frame lowering produces ordinary allocated, serializable x86 operations."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import BlockArgument, OpOperand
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
from mir.mistack import FRAME_SETUP, frame_setup
from mir.mistate import StateType
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from scheduler.block_layout import layout_blocks
from x86.cost import estimate_layout_cost
from x86.emit import x86_emit_function
from x86.frame import stack_addresses, x86_layout_frame
from x86.gen.instructions import I_ADD64ri32, I_SUB64ri32
from x86.gen.registers import R_EFLAGS, R_RSP
from x86.isel import x86_select_instructions
from x86.parse import parse_mir
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.policy import x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import x86_allocate_registers


def _laid_out(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(f for f in module.functions if f)
    function = x86_select_instructions(llvm_function, x86_policy(llvm_function))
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
        assert adjustment.properties.src2 == function.frame_size
        assert assigned_register(adjustment.operands[0].value) is R_RSP
        assert assigned_register(adjustment.results[0]) is R_RSP
        assert assigned_register(adjustment.results[1]) is R_EFLAGS
        assert isinstance(adjustment.results[2].type, StateType)
    if framed:
        entry_rsp = prologues[0].operands[0].value
        assert isinstance(entry_rsp, BlockArgument)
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
    (parsed,) = parse_mir(StringIO(text.getvalue()))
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
    (parsed,) = parse_mir(StringIO(text.getvalue()))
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
