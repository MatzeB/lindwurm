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
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import StateType
from mir.registers import assigned_register
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function
from passes.run import PassRunContext, pass_name
from scheduler.block_layout import layout_blocks

SOURCE = """target triple = "aarch64-unknown-linux-gnu"
declare void @g()
define void @f() uwtable "frame-pointer"="none" {
  call void @g()
  ret void
}
"""


def _laid_out() -> MIFunction:
    module = parse(StringIO(SOURCE), resolve_target=resolve_target)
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
    function = _laid_out()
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
    function = _laid_out()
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
