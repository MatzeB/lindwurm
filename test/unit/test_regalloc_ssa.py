"""Edge restores must be represented by final SSA links, including after parsing."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

from ir.ir import BlockArgument, OpResult
from ir_opt.cse import cse_region
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from mir.verify_registers import assigned_register
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.instructions import I_MOV64rm
from x86.isel import x86_select_instructions
from x86.mutate import make_jump
from x86.parse import parse_mir
from x86.print import print_context
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers
from x86.registers import R_R15


def _allocated_ack() -> MIFunction:
    with (Path(__file__).parents[1] / "ack.ll").open(encoding="utf-8") as source:
        module = parse(source)
    assert module is not None
    function = x86_select_instructions(
        next(f for f in module.functions if f.name == "ack")
    )
    cse_region(function)
    x86_combine(function)
    schedule_function(function, UNSPILLABLE_REGISTERS)
    split_critical_edges(function, make_jump)
    x86_allocate_registers(function)
    return function


def _errors(function: MIFunction) -> str:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return "\n".join(ctx.errors)


def test_edge_reload_and_original_value_merge_through_a_block_argument() -> None:
    function = _allocated_ack()
    assert not _errors(function)
    return_block = next(block for block in function.blocks if block.name == "if_then")
    preserved = next(
        arg for arg in return_block.arguments if assigned_register(arg) is R_R15
    )
    sources = [
        edge.owner.operands[edge.number + 1 + preserved.index].value
        for edge in return_block.uses
    ]
    assert any(isinstance(value, BlockArgument) for value in sources)
    assert any(
        isinstance(value, OpResult) and value.owner.name is I_MOV64rm
        for value in sources
    )
    assert any(use.owner is return_block.terminator() for use in preserved.uses)

    # Serializing and parsing discards every allocator object. The resulting
    # function must still carry everything needed to verify its allocation.
    out = StringIO()
    print_function(print_context(out), function)
    parsed = list(parse_mir(StringIO(out.getvalue())))
    assert len(parsed) == 1
    assert not _errors(parsed[0])


def test_old_unrewritten_use_is_rejected_even_with_the_correct_register() -> None:
    function = _allocated_ack()
    original = next(
        arg for arg in function.entry().arguments if assigned_register(arg) is R_R15
    )
    return_block = next(block for block in function.blocks if block.name == "if_then")
    preserved = next(
        arg for arg in return_block.arguments if assigned_register(arg) is R_R15
    )
    operand = next(
        use for use in preserved.uses if use.owner is return_block.terminator()
    )
    operand.set(original)
    assert "Register overlap" in _errors(function)
