"""The rule at calls of asm_emit/unwind_rows.py on AArch64: BL writes LR, so
the caller's LR needs a slot or a register the call keeps; a call with LR
unsaved in a function with tables is an error, not a row naming LR."""

from __future__ import annotations

from io import StringIO

import pytest

from aarch64.driver import AARCH64_DRIVER, AArch64Options
from aarch64.gen import instructions as i
from aarch64.gen import registers as r
from aarch64.unwind import cfi_rows, unwind_entry_states, unwind_state_after
from asm_emit.cfi import CFIKind
from ir.ir import Operation
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterOperand, FixedRegisterResult, add_mi_operand
from mir.mistate import StateType, type_state
from mir.registers import assigned_register
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name
from scheduler.block_layout import layout_blocks

SOURCE = """target triple = "aarch64-unknown-linux-gnu"
declare void @g()
define void @f() uwtable "frame-pointer"="none" {
  notail call void @g()
  ret void
}
"""
# A local keeps SP's adjustment apart from the save of LR; one beyond
# the reach of LR's post-indexed restore, so the save stays at the top.
LOCAL = """target triple = "aarch64-unknown-linux-gnu"
declare void @h(ptr)
define void @f() uwtable "frame-pointer"="none" {
  %p = alloca [32 x i64]
  call void @h(ptr %p)
  ret void
}
"""


def _laid_out(source: str = SOURCE) -> MIFunction:
    module = parse(StringIO(source), resolve_target=resolve_target)
    assert module is not None
    stop = pass_name(layout_blocks)
    captured: list[MIFunction] = []
    run_ctx = PassRunContext(stop_after=stop)

    def capture(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == stop:
            assert isinstance(value, MIFunction)
            captured.append(value)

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
    (function,) = captured
    return function


def test_saved_link_register_has_a_slot_at_the_call() -> None:
    function = _laid_out()
    rows = cfi_rows(function, function.blocks)
    directives = [d for ds in rows.after.values() for d in ds]
    assert any(d.kind is CFIKind.OFFSET and d.register is r.R_LR for d in directives)


def test_unsaved_link_register_at_a_call_is_reported() -> None:
    function = _laid_out(LOCAL)
    (save,) = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name in (i.I_STRXui, i.I_STPXi)
        and assigned_register(op.operands[0].value) is r.R_LR
    ]
    state = next(o.value for o in save.operands if isinstance(o.value.type, StateType))
    replace_uses_with(save.results[0], state)
    invalidate_operation(save)
    with pytest.raises(ValueError, match="LR is lost at a call"):
        cfi_rows(function, function.blocks)


def test_states_tell_frames_and_saves_apart() -> None:
    """What block merging compares: the state behind each prologue step
    differs from the one before it, whether the step moves SP or saves a
    register, and the entry block starts from the entry state."""
    function = _laid_out(LOCAL)
    states = unwind_entry_states(function)
    entry = function.entry()
    assert set(states) >= {entry}
    state = states[entry]
    seen = [state]
    prologue = []
    for op in entry.operations:
        if op.name in (i.I_SUBXri, i.I_STRXui, i.I_STPXi):
            prologue.append(op.name)
            state = unwind_state_after(function, seen[-1], [op])
            assert all(state != earlier for earlier in seen), op.name
            seen.append(state)
        elif prologue:
            break
    assert prologue[:2] == [i.I_SUBXri, i.I_STRXui]
    # The same instructions from the entry state give the same state.
    again = unwind_state_after(
        function, states[entry], entry.operations[: len(prologue)]
    )
    assert again == seen[-1]


def test_a_save_moving_the_stack_pointer_is_one_step() -> None:
    """Without locals LR's save moves SP itself, as llc's does: one state
    change, after which LR has its slot at the new SP."""
    function = _laid_out()
    entry = function.entry()
    save = entry.operations[0]
    assert save.name is i.I_STRXpre
    before = unwind_entry_states(function)[entry]
    after = unwind_state_after(function, before, [save])
    assert after != before
    rows = cfi_rows(function, function.blocks)
    kinds = [d.kind for d in rows.after[save]]
    assert kinds == [CFIKind.DEF_CFA_OFFSET, CFIKind.OFFSET]


def test_a_save_moving_the_stack_pointer_equals_sub_and_store() -> None:
    """Block merging compares states: the pre-indexed save leaves the same
    state as SP's adjustment followed by the plain store would."""
    function = _laid_out()
    entry = function.entry()
    save = entry.operations[0]
    assert save.name is i.I_STRXpre
    lr, sp, state = (operand.value for operand in save.operands)
    sub = Operation(i.I_SUBXri, entry, i.SUBXriProperties(imm=16, shift=0))
    add_mi_operand(sub, FixedRegisterOperand(r.R_SP), sp)
    moved = sub.add_result(FixedRegisterResult(r.R_SP))
    store = Operation(i.I_STRXui, entry, i.STRXuiProperties(offset=0, align=8))
    add_mi_operand(store, FixedRegisterOperand(r.R_LR), lr)
    add_mi_operand(store, FixedRegisterOperand(r.R_SP), moved)
    add_mi_operand(store, type_state, state)
    store.add_result(type_state)
    before = unwind_entry_states(function)[entry]
    assert unwind_state_after(function, before, [save]) == unwind_state_after(
        function, before, [sub, store]
    )


def test_a_restore_moving_the_stack_pointer_equals_load_and_add() -> None:
    """And the post-indexed restore as the plain load followed by SP's
    adjustment, from the state before it."""
    function = _laid_out()
    (restore,) = [
        op for block in function.blocks for op in block if op.name is i.I_LDRXpost
    ]
    block = restore.block
    sp, state = (operand.value for operand in restore.operands)
    load = Operation(i.I_LDRXui, block, i.LDRXuiProperties(offset=0, align=8))
    load.add_result(FixedRegisterResult(r.R_LR))
    add_mi_operand(load, FixedRegisterOperand(r.R_SP), sp)
    add_mi_operand(load, type_state, state)
    load.add_result(type_state)
    add = Operation(i.I_ADDXri, block, i.ADDXriProperties(imm=16, shift=0))
    add_mi_operand(add, FixedRegisterOperand(r.R_SP), sp)
    add.add_result(FixedRegisterResult(r.R_SP))
    position = block.operations.index(restore)
    start = unwind_state_after(
        function, unwind_entry_states(function)[block], block.operations[:position]
    )
    assert unwind_state_after(function, start, [restore]) == unwind_state_after(
        function, start, [load, add]
    )
