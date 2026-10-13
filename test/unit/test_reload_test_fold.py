"""A self-test consumes a spilled value once, at the tested width."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.mioperation import operand_constraints
from mir.verify import MIVerifyContext, check_function
from regalloc.check import check_value_flow, snapshot_value_flow
from test.mir.fixtures import parse_mir_fragment
from x86.gen.registers import CLS_GR64, R_RSP
from x86.mutate import fold_reload, spill
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers


@pytest.mark.parametrize(
    "bits,subregister",
    [(8, "<sub_8bit>"), (16, "<sub_16bit>"), (32, "<sub_32bit>"), (64, "")],
)
@pytest.mark.parametrize("index", [0, 1])
def test_fold_self_test_preserves_flags_and_value_flow(
    bits: int, subregister: str, index: int
) -> None:
    (function,) = parse_mir_fragment(
        StringIO(
            f"func @f scheduled registers_assigned {{\n"
            "      ^entry(%s:state, %x:x.rdi):\n"
            "        %f:state = g.frame_setup %s:state\n"
            f"            %flags:x.eflags = x.TEST{bits}rr %x:x.gr64{subregister}, "
            f"%x:x.gr64{subregister}\n"
            "        x.RET64\n"
            "        > ^exit %f, %x\n"
            "        ^exit(%s2:state, %ret:x.rdi):\n"
            "      frame { slot: size=8, align=8, does_not_escape=true, "
            "model=direct }\n"
            "    }"
        )
    )
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    test = next(
        op for op in function.entry().operations if op.name.name == f"TEST{bits}rr"
    )
    spill(test, function.entry().arguments[1], function.stack_objects[0])
    flags = test.results[0]
    folded = fold_reload(test, index, function.stack_objects[0])
    assert folded is not None
    replacement, moved = folded
    assert replacement.name.name == f"CMP{bits}mi{'32' if bits == 64 else ''}"
    assert flags.owner is replacement
    assert getattr(replacement.properties, "src2", None) == 0
    assert not moved
    assert len(replacement.operands) == len(operand_constraints(replacement))
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    assert not check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)


def test_distinct_test_operands_are_not_a_self_test() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @f scheduled {
      ^entry(%s:state, %x:x.rdi, %y:x.rsi):
        %flags:x.eflags = x.TEST8rr %x:x.gr64<sub_8bit>, %y:x.gr64<sub_8bit>
        x.RET64
        > ^exit %s, %x
        ^exit(%s2:state, %ret:x.rdi):
      frame { slot: size=8, align=8, does_not_escape=true, model=direct }
    }""")
    )
    test = function.entry().operations[0]
    assert fold_reload(test, 0, function.stack_objects[0]) is None
    assert fold_reload(test, 1, function.stack_objects[0]) is None


@pytest.mark.parametrize("live_out", [False, True])
def test_allocator_folds_both_reads_only_when_the_byte_dies(live_out: bool) -> None:
    clobbers = sum(r.register_units for r in CLS_GR64 if r is not R_RSP)
    (function,) = parse_mir_fragment(
        StringIO(f"""func @f scheduled {{
      ^entry(%s:state, %x:x.rdi):
        %sc:state = x.CALL64pcrel32 @clobber@PLT, {clobbers:#x} | %s:state
        %flags:x.eflags = x.TEST8rr %x:x.gr64<sub_8bit>, %x:x.gr64<sub_8bit>
        %result:x.gr64<sub_8bit> = x.SETCCr $x.equal | %flags:x.eflags
        x.RET64
        > ^exit %sc, %result, {"%x" if live_out else "%result"}
        ^exit(%s2:state, %ret:x.rax, %extra:x.rdx):
    }}""")
    )
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    x86_allocate_registers(function)
    operations = [op.name.name for block in function for op in block]
    assert ("CMP8mi" in operations) is not live_out
    assert ("TEST8rr" in operations) is live_out
    assert ("MOV64rm" in operations) is live_out
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    assert not check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
