"""Edge restores must be represented by final SSA links, including after parsing."""

from __future__ import annotations

from io import StringIO

from ir.ir import BlockArgument, OpOperand, OpResult
from ir_opt.placement import place_operations
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.instructions import I_MOV64rm
from x86.isel import x86_select_instructions
from x86.mutate import make_jump
from x86.parse import parse_mir
from x86.print import print_context
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers
from x86.registers import R_RDI


def _allocated_diamond() -> MIFunction:
    module = parse(
        StringIO("""
        declare void @callee()
        define i32 @restore(i32 %a, i32 %condition) {
        entry:
          %cond = icmp eq i32 %condition, 0
          br i1 %cond, label %skip, label %call
        skip:
          br label %join
        call:
          call void @callee()
          br label %join
        join:
          %result = add i32 %a, 1
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = x86_select_instructions(
        next(f for f in module.functions if f.name == "restore")
    )
    x86_combine(function)
    place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())
    schedule_function(function, UNSPILLABLE_REGISTERS)
    for block in split_critical_edges(function):
        make_jump(block)
    x86_allocate_registers(function)
    return function


def _errors(function: MIFunction) -> str:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return "\n".join(ctx.errors)


def test_edge_reload_and_original_value_merge_through_a_block_argument() -> None:
    function = _allocated_diamond()
    assert not _errors(function)
    join = next(block for block in function.blocks if block.name == "join")
    preserved = next(arg for arg in join.arguments if assigned_register(arg) is R_RDI)
    sources = [edge.operands[preserved.index].value for edge in join.ins]
    assert any(isinstance(value, BlockArgument) for value in sources)
    assert any(
        isinstance(value, OpResult) and value.owner.name is I_MOV64rm
        for value in sources
    )
    assert any(
        isinstance(use, OpOperand) and use.owner.block is join for use in preserved.uses
    )

    # Serializing and parsing discards every allocator object. The resulting
    # function must still carry everything needed to verify its allocation.
    out = StringIO()
    print_function(print_context(out), function)
    parsed = list(parse_mir(StringIO(out.getvalue())))
    assert len(parsed) == 1
    assert not _errors(parsed[0])


def test_old_unrewritten_use_is_rejected_even_with_the_correct_register() -> None:
    function = _allocated_diamond()
    original = next(
        arg for arg in function.entry().arguments if assigned_register(arg) is R_RDI
    )
    join = next(block for block in function.blocks if block.name == "join")
    preserved = next(arg for arg in join.arguments if assigned_register(arg) is R_RDI)
    operand = next(
        use
        for use in preserved.uses
        if isinstance(use, OpOperand) and use.owner.block is join
    )
    operand.set(original)
    assert "Clobber overwrites live value" in _errors(function)
