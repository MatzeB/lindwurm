"""Parallel read groups keep every required state and data dependency."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO
from pathlib import Path
from typing import Literal

import pytest

from ir.ir import Operation, Value
from isel.state import StateJoinRef, compute_state_plan, contract_load_state
from llvm_ir import instructions as llvm
from llvm_ir.function import Function
from llvm_ir.transform import set_operand
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import STATE_JOIN, type_state
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from x86.driver import context as x86_context
from x86.gen.instructions import (
    I_CALL64m,
    I_CALL64m_INVOKE,
    I_CALL64pcrel32_INVOKE,
    I_CALL64r,
    I_CALL64r_INVOKE,
    I_MOV64mr,
    I_MOV64rm,
    I_MOV64rr,
    I_TAILJMPm64,
    I_TAILJMPr64,
)
from x86.isel.lowering import lower_to_x86
from x86.passes import x86_split_critical_edges
from x86.policy import X86Policy, x86_policy


def _plain_divisions(function: Function) -> X86Policy:
    """The function's policy with 64-bit divides left unguarded, so that a
    divisor load can fold into DIV64m and IDIV64m (doc/x86_isel.md)."""
    return replace(x86_policy(function), guard_wide_divisions=False)


def _llvm(source: str) -> Function:
    module = parse(StringIO(source))
    assert module is not None
    return next(function for function in module.functions if function.basic_blocks)


def _select(source: str, *, parallel: bool = True) -> MIFunction:
    function = _llvm(source)
    # Unread loads stand for independent memory accesses here.
    result = lower_to_x86(
        function,
        _plain_divisions(function),
        parallel_loads=parallel,
        remove_unread=False,
    )
    context = MIVerifyContext()
    check_function(context, result)
    assert not context.errors, "\n".join(context.errors)
    return result


def _operations(function: MIFunction) -> list[Operation]:
    return [operation for block in function.blocks for operation in block.operations]


def test_selection_keeps_both_parts_of_an_aggregate_load() -> None:
    """Split the aggregate and honor remove_unread=False for the unused part."""
    function = _select("""
        define i64 @field(ptr %p) {
            %pair = load { i64, i64 }, ptr %p
            %field = extractvalue { i64, i64 } %pair, 1
            ret i64 %field
        }
    """)
    assert sum(op.name is I_MOV64rm for op in _operations(function)) == 2


def _states(operation: Operation) -> list[Value]:
    return [
        operand.value
        for operand in operation.operands
        if operand.value.type is type_state
    ]


@pytest.mark.parametrize(
    "boundary",
    [
        "store i64 %a, ptr %p",
        "%v = load volatile i64, ptr %p",
        "%v = load atomic i64, ptr %p monotonic, align 8",
        "call void @effect()",
        "%v = sdiv i64 %a, %b",
        "%v = va_arg ptr %p, i64",
        "fence seq_cst",
        "%v = atomicrmw add ptr %p, i64 1 seq_cst",
        "%v = cmpxchg ptr %p, i64 1, i64 2 seq_cst monotonic",
    ],
)
def test_plan_flushes_at_every_ordered_boundary(boundary: str) -> None:
    function = _llvm(f"""
        declare void @effect()
        define void @f(ptr %p, ptr %q) {{
          %a = load i64, ptr %p
          %x = add i64 %a, 1
          %b = load i64, ptr %q
          {boundary}
          %c = load i64, ptr %p
          %d = load i64, ptr %q
          ret void
        }}
    """)
    block = function.basic_blocks[0]
    a, pure, b, effect, c, d, end = block.instructions
    plan = compute_state_plan(function)
    assert plan.inputs[a] is plan.inputs[b] is block
    joined = plan.inputs[effect]
    assert isinstance(joined, StateJoinRef)
    assert joined.inputs == (a, b)
    assert joined.block is block
    assert plan.inputs[c] is plan.inputs[d] is effect
    after = plan.ends[block]
    assert isinstance(after, StateJoinRef)
    assert after.inputs == (c, d)
    assert plan.inputs[end] is after
    assert plan.previous[pure] is a
    assert plan.previous[b] is a
    assert plan.previous[effect] is b
    assert len(repr(joined)) < 60


READS = """
    define void @f(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      ret void
    }
"""


def test_serial_controls_and_large_groups() -> None:
    function = _llvm(READS)
    block = function.basic_blocks[0]
    a, b, _ = block.instructions
    for plan in (
        compute_state_plan(function, parallel_loads=False),
        compute_state_plan(function, serial_blocks=[block]),
    ):
        assert plan.inputs[a] is block
        assert plan.inputs[b] is a
        assert plan.ends[block] is b
    many = "\n".join(f"%a{i} = load i64, ptr %p" for i in range(2000))
    function = _llvm(f"define void @f(ptr %p) {{\n{many}\nret void\n}}")
    block = function.basic_blocks[0]
    plan = compute_state_plan(function)
    joined = plan.ends[block]
    assert isinstance(joined, StateJoinRef)
    assert len(joined.inputs) == 2000
    assert all(plan.inputs[load] is block for load in block.instructions[:-1])


def test_unordered_loads_read_the_block_state_and_join_nothing() -> None:
    function = _llvm(
        """
@table = internal constant [4 x i64] [i64 1, i64 2, i64 3, i64 4]
declare void @g()
define i64 @f(i64 %i, ptr %p) {
  %addr = getelementptr [4 x i64], ptr @table, i64 0, i64 %i
  %c = load i64, ptr %addr
  call void @g()
  %d = load i64, ptr %p
  %s = add i64 %c, %d
  ret i64 %s
}
"""
    )
    block = function.basic_blocks[0]
    _, c, call, d, _, ret = block.instructions
    plan = compute_state_plan(function, unordered=lambda instruction: instruction is c)
    assert plan.inputs[c] is block
    # The call waits for nothing but the block's state; the other load
    # still orders before the return.
    assert plan.inputs[call] is block
    assert plan.inputs[d] is call
    assert plan.ends[block] is d
    assert plan.inputs[ret] is d
    serial = compute_state_plan(
        function, serial_blocks=[block], unordered=lambda instruction: instruction is c
    )
    assert serial.inputs[call] is c


def test_contraction_flattens_joins_and_preserves_external_inputs() -> None:
    function = _llvm("""
        define void @f(ptr %p, ptr %q) {
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          store i64 %b, ptr %q
          ret void
        }
    """)
    block = function.basic_blocks[0]
    a, b, store, _ = block.instructions
    assert isinstance(b, llvm.Load)
    plan = compute_state_plan(function)
    incoming = StateJoinRef(block, (a, b, a))
    original = StateJoinRef(block, (incoming, b, incoming))
    plan.inputs[store] = original
    contracted = contract_load_state(plan, b, store)
    assert isinstance(contracted, StateJoinRef)
    assert contracted.inputs == (a, block)
    assert plan.inputs[store] is original
    assert original.inputs == (incoming, b, incoming)
    serial = compute_state_plan(function, parallel_loads=False)
    assert contract_load_state(serial, b, store) is a


@pytest.mark.parametrize("dependency", ["state", "data", "consumer", "missing"])
def test_contraction_rejects_retained_dependencies_on_folded_effects(
    dependency: str,
) -> None:
    # Alter the input graph to exercise the guard independently of today's
    # textual-adjacency gate, which already rules these out in valid LLVM IR.
    function = _llvm("""
        define void @f(ptr %p, ptr %q) {
          %address = getelementptr i8, ptr %p, i64 8
          %a = load ptr, ptr %address
          %b = load ptr, ptr %q
          store ptr %b, ptr %q
          ret void
        }
    """)
    block = function.basic_blocks[0]
    address, a, b, store, _ = block.instructions
    assert isinstance(b, llvm.Load)
    plan = compute_state_plan(function)
    if dependency == "state":
        plan.inputs[a] = StateJoinRef(block, (block, b))
    elif dependency == "data":
        set_operand(address, 0, b)
    elif dependency == "consumer":
        plan.inputs[a] = store
    else:
        plan.inputs[store] = a
    assert contract_load_state(plan, b, store) is None


def test_contraction_treats_loop_phis_as_boundary_inputs() -> None:
    function = _llvm("""
        define void @f(ptr %p, ptr %q) {
          br label %loop
        loop:
          %pointer = phi ptr [ %p, %0 ], [ %b, %loop ]
          %a = load ptr, ptr %pointer
          %b = load ptr, ptr %q
          store ptr %b, ptr %q
          br label %loop
        }
    """)
    block = function.basic_blocks[1]
    _, a, b, store, _ = block.instructions
    assert isinstance(b, llvm.Load)
    incoming = contract_load_state(compute_state_plan(function), b, store)
    assert isinstance(incoming, StateJoinRef)
    assert incoming.inputs == (a, block)


@pytest.mark.parametrize("parallel", [False, True])
def test_unused_load_results_are_still_ordered_before_return(parallel: bool) -> None:
    function = _select(READS, parallel=parallel)
    operations = _operations(function)
    loads = [op for op in operations if op.name is I_MOV64rm]
    assert len(loads) == 2
    joins = [op for op in operations if op.name is STATE_JOIN]
    if parallel:
        assert len(joins) == 1
        assert _states(loads[0]) == _states(loads[1])
        assert set(_states(joins[0])) == {op.results[0] for op in loads}
        assert any(
            operand.value is joins[0].results[0]
            for block in function.blocks
            for edge in block.outs
            for operand in edge.operands
        )
    else:
        assert not joins
        assert any(
            load.results[0] in _states(other) for load in loads for other in loads
        )


def test_dependent_load_addresses_retain_the_data_edge() -> None:
    function = _select("""
        define i64 @f(ptr %p) {
          %q = load ptr, ptr %p
          %a = load i64, ptr %q
          ret i64 %a
        }
    """)
    loads = [op for op in _operations(function) if op.name is I_MOV64rm]
    assert len(loads) == 2
    assert _states(loads[0]) == _states(loads[1])
    assert any(
        operand.value is load.results[1]
        for load in loads
        for other in loads
        for operand in other.operands
    )


@pytest.mark.parametrize("sibling", [None, "before", "after"])
@pytest.mark.parametrize("tail", [False, True])
def test_indirect_call_folding_retains_siblings(
    sibling: str | None, tail: bool
) -> None:
    source = f"""
        define i64 @f(ptr %p, ptr %slot) {{
          {"%a = load i64, ptr %p" if sibling == "before" else ""}
          %target = load ptr, ptr %slot
          {"%a = load i64, ptr %p" if sibling == "after" else ""}
          %r = {"tail" if tail else "notail"} call i64 %target(ptr %p)
          ret i64 %r
        }}
    """
    operations = _operations(_select(source))
    calls = [
        op
        for op in operations
        if op.name in (I_CALL64r, I_CALL64m, I_TAILJMPr64, I_TAILJMPm64)
    ]
    assert len(calls) == 1
    call = calls[0]
    expected = I_TAILJMPm64 if tail else I_CALL64m
    assert call.name is expected
    if sibling:
        join = next(op for op in operations if op.name is STATE_JOIN)
        assert join.results[0] in _states(call)
        assert len(join.operands) == 2
        load = next(op for op in operations if op.name is I_MOV64rm)
        assert load.results[0] in _states(join)
        assert call.results[0] not in _states(join)
    else:
        assert call.name is expected
        assert not any(op.name is STATE_JOIN for op in operations)


def test_folded_call_orders_stack_arguments_after_sibling_loads() -> None:
    operations = _operations(
        _select("""
        define void @f(ptr %p, ptr %slot) {
          %a = load i64, ptr %p
          %target = load ptr, ptr %slot
          call void %target(i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
          ret void
        }
    """)
    )
    call = next(op for op in operations if op.name is I_CALL64m)
    join = next(op for op in operations if op.name is STATE_JOIN)
    sibling = next(op for op in operations if op.name is I_MOV64rm)
    assert sibling.results[0] in _states(join)
    assert call.results[0] not in _states(join)
    stores = [op for op in operations if op.name is I_MOV64mr]
    assert len(stores) == 2
    first = next(op for op in stores if join.results[0] in _states(op))
    second = next(op for op in stores if first.results[0] in _states(op))
    assert second.results[0] in _states(call)


@pytest.mark.parametrize("scheduler", ["current", "pressure"])
def test_folded_invoke_retains_siblings_and_its_outgoing_state(
    scheduler: Literal["current", "pressure"],
) -> None:
    source = """
        declare i32 @personality(...)
        define i64 @f(ptr %p, ptr %slot) personality ptr @personality {
          %a = load i64, ptr %p
          %target = load ptr, ptr %slot
          invoke void %target() to label %normal unwind label %lpad
        normal:
          ret i64 %a
        lpad:
          %e = landingpad { ptr, i32 } cleanup
          resume { ptr, i32 } %e
        }
    """
    operations = _operations(_select(source))
    call = next(op for op in operations if op.name is I_CALL64m_INVOKE)
    join = next(op for op in operations if op.name is STATE_JOIN)
    load = next(op for op in operations if op.name is I_MOV64rm)
    assert load.results[0] in _states(join)
    assert call.results[0] not in _states(join)
    assert join.results[0] in _states(call)
    assert all(edge.operands[0].value is call.results[0] for edge in call.block.outs)
    cg_function(x86_context(StringIO(), {}, scheduler=scheduler), _llvm(source), 0)


@pytest.mark.parametrize("indirect", [False, True])
@pytest.mark.parametrize("shared", [False, True])
@pytest.mark.parametrize("scheduler", ["current", "pressure"])
def test_void_invoke_preserves_normal_phi_input(
    indirect: bool, shared: bool, scheduler: Literal["current", "pressure"]
) -> None:
    branch = (
        "br i1 %condition, label %call, label %normal" if shared else "br label %call"
    )
    incoming = "[%value, %call], [7, %entry]" if shared else "[%value, %call]"
    target = "%target" if indirect else "@maythrow"
    source = f"""
        declare void @maythrow()
        declare i32 @personality(...)
        define i64 @f(i1 %condition, i64 %value, ptr %target)
                personality ptr @personality {{
        entry:
          {branch}
        call:
          invoke void {target}() to label %normal unwind label %lpad
        normal:
          %merged = phi i64 {incoming}
          ret i64 %merged
        lpad:
          %exception = landingpad {{ptr, i32}} cleanup
          resume {{ptr, i32}} %exception
        }}
    """
    function = _select(source)
    call = next(
        op
        for op in _operations(function)
        if op.name in (I_CALL64r_INVOKE, I_CALL64pcrel32_INVOKE)
    )
    assert len(call.results) == 1 and call.results[0].type is type_state
    normal, unwind = call.block.outs
    assert normal.operands[0].value is unwind.operands[0].value is call.results[0]
    # Without the second predecessor the PHI has one input and simplifies
    # away, leaving the state alone on the edge.
    assert len(normal.operands) == (2 if shared else 1)
    if shared:
        assert normal.operands[1].value is function.entry().arguments[2]
    x86_split_critical_edges(function)
    assert not call.block.outs[0].operands
    blocks = tuple(function.blocks)
    x86_split_critical_edges(function)
    assert all(a is b for a, b in zip(function.blocks, blocks, strict=True))
    # Follow the live value through call clobbers, edge moves and allocation.
    cg_function(
        x86_context(StringIO(), {}, scheduler=scheduler, check_regalloc=True),
        _llvm(source),
        0,
    )


def test_arithmetic_fold_preserves_load_output_in_join() -> None:
    operations = _operations(
        _select("""
        define i64 @f(ptr %p, ptr %q, i64 %x) {
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          %c = sub i64 %x, %b
          store i64 %a, ptr %p
          ret i64 %c
        }
    """)
    )
    folded = next(op for op in operations if op.name.name == "SUB64rm")
    join = next(op for op in operations if op.name is STATE_JOIN)
    assert folded.results[0] in _states(join)
    other = next(op for op in operations if op.name is I_MOV64rm)
    assert _states(folded) == _states(other)


@pytest.mark.parametrize(
    "end", ["ret void", "unreachable", "br label %loop\nloop:\nbr label %loop"]
)
def test_block_ends_and_closed_cycles_keep_loads(end: str) -> None:
    function = _select(READS.replace("ret void", end))
    operations = _operations(function)
    join = next(op for op in operations if op.name is STATE_JOIN)
    assert len(join.operands) == 2
    assert join.results[0].uses
    assert all(
        block.operations for block in function.blocks if block is not function.exit()
    )


@pytest.mark.parametrize("parallel", [False, True])
def test_dynamic_alloca_preserves_load_policy_and_store_dependencies(
    parallel: bool,
) -> None:
    function = _select(
        """
        define i64 @f(ptr %p, ptr %q, i64 %n) {
          %stack = alloca i8, i64 %n
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          store i64 %a, ptr %stack
          ret i64 %b
        }
    """,
        parallel=parallel,
    )
    operations = _operations(function)
    loads = [op for op in operations if op.name is I_MOV64rm]
    (store,) = [op for op in operations if op.name is I_MOV64mr]
    assert len(loads) == 2
    # The alloca's write of RSP and its copy out as the pointer thread the
    # state; the loads follow it.
    write, pointer = [
        op for op in operations if op.name is I_MOV64rr and len(op.results) == 2
    ]
    if _states(write) != [function.entry().arguments[0]]:
        write, pointer = pointer, write
    assert _states(write) == [function.entry().arguments[0]]
    assert _states(pointer) == [write.results[1]]
    alloca_state = pointer.results[1]
    if parallel:
        assert all(_states(load) == [alloca_state] for load in loads)
        (join,) = [op for op in operations if op.name is STATE_JOIN]
        assert set(_states(join)) == {load.results[0] for load in loads}
        assert _states(store) == [join.results[0]]
    else:
        assert not any(op.name is STATE_JOIN for op in operations)
        first = next(load for load in loads if _states(load) == [alloca_state])
        second = next(load for load in loads if load is not first)
        assert _states(second) == [first.results[0]]
        assert _states(store) == [second.results[0]]
    assert function.entry().outs[0].operands[0].value is store.results[0]


def test_unsupported_unused_effect_cannot_disappear() -> None:
    # No x86 compare-exchange loop computes in fp128.
    rmw = "atomicrmw fadd ptr %p, fp128 0xL00000000000000003FFF000000000000"
    with pytest.raises(ValueError, match="atomicrmw fadd"):
        _select(READS.replace("ret void", f"%c = {rmw} seq_cst\nret void"))


@pytest.mark.parametrize("kind", ["volatile", "atomic"])
def test_ordered_loads_remain_separate_and_serial(kind: str) -> None:
    suffix = "monotonic, align 8" if kind == "atomic" else ""
    operations = _operations(
        _select(f"""
        define i64 @f(ptr %p, ptr %q) {{
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          %c = load {kind} i64, ptr %p {suffix}
          %d = load {kind} i64, ptr %p {suffix}
          %r = sub i64 %c, %d
          ret i64 %r
        }}
    """)
    )
    loads = [op for op in operations if op.name is I_MOV64rm]
    assert len(loads) == 4
    join = next(op for op in operations if op.name is STATE_JOIN)
    first = next(op for op in loads if join.results[0] in _states(op))
    second = next(op for op in loads if first.results[0] in _states(op))
    assert first is not second


@pytest.mark.parametrize("switch", [False, True])
def test_control_flow_edges_forward_the_join(switch: bool) -> None:
    control = (
        "switch i64 %x, label %left [ i64 0, label %right i64 3, label %right ]"
        if switch
        else "%c = icmp eq i64 %x, 0\nbr i1 %c, label %left, label %right"
    )
    function = _select(f"""
        define i64 @f(ptr %p, ptr %q, i64 %x) {{
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          {control}
        left:
          ret i64 %a
        right:
          ret i64 %b
        }}
    """)
    join = next(op for op in _operations(function) if op.name is STATE_JOIN)
    assert join.block.outs
    assert all(edge.operands[0].value is join.results[0] for edge in join.block.outs)


def test_invoke_consumes_join_and_supplies_its_own_edge_state() -> None:
    function = _select("""
        declare i32 @personality(...)
        declare void @effect()
        define void @f(ptr %p, ptr %q) personality ptr @personality {
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          invoke void @effect() to label %normal unwind label %lpad
        normal:
          ret void
        lpad:
          %e = landingpad { ptr, i32 } cleanup
          resume { ptr, i32 } %e
        }
    """)
    join = next(op for op in _operations(function) if op.name is STATE_JOIN)
    call = join.block.terminator()
    assert join.results[0] in _states(call)
    assert len(join.block.outs) == 2
    assert all(edge.operands[0].value is call.results[0] for edge in join.block.outs)


@pytest.mark.parametrize("sibling", [False, True])
def test_read_modify_write_folding_retains_siblings(sibling: bool) -> None:
    operations = _operations(
        _select(f"""
        define void @f(ptr %p, ptr %q) {{
          {"%a = load i64, ptr %p" if sibling else ""}
          %b = load i64, ptr %q
          %inc = add i64 %b, 1
          store i64 %inc, ptr %q
          ret void
        }}
    """)
    )
    update = next(op for op in operations if op.name.name.startswith("ADD64mi"))
    assert any(op.name is STATE_JOIN for op in operations) is sibling
    if sibling:
        join = next(op for op in operations if op.name is STATE_JOIN)
        load = next(op for op in operations if op.name is I_MOV64rm)
        assert load.results[0] in _states(join)
        assert update.results[0] not in _states(join)
        assert join.results[0] in _states(update)


EXECUTION = """
    declare void @llvm.assume(i1)
    define i64 @fold_siblings(ptr %p, ptr %q, ptr %r, i64 %seed) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      %c = load i64, ptr %r
      call void @llvm.assume(i1 true)
      %x = xor i64 %seed, %a
      %y = xor i64 %x, %b
      %z = xor i64 %y, %c
      store i64 99, ptr %p
      ret i64 %z
    }
    define i64 @before_store(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      store i64 99, ptr %q
      %r = sub i64 %a, %b
      ret i64 %r
    }
    define i64 @rmw(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      %inc = add i64 %b, 1
      store i64 %inc, ptr %q
      ret i64 %a
    }
    define i64 @rmw_flags(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      %inc = add i64 %b, 1
      store i64 %inc, ptr %q
      %zero = icmp eq i64 %inc, 0
      %bit = zext i1 %zero to i64
      %r = add i64 %a, %bit
      ret i64 %r
    }
    define i64 @forward(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      call void @llvm.assume(i1 true)
      store i64 99, ptr %p
      %r = sub i64 %a, %b
      ret i64 %r
    }
    define i64 @indirect_target(ptr %p, ptr %slot) {
      %target = load ptr, ptr %slot
      %a = load i64, ptr %p
      %r = call i64 %target(ptr %p, i64 %a, i64 2, i64 3, i64 4, i64 5, i64 6)
      %result = add i64 %r, %a
      ret i64 %result
    }
"""


@pytest.mark.parametrize("scheduler", ["current", "pressure"])
@pytest.mark.parametrize("parallel", [False, True])
def test_selected_groups_execute_with_aliasing_and_calls(
    tmp_path: Path,
    scheduler: Literal["current", "pressure"],
    parallel: bool,
) -> None:
    module = parse(StringIO(EXECUTION))
    assert module is not None
    out = StringIO()
    context = x86_context(
        out,
        {},
        scheduler=scheduler,
        parallel_loads=parallel,
        check_regalloc=True,
    )
    for i, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(context, function, i)
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("execution requires Linux x86-64 and a C toolchain")
    assembly, library = tmp_path / "groups.s", tmp_path / "groups.so"
    assembly.write_text(out.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    compiled = ctypes.CDLL(str(library))
    pointer = ctypes.POINTER(ctypes.c_int64)
    fold_siblings = compiled.fold_siblings
    fold_siblings.argtypes = [pointer, pointer, pointer, ctypes.c_int64]
    fold_siblings.restype = ctypes.c_int64
    for a, b, c, seed in ((23, 7, 41, 13), (-11, 19, -9, -4), (0, 0, 0, 0)):
        left, middle, right = (ctypes.c_int64(v) for v in (a, b, c))
        assert (
            fold_siblings(
                ctypes.byref(left), ctypes.byref(middle), ctypes.byref(right), seed
            )
            == seed ^ a ^ b ^ c
        )
        assert (left.value, middle.value, right.value) == (99, b, c)
        left = ctypes.c_int64(a)
        assert (
            fold_siblings(
                ctypes.byref(left), ctypes.byref(left), ctypes.byref(left), seed
            )
            == seed ^ a
        )
        assert left.value == 99

    for name in ("before_store", "rmw", "forward"):
        run = getattr(compiled, name)
        run.argtypes = [pointer, pointer]
        run.restype = ctypes.c_int64
        for a, b in ((23, 7), (-11, 19), (0, -9)):
            left, right = ctypes.c_int64(a), ctypes.c_int64(b)
            assert run(ctypes.byref(left), ctypes.byref(right)) == (
                a if name == "rmw" else a - b
            )
            assert (left.value, right.value) == {
                "before_store": (a, 99),
                "rmw": (a, b + 1),
                "forward": (99, b),
            }[name]
            left = ctypes.c_int64(a)
            assert run(ctypes.byref(left), ctypes.byref(left)) == (
                a if name == "rmw" else 0
            )
            assert left.value == (a + 1 if name == "rmw" else 99)

    run_flags = compiled.rmw_flags
    run_flags.argtypes = [pointer, pointer]
    run_flags.restype = ctypes.c_int64
    for a, b in ((23, -1), (-11, 19), (-1, -1)):
        left, right = ctypes.c_int64(a), ctypes.c_int64(b)
        assert run_flags(ctypes.byref(left), ctypes.byref(right)) == a + (b == -1)
        assert right.value == b + 1
        left = ctypes.c_int64(a)
        assert run_flags(ctypes.byref(left), ctypes.byref(left)) == a + (a == -1)
        assert left.value == a + 1

    callback_type = ctypes.CFUNCTYPE(ctypes.c_int64, pointer, *([ctypes.c_int64] * 6))

    def effect(
        p: ctypes._Pointer[ctypes.c_int64],
        a: int,
        b: int,
        c: int,
        d: int,
        e: int,
        f: int,
    ) -> int:
        p[0] = 999
        return a + b + c + d + e + f

    callback = callback_type(effect)
    slot = ctypes.cast(callback, ctypes.c_void_p)
    run = compiled.indirect_target
    run.argtypes = [pointer, ctypes.POINTER(ctypes.c_void_p)]
    run.restype = ctypes.c_int64
    for a in (23, -19):
        value = ctypes.c_int64(a)
        assert run(ctypes.byref(value), ctypes.byref(slot)) == 2 * a + 20
        assert value.value == 999


@pytest.mark.parametrize("opcode", ["sdiv", "udiv", "srem", "urem"])
@pytest.mark.parametrize("sibling_first", [False, True])
def test_folded_divisor_retains_sibling_loads(opcode: str, sibling_first: bool) -> None:
    loads = ["%b = load i64, ptr %p", "%other = load i64, ptr %q"]
    if sibling_first:
        loads.reverse()
    operations = _operations(
        _select(f"""
        define i64 @f(i64 %a, ptr %p, ptr %q) {{
            {loads[0]}
            {loads[1]}
            %r = {opcode} i64 %a, %b
            store i64 %r, ptr %p
            ret i64 %r
        }}
    """)
    )
    divide = next(op for op in operations if op.name.name in ("DIV64m", "IDIV64m"))
    sibling = next(op for op in operations if op.name is I_MOV64rm)
    join = next(op for op in operations if op.name is STATE_JOIN)
    assert sibling.results[0] in _states(join)
    assert divide.results[0] not in _states(join)
    assert join.results[0] in _states(divide)
    store = next(op for op in operations if op.name is I_MOV64mr)
    assert _states(store) == [divide.results[0]]


@pytest.mark.parametrize("opcode", ["add", "sub", "and", "or", "xor"])
@pytest.mark.parametrize("bits", [8, 16])
def test_narrow_arithmetic_fold_preserves_sibling_states(
    opcode: str, bits: int
) -> None:
    operations = _operations(
        _select(f"""
        define i{bits} @f(ptr %p, ptr %q, i{bits} %x) {{
            %a = load i{bits}, ptr %p
            %b = load i64, ptr %q
            %r = {opcode} i{bits} %x, %a
            store i64 %b, ptr %q
            ret i{bits} %r
        }}
    """)
    )
    folded = next(
        op for op in operations if op.name.name == f"{opcode.upper()}{bits}rm"
    )
    join = next(op for op in operations if op.name is STATE_JOIN)
    sibling = next(op for op in operations if op.name is I_MOV64rm)
    assert folded.results[0] in _states(join)
    assert sibling.results[0] in _states(join)
    assert _states(folded) == _states(sibling)
