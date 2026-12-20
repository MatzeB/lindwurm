from __future__ import annotations

from io import StringIO

from ir_transform.placement import place_operations
from mir.analyses import dominators
from mir.mifunction import SCHEDULED, MIFunction
from mir.verify import MIVerifyContext, check_function
from passes.run import PassRunContext
from scheduler.schedule import schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.regalloc import UNSPILLABLE_REGISTERS

# `then` and `else` are siblings: neither dominates the other, and only `entry`
# dominates `join`.
DIAMOND = """\
func @f {
  ^entry(%v:state, %v.0:x.rdi, %v.1:x.rsi):
    %v.2:x.eflags = x.TEST32rr %v.1:x.gr64<sub_32bit>, %v.1:x.gr64<sub_32bit>
    x.JCC_1 [$x.equal] %v.2:x.eflags
    > ^then %v
    > ^else %v
  ^then(%v.3:state):
    %v.4:x.gr64<sub_32bit> = x.LEA64_32r [1(#0)] %v.0:x.gr64
    x.JMP_1
    > ^join %v.3, %v.4
  ^else(%v.5:state):
    %v.6:x.gr64<sub_32bit> = x.LEA64_32r [2(#0)] VALUE
    x.JMP_1
    > ^join %v.5, %v.6
  ^join(%v.7:state, %v.8:x.gr64):
    x.RET64
    > ^exit %v.7, %v.8
  ^exit(%v.9:state, %v.10:x.rax):
}
"""


def _parse(text: str) -> MIFunction:
    return parse_mir_fragment(StringIO(text))[0]


def _errors(function: MIFunction) -> list[str]:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return ctx.errors


def test_definition_in_dominator_is_accepted() -> None:
    assert _errors(_parse(DIAMOND.replace("VALUE", "%v.0:x.gr64"))) == []


def test_definition_in_sibling_block_is_rejected() -> None:
    errors = _errors(_parse(DIAMOND.replace("VALUE", "%v.4:x.gr64")))
    assert errors == [
        "Block ^else: Operation x.LEA64_32r: OpOperand 0: defined in block ^then, "
        "which does not dominate the use"
    ]


def test_edge_operand_has_to_be_dominated_too() -> None:
    text = DIAMOND.replace("VALUE", "%v.0:x.gr64").replace(
        "> ^join %v.5, %v.6", "> ^join %v.5, %v.4"
    )
    errors = _errors(_parse(text))
    assert errors == [
        "Block ^else: BlockEdge operand 1: defined in block ^then, which does not "
        "dominate the use"
    ]


def test_order_within_a_block_counts_once_scheduled() -> None:
    text = DIAMOND.replace("VALUE", "%v.0:x.gr64").replace(
        "    x.JMP_1\n    > ^join %v.3, %v.4",
        "    %v.11:x.gr64<sub_32bit> = x.LEA64_32r [3(#0)] %v.4:x.gr64\n"
        "    x.JMP_1\n    > ^join %v.3, %v.11",
    )
    function = _parse(text)
    then = function.blocks[1]
    first, second, jump = then.operations
    then.operations = [second, first, jump]
    # Before scheduling a block is a set of operations.
    assert _errors(function) == []
    function.add_property(SCHEDULED)
    assert _errors(function) == [
        (
            "Block ^then: Operation x.LEA64_32r: OpOperand 0: "
            "used before x.LEA64_32r defines it"
        )
    ]


def test_placement_and_scheduling_keep_dominance() -> None:
    function = _parse(DIAMOND.replace("VALUE", "%v.0:x.gr64"))
    place_operations(function, UNSPILLABLE_REGISTERS)
    assert _errors(function) == []
    schedule_function(function, UNSPILLABLE_REGISTERS)
    assert _errors(function) == []


def test_audit_checks_sibling_order_after_false_preservation() -> None:
    function = _parse(DIAMOND.replace("VALUE", "%v.0:x.gr64"))
    run = PassRunContext()
    am = run.analyses(function)
    tree = am.get_analysis(dominators)
    assert tree.root.children
    function.entry().outs.reverse()
    am.mark_cfg_analyses_preserved()
    am.finish()
    ctx = MIVerifyContext()
    check_function(ctx, function, full=False)
    assert not ctx.errors
    check_function(ctx, function, am=run.analyses(function))
    assert "Stale analysis dominators" in ctx.errors[0]
    assert "preorder" in ctx.errors[0]


def test_light_checks_edges_but_leaves_uses_to_full() -> None:
    function = _parse(DIAMOND.replace("VALUE", "%v.4:x.gr64"))
    ctx = MIVerifyContext()
    check_function(ctx, function, full=False)
    assert not ctx.errors
    function.entry().outs[0].dest.ins.clear()
    check_function(ctx, function, full=False)
    assert any("Inconsistent incoming" in error for error in ctx.errors)
