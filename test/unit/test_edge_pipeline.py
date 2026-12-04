from __future__ import annotations

from io import StringIO

import pytest

from mir.critical_edges import split_critical_edges
from mir.verify import MIVerifyContext, check_function
from scheduler.block_layout import layout_blocks
from scheduler.schedule import schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function
from x86.frame import x86_layout_frame
from x86.gen import instructions
from x86.gen.instructions import I_JMP_1
from x86.mutate import make_jump
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _choose_assembly(width: int) -> str:
    function = parse_mir_fragment(
        StringIO(
            """
        func @choose {
          ^entry(%s:state, %a:x.rdi, %b:x.rsi):
            %flags:x.eflags = x.TEST32rr %a:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
            x.JCC_1 [$x.equal] %flags:x.eflags
            > ^join %s, %a
            > ^join %s, %b
          ^join(%state:state, %value:x.gr64):
            x.RET64
            > ^exit %state, %value
          ^exit(%end:state, %result:x.rax):
        }
    """.replace("JCC_1", f"JCC_{width}")
        )
    )[0]
    entry = function.entry()
    taken, not_taken = entry.outs
    a, b = entry.arguments[1:]
    schedule_function(function, UNSPILLABLE_REGISTERS)
    for block in split_critical_edges(function):
        assert not block.operations
        make_jump(block)
    assert taken.source is not not_taken.source
    assert entry.outs[0].dest is taken.source
    assert entry.outs[1].dest is not_taken.source
    assert function.blocks[1] is not_taken.source
    assert function.blocks[2] is taken.source
    assert taken.operands[1].value is a
    assert not_taken.operands[1].value is b
    assert taken.source.terminator().name is I_JMP_1
    assert not_taken.source.terminator().name is I_JMP_1
    x86_allocate_registers(function)
    x86_layout_frame(function)
    x86_prologue_epilogue(function)
    for block in function.blocks:
        for operation in block.operations:
            if operation.name is I_JMP_1:
                operation.name = getattr(instructions, f"I_JMP_{width}")
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)
    out = StringIO()
    layout_blocks(function)
    x86_emit_function(out, "choose", function)
    assembly = out.getvalue()
    assert "\tje\t" in assembly or "\tjne\t" in assembly
    assert "\tretq\n" in assembly
    assert "%rdi" in assembly and "%rsi" in assembly
    return assembly


@pytest.mark.parametrize("width", [1, 2, 4])
def test_parallel_edges_keep_their_arguments_through_allocation_and_emission(
    width: int,
) -> None:
    assert _choose_assembly(width) == _choose_assembly(1)
