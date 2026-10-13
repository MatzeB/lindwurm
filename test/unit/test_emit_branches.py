from __future__ import annotations

from io import StringIO

import pytest

from analysis.block_frequency import (
    compute_block_frequencies,
    compute_branch_probabilities,
)
from analysis.function_cost import estimate_function_cost
from graph.loops import compute_loopinfo
from ir.ir import predecessor_blocks, successor_blocks
from mir.mifunction import BLOCKS_LAYOUTED
from mir.verify import MIVerifyContext, check_function
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86 import emit
from x86.cost import X86CostModel


@pytest.mark.parametrize("instruction", ["x.JRCXZ %count:x.rcx", "x.LOOP"])
@pytest.mark.parametrize("next_target", ["taken", "not_taken", "same"])
def test_fixed_branch_retains_its_instruction_and_label(
    instruction: str, next_target: str
) -> None:
    not_taken_body = (
        "x.JMP_1\n    > ^taken %s2"
        if next_target == "same"
        else "x.RET64\n    > ^exit %s2"
    )
    function = parse_mir_fragment(
        StringIO(f"""func @example scheduled registers_assigned {{
  ^entry(%s:state, %count:x.rcx):
    {instruction}
    > ^taken %s
    > ^not_taken %s
  ^taken(%s1:state):
    x.RET64
    > ^exit %s1
  ^not_taken(%s2:state):
    {not_taken_body}
  ^exit(%s3:state):
}}
""")
    )[0]
    entry, taken, not_taken, exit_block = function.blocks
    layout_blocks(function)
    # Exercise either physical successor; fixed branches cannot invert.
    order = [entry, taken, not_taken]
    if next_target == "not_taken":
        order = [entry, not_taken, taken]
    elif next_target == "same":
        order = [entry, taken]
        assert entry.outs[1].dest is taken
    function.blocks[:] = [*order, exit_block]
    assert function.has_property(BLOCKS_LAYOUTED)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    out = StringIO()
    model = X86CostModel(instruction=3)
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(
        loops, compute_branch_probabilities(loops, successor_blocks)
    )
    estimated = estimate_function_cost(function, frequencies, model)
    assert emit.x86_emit_function(out, function.name, function) is None
    assembly = out.getvalue()
    emitted_instructions = [
        line for line in assembly.splitlines() if line.startswith("\t")
    ]
    assert estimated.static == len(emitted_instructions) * model.instruction
    assert estimated.weighted == (9.0 if next_target == "taken" else 6.0)
    mnemonic = instruction.split()[0].split(".")[-1].lower()
    label = f".LBB0_{order.index(taken)}"
    assert f"\t{mnemonic}\t{label}\n" in assembly
    assert f"{label}:\n" in assembly
    assert assembly.count("\tjmp\t") == (next_target == "taken")
