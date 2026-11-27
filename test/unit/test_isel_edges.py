from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from ir.critical_edges import split_edge
from ir.ir import (
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OpOperand,
)
from ir.verify import VerifyContext, check_block
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import (
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import frame_setup
from mir.mistate import type_state
from mir.verify import MIVerifyContext, check_function
from x86.gen.instructions import (
    I_JCC_1,
    I_JMP_1,
    I_RET64,
    I_TAILJMPd64,
    TAILJMPd64Properties,
)
from x86.gen.registers import R_RAX
from x86.isel.lowering import lower_to_x86
from x86.operands import (
    BranchTargetOperand,
    ImmediateSourceProperties,
)
from x86.policy import x86_policy


def _select(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    llvm_function = next(
        function for function in module.functions if function.basic_blocks
    )
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    ctx = MIVerifyContext()
    check_function(ctx, function)
    for block in function.blocks:
        for operation in block.operations:
            assert len(operation.operands) == len(operand_constraints(operation))
            assert all(isinstance(operand, OpOperand) for operand in operation.operands)
        for edge in block.outs:
            assert all(
                isinstance(operand, BlockEdgeOperand) for operand in edge.operands
            )
            assert edge.operands[0].value.type is type_state
    assert not ctx.errors, "\n".join(ctx.errors)
    return function


def _block(function: MIFunction, name: str) -> Block:
    return next(block for block in function.blocks if get_value_name(block) == name)


def _check_callee_saves(function: MIFunction, edge: BlockEdge, first: int) -> None:
    for argument, operand in zip(
        function.exit().arguments[first:], edge.operands[first:], strict=True
    ):
        assert isinstance(argument.type, FixedRegisterResult)
        value = operand.value
        assert isinstance(value.owner, Block) and value.owner is function.entry()
        assert isinstance(value.type, FixedRegisterResult)
        assert value.type.register is argument.type.register


@pytest.mark.parametrize("returns_value", [False, True])
def test_return_values_and_callee_saves_are_edge_operands(returns_value: bool) -> None:
    source = (
        "define i32 @test(i32 %a) { ret i32 %a }"
        if returns_value
        else "define void @test() { ret void }"
    )
    function = _select(source)
    block = function.entry()
    assert block.terminator().name is I_RET64 and not block.terminator().operands
    edge = block.outs[0]
    assert edge.dest is function.exit()
    assert edge.operands[0].value is block.arguments[0]
    if returns_value:
        assert edge.operands[1].value is block.arguments[1]
        constraint = function.exit().arguments[1].type
        assert (
            isinstance(constraint, FixedRegisterResult) and constraint.register is R_RAX
        )
    _check_callee_saves(function, edge, 2 if returns_value else 1)


def test_diamond_phi_and_implicit_branch_target() -> None:
    function = _select("""
        define i32 @test(i32 %a) {
        start:
            %condition = icmp slt i32 %a, 0
            br i1 %condition, label %left, label %right
        left:
            br label %join
        right:
            br label %join
        join:
            %result = phi i32 [%a, %left], [7, %right]
            ret i32 %result
        }
    """)
    entry, left, right, join = (
        function.entry(),
        _block(function, "left"),
        _block(function, "right"),
        _block(function, "join"),
    )
    branch = entry.terminator()
    assert branch.name is I_JCC_1 and len(branch.operands) == 1
    assert [edge.dest for edge in entry.outs] == [left, right]
    assert branch.name.control_flow is ControlFlowShape.CONDITIONAL
    assert not hasattr(branch.properties, "dst")
    spec = I_JCC_1.OP_dst
    assert isinstance(spec, BranchTargetOperand) and not hasattr(spec, "operand_index")
    for predecessor in (left, right):
        jump = predecessor.terminator()
        assert jump.name is I_JMP_1 and not jump.operands
        assert jump.name.control_flow is ControlFlowShape.JUMP
        assert not hasattr(jump.properties, "dst")
    assert len(join.arguments) == 2
    assert left.outs[0].operands[1].value is entry.arguments[1]
    constant = right.outs[0].operands[1].value
    assert (
        isinstance(constant.owner, Operation)
        and cast(ImmediateSourceProperties, constant.owner.properties).src == 7
    )
    assert join.outs[0].operands[1].value is join.arguments[1]


def test_phi_loop_initializes_arguments_once_and_resolves_backedge() -> None:
    function = _select("""
        define i32 @test(i32 %limit) {
        start:
            br label %loop
        loop:
            %i = phi i32 [0, %start], [%next, %loop]
            %next = add i32 %i, 1
            %again = icmp slt i32 %next, %limit
            br i1 %again, label %loop, label %done
        done:
            ret i32 %next
        }
    """)
    loop, done = _block(function, "loop"), _block(function, "done")
    assert len(loop.arguments) == 2 and len(loop.ins) == 2
    assert [edge.dest for edge in loop.outs] == [loop, done]
    backedge = loop.outs[0]
    assert backedge.operands[0].value is loop.arguments[0]
    result = backedge.operands[1].value
    assert isinstance(result.owner, Operation) and result.owner.block is loop
    assert any(operand.value is loop.arguments[1] for operand in result.owner.operands)
    assert done.outs[0].operands[1].value is result


def test_conditional_branch_keeps_distinct_edges_to_same_destination() -> None:
    function = _select("""
        define i32 @test(i32 %a) {
        start:
            %condition = icmp eq i32 %a, 0
            br i1 %condition, label %join, label %join
        join:
            %value = phi i32 [%a, %start], [%a, %start]
            ret i32 %value
        }
    """)
    source, join = function.entry(), _block(function, "join")
    first, second = source.outs
    assert first is not second and first.dest is second.dest is join
    assert join.ins == [first, second]
    # The PHI of one value simplifies away; each edge keeps its own state.
    assert len(first.operands) == len(second.operands) == 1
    assert first.operands[0].value is second.operands[0].value
    assert first.operands[0] is not second.operands[0]


def test_edges_carry_state_after_store_and_load() -> None:
    function = _select("""
        define i32 @test(ptr %p, i32 %value) {
        start:
            store i32 %value, ptr %p
            br label %read
        read:
            %loaded = load i32, ptr %p
            ret i32 %loaded
        }
    """)
    entry, read = function.entry(), _block(function, "read")
    stored = entry.outs[0].operands[0].value
    assert isinstance(stored.owner, Operation) and stored.owner.block is entry
    assert stored.owner.operands[0].value is entry.arguments[0]
    loaded = read.outs[0].operands[1].value
    assert isinstance(loaded.owner, Operation) and loaded.owner.block is read
    assert loaded.owner.operands[0].value is read.arguments[0]
    assert read.outs[0].operands[0].value is loaded.owner.results[0]


@pytest.mark.parametrize("returns_value", [False, True])
def test_tailcall_outputs_and_callee_saves_are_on_exit_edge(
    returns_value: bool,
) -> None:
    ty, call_result, ret = (
        ("i32", "%r = ", "ret i32 %r") if returns_value else ("void", "", "ret void")
    )
    function = _select(f"""
        declare {ty} @callee(i32)
        define {ty} @test(i32 %a) {{
            {call_result}call {ty} @callee(i32 %a)
            {ret}
        }}
    """)
    entry = function.entry()
    tail = entry.terminator()
    assert tail.name is I_TAILJMPd64
    assert tail.props(TAILJMPd64Properties).dst.symbol_or_stackaddress == "callee"
    # A tail jump needs the restored incoming stack, not body alignment.
    assert len(tail.operands) == 2
    assert tail.operands[0].value is entry.arguments[0]
    assert tail.operands[1].value is entry.arguments[1]
    assert isinstance(operand_constraints(tail)[1], FixedRegisterOperand)
    edge = entry.outs[0]
    assert edge.dest is function.exit()
    assert edge.operands[0].value is tail.results[0]
    if returns_value:
        assert edge.operands[1].value is tail.results[1]
    _check_callee_saves(function, edge, 2 if returns_value else 1)


def test_ordinary_call_preserves_operation_operands_and_state() -> None:
    function = _select("""
        declare i32 @callee(i32)
        define i32 @test(i32 %a) {
            %r = call i32 @callee(i32 %a)
            %next = add i32 %r, 1
            ret i32 %next
        }
    """)
    entry = function.entry()
    assert entry.terminator().name is I_RET64
    call = next(
        operation for operation in entry if operation.name.name == "CALL64pcrel32"
    )
    assert len(call.operands) == 3
    assert call.operands[2].value is frame_setup(function)
    edge = entry.outs[0]
    assert edge.operands[0].value is call.results[0]


def test_multiple_phis_keep_argument_order_and_pointer_values() -> None:
    function = _select("""
        define ptr @test(i32 %flag, ptr %p) {
        start:
            %condition = icmp eq i32 %flag, 0
            br i1 %condition, label %left, label %right
        left:
            br label %join
        right:
            br label %join
        join:
            %count = phi i32 [1, %left], [2, %right]
            %chosen = phi ptr [%p, %left], [null, %right]
            store i32 %count, ptr %p
            ret ptr %chosen
        }
    """)
    join = _block(function, "join")
    assert len(join.arguments) == 3
    for name, count in (("left", 1), ("right", 2)):
        edge = _block(function, name).outs[0]
        count_value = edge.operands[1].value
        assert (
            isinstance(count_value.owner, Operation)
            and cast(ImmediateSourceProperties, count_value.owner.properties).src
            == count
        )
        pointer = edge.operands[2].value
        if name == "left":
            assert pointer is function.entry().arguments[2]
        else:
            assert (
                isinstance(pointer.owner, Operation)
                and cast(ImmediateSourceProperties, pointer.owner.properties).src == 0
            )
    assert join.outs[0].operands[1].value is join.arguments[2]
    state = join.outs[0].operands[0].value
    assert isinstance(state.owner, Operation)
    assert any(operand.value is join.arguments[1] for operand in state.owner.operands)


@pytest.mark.parametrize("has_store", [False, True])
def test_builtin_state_forwarding_resolves_edge_operands(has_store: bool) -> None:
    store = "store i32 %value, ptr %p" if has_store else ""
    function = _select(f"""
        declare i32 @llvm.abs.i32(i32, i1)
        define i32 @test(i32 %value, ptr %p) {{
        start:
            {store}
            %a = call i32 @llvm.abs.i32(i32 %value, i1 false)
            br label %done
        done:
            ret i32 %a
        }}
    """)
    entry = function.entry()
    state = entry.outs[0].operands[0].value
    if has_store:
        assert isinstance(state.owner, Operation) and state.owner.name.name == "MOV32mr"
        assert state.owner.operands[0].value is entry.arguments[0]
    else:
        assert state is entry.arguments[0]


@pytest.mark.parametrize("edge_index", [0, 1])
def test_split_branch_edge_keeps_implicit_target(edge_index: int) -> None:
    function = _select("""
        define i32 @test(i32 %a) {
        start:
            %condition = icmp eq i32 %a, 0
            br i1 %condition, label %join, label %join
        join:
            %value = phi i32 [%a, %start], [%a, %start]
            ret i32 %value
        }
    """)
    source = function.entry()
    branch = source.terminator()
    properties = branch.properties
    edge = source.outs[edge_index]
    other = source.outs[1 - edge_index]
    dest = edge.dest
    operands = list(edge.operands)

    split = split_edge(function, edge)
    assert not split.operations
    new_mi_operation(I_JMP_1, split)
    assert source.terminator() is branch and branch.properties is properties
    assert source.outs[edge_index].dest is split
    assert source.outs[1 - edge_index] is other
    assert split.outs == [edge] and edge.dest is dest
    assert edge.operands == operands
    assert split.terminator().name is I_JMP_1
    ctx = VerifyContext()
    for block in function.blocks:
        check_block(ctx, function, block, is_end=block is function.exit())
    assert not ctx.errors, "\n".join(ctx.errors)
