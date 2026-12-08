"""Stack contents SSA models storage versions independently of ordering state."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import operand_constraints
from mir.mistack import StackObject
from mir.stack_model import StackContentsType, StackModel
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from regalloc.liveness_query import SSALivenessQuery
from regalloc.stack_ssa import reconstruct_stack_contents, remove_stack_contents
from test.mir.fixtures import parse_mir_fragment
from x86.frame import x86_layout_frame
from x86.gen.instructions import I_POP64r, I_PUSH64r
from x86.isel.lowering import lower_to_x86
from x86.passes import x86_place_operations, x86_schedule, x86_split_critical_edges
from x86.policy import x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import x86_allocate_registers
from x86.stack_ssa import stack_accesses, x86_reconstruct_stack_contents


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, "\n".join(context.errors)


def _text(function: MIFunction) -> str:
    output = StringIO()
    print_function(print_context(output), function)
    return output.getvalue()


def _parse(source: str) -> MIFunction:
    (function,) = parse_mir_fragment(StringIO(source))
    _verify(function)
    return function


def _contents(operation: Operation) -> Value:
    return next(
        result
        for result in operation.results
        if isinstance(result.type, StackContentsType)
    )


def _straight(middle: str = "") -> MIFunction:
    return _parse(f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %s1:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        {middle}
        %s2:state, %a:x.gr64[x.rax] = x.MOV64rm [slot] %f:state
        x.RET64
        > ^exit %s2, %a
        ^exit(%s3:state, %ret:x.rax):
      frame {{ slot: size=8, align=8, does_not_escape=true, model=direct }}
    }}""")


def test_full_store_defines_contents_without_reading_old_version() -> None:
    function = _straight("%dead:state = x.MOV64mr [slot] %f:state, %x:x.gr64")
    original = [tuple(op.operands) for op in function.entry().operations]
    x86_reconstruct_stack_contents(function)
    _verify(function)
    _, first, last, load, _ = function.entry().operations
    assert not any(isinstance(o.value.type, StackContentsType) for o in last.operands)
    assert load.operands[-1].value is _contents(last)
    assert not _contents(first).uses
    assert not SSALivenessQuery(function).interferes(_contents(first), _contents(last))
    for operation, operands in zip(function.entry().operations, original, strict=True):
        assert tuple(operation.operands[: len(operands)]) == operands
    assert function.stack_objects[0].model is StackModel.CONTENTS_SSA
    text = _text(function)
    assert ":contents(slot)" in text and "model=ssa" in text
    assert _text(_parse(text)) == text
    remove_stack_contents(function)
    _verify(function)
    assert function.stack_objects[0].model is StackModel.DIRECT_ACCESSES
    x86_reconstruct_stack_contents(function)
    _verify(function)


def test_partial_store_reads_old_contents() -> None:
    function = _straight(
        "%partial:state = x.MOV32mr [slot+4] %f:state, %x:x.gr64<sub_32bit>"
    )
    x86_reconstruct_stack_contents(function)
    _verify(function)
    _, first, partial, load, _ = function.entry().operations
    assert partial.operands[-1].value is _contents(first)
    assert load.operands[-1].value is _contents(partial)


def test_folded_reload_uses_the_reaching_store() -> None:
    function = _straight()
    source = (
        _text(function)
        .replace(
            "%s2:state, %a:x.gr64[x.rax] = x.MOV64rm [slot] %f:state",
            "%s2:state, %a:x.gr64[x.rdi], %flags:x.eflags = "
            "x.ADD64rm [slot] %f:state, %x:x.gr64",
        )
        .replace("%ret:x.rax", "%ret:x.rdi")
    )
    function = _parse(source)
    x86_reconstruct_stack_contents(function)
    _verify(function)
    _, store, load, _ = function.entry().operations
    assert load.operands[-1].value is _contents(store)


@pytest.mark.parametrize("budget", (0, 100))
def test_branch_stores_merge_through_a_contents_argument(budget: int) -> None:
    function = _parse("""func @diamond scheduled registers_assigned {
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %flags:x.eflags = x.CMP64ri32 [0] %x:x.gr64
        x.JCC_1 [$x.equal] %flags:x.eflags
        > ^left %s
        > ^right %s
      ^left(%l:state):
        %ls:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        x.JMP_1
        > ^join %ls
      ^right(%r:state):
        %rs:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        x.JMP_1
        > ^join %rs
      ^join(%j:state):
        %out:state, %v:x.gr64[x.rax] = x.MOV64rm [slot] %f:state
        x.RET64
        > ^exit %out, %v
        ^exit(%e:state, %result:x.rax):
      frame { slot: size=8, align=8, does_not_escape=true, model=direct }
    }""")
    accesses = stack_accesses(function)
    reconstruct_stack_contents(function, accesses, budget=budget)
    _verify(function)
    _, left, right, join, _ = function.blocks
    if budget == 0:
        assert len(join.arguments) == 1
        assert accesses[0].stack_object.model is StackModel.DIRECT_ACCESSES
        return
    contents = join.arguments[-1]
    assert isinstance(contents.type, StackContentsType)
    assert join.operations[0].operands[-1].value is contents
    assert left.outs[0].operands[-1].value is _contents(left.operations[0])
    assert right.outs[0].operands[-1].value is _contents(right.operations[0])
    assert _text(_parse(_text(function))) == _text(function)


def test_single_store_contents_across_branches() -> None:
    function = _parse("""func @diamond scheduled registers_assigned {
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %init:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        %flags:x.eflags = x.CMP64ri32 [0] %x:x.gr64
        x.JCC_1 [$x.equal] %flags:x.eflags
        > ^join %init
        > ^right %init
      ^right(%r:state):
        x.JMP_1
        > ^join %r
      ^join(%j:state):
        %out:state, %v:x.gr64[x.rax] = x.MOV64rm [slot] %f:state
        x.RET64
        > ^exit %out, %v
      ^exit(%e:state, %result:x.rax):
      frame { slot: size=8, align=8, does_not_escape=true, model=direct }
    }""")
    reconstruct_stack_contents(function, stack_accesses(function), budget=0)
    _verify(function)
    entry, right, join, _ = function.blocks
    assert len(right.arguments) == len(join.arguments) == 1
    assert join.operations[0].operands[-1].value is _contents(entry.operations[1])


@pytest.mark.parametrize("initialized", (True, False))
def test_loop_contents_refer_to_entry_and_backedge_definitions(
    initialized: bool,
) -> None:
    function = _parse("""func @loop scheduled registers_assigned {
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %init:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        x.JMP_1
        > ^loop %init
      ^loop(%l:state):
        %read:state, %v:x.gr64[x.rax] = x.MOV64rm [slot] %f:state
        %write:state = x.MOV64mr [slot] %f:state, %x:x.gr64
        x.JMP_1
        > ^loop %write
        ^exit():
      frame { slot: size=8, align=8, does_not_escape=true, model=direct }
    }""")
    entry, loop, _ = function.blocks
    if not initialized:
        # Spilled loop phis can initially be undef: a reload on the first
        # iteration then has no preceding store. Keep that incoming contents
        # version live rather than rejecting it or treating its reads as dead.
        entry.outs[0].operands[0].set(entry.operations[0].results[0])
        invalidate_operation(entry.operations[1])
    x86_reconstruct_stack_contents(function)
    _verify(function)
    contents = loop.operations[0].operands[-1].value
    assert isinstance(contents.owner, Block)
    assert contents.owner is loop
    incoming = _contents(entry.operations[1]) if initialized else entry.arguments[-1]
    assert entry.outs[0].operands[contents.number].value is incoming
    assert SSALivenessQuery(function).live_out(incoming, entry)
    assert loop.outs[0].operands[contents.number].value is _contents(loop.operations[1])
    assert _text(_parse(_text(function))) == _text(function)


def test_opaque_objects_are_not_promoted_by_nonescape_alone() -> None:
    function = _straight("%address:x.gr64[x.rcx] = x.LEA64r [slot] %f:state")
    slot = function.stack_objects[0]
    slot.model = StackModel.OPAQUE
    before = _text(function)
    x86_reconstruct_stack_contents(function)
    assert _text(function) == before
    assert StackObject(8, 8).model is StackModel.OPAQUE


def test_address_materialization_rejects_direct_access_promise() -> None:
    function = _straight("%address:x.gr64[x.rcx] = x.LEA64r [slot] %f:state")
    with pytest.raises(ValueError, match="Unsupported access"):
        x86_reconstruct_stack_contents(function)


def test_read_before_store_preserves_incoming_contents_and_liveness() -> None:
    function = _straight()
    invalidate_operation(function.entry().operations[1])
    before = _text(function)
    x86_reconstruct_stack_contents(function)
    _verify(function)
    entry = function.entry()
    initial = entry.arguments[-1]
    assert isinstance(initial.type, StackContentsType)
    assert entry.operations[1].operands[-1].value is initial
    assert SSALivenessQuery(function).live_before(initial, entry.operations[1])
    assert _text(_parse(_text(function))) == _text(function)
    remove_stack_contents(function)
    assert _text(function) == before


def test_lowering_retains_contents_edges_and_roundtrips() -> None:
    function = _straight()
    x86_reconstruct_stack_contents(function)
    store, load = function.entry().operations[1:3]
    definition = _contents(store)
    use = load.operands[-1]
    x86_layout_frame(function)
    x86_prologue_epilogue(function)
    _verify(function)
    # The frame setup pushes the store's value (doc/x86_isel.md, "Pushing
    # stores at the frame setup"): the push defines the contents instead.
    assert definition.owner is store and not definition.uses
    assert isinstance(use.value.owner, Operation)
    assert use.value.owner.name is I_PUSH64r
    assert isinstance(use.value.type, StackContentsType)
    assert isinstance(definition.type, StackContentsType)
    assert use.value.type.stack_object is definition.type.stack_object
    assert _text(_parse(_text(function))) == _text(function)


@pytest.mark.parametrize("name", ["three", "two", "tail", "wrapped"])
def test_push_pop_preserves_modeled_contents(name: str) -> None:
    module = parse(
        StringIO(Path("test/x86/frame_layout/push_pop.ll").read_text(encoding="utf-8"))
    )
    assert module is not None
    source = next(fn for fn in module.functions if fn.name == name)
    function = lower_to_x86(source, x86_policy(source))
    x86_split_critical_edges(function)
    x86_place_operations(function)
    x86_schedule(function)
    x86_allocate_registers(function)
    x86_reconstruct_stack_contents(function)
    x86_layout_frame(function)
    x86_prologue_epilogue(function)
    _verify(function)
    definitions = [
        r
        for b in function.blocks
        for op in b.operations
        if op.name is I_PUSH64r
        for r in op.results
        if isinstance(r.type, StackContentsType)
    ]
    uses = [
        o.value
        for b in function.blocks
        for op in b.operations
        if op.name is I_POP64r
        for o in op.operands
        if isinstance(o.value.type, StackContentsType)
    ]
    assert definitions and uses and all(value in definitions for value in uses)
    assert _text(_parse(_text(function))) == _text(function)


@pytest.mark.parametrize("model", list(StackModel))
def test_stack_model_roundtrip(model: StackModel) -> None:
    function = _straight()
    function.stack_objects[0].model = model
    again = _parse(_text(function))
    assert again.stack_objects[0].model is model


def test_verifier_rejects_contents_from_a_different_slot() -> None:
    function = _straight()
    x86_reconstruct_stack_contents(function)
    load = function.entry().operations[2]
    value = load.operands[-1].value
    assert isinstance(value.type, StackContentsType)
    operand_constraints(load)[-1] = StackContentsType(
        StackObject(8, 8, model=StackModel.CONTENTS_SSA)
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any("same stack object" in error for error in context.errors)


def test_multiple_reads_share_contents_and_define_no_new_version() -> None:
    function = _straight(
        "%read:state, %unused:x.gr64[x.rcx] = x.MOV64rm [slot] %f:state"
    )
    x86_reconstruct_stack_contents(function)
    _, store, first, second, _ = function.entry().operations
    assert first.operands[-1].value is second.operands[-1].value is _contents(store)
    assert not any(isinstance(r.type, StackContentsType) for r in first.results)
    _verify(function)
