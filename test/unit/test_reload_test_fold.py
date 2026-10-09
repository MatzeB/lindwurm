"""A self-test consumes a spilled value once, at the tested width."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.mioperation import operand_constraints
from mir.verify import MIVerifyContext, check_function
from regalloc.check import check_value_flow, snapshot_value_flow
from x86.gen.registers import CLS_GR64, R_RSP
from x86.mutate import fold_reload, spill
from x86.parse import parse_mir
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers


@pytest.mark.parametrize(
    "bits,subregister",
    [(8, "@sub_8bit"), (16, "@sub_16bit"), (32, "@sub_32bit"), (64, "")],
)
@pytest.mark.parametrize("index", [0, 1])
def test_fold_self_test_preserves_flags_and_value_flow(
    bits: int, subregister: str, index: int
) -> None:
    (function,) = parse_mir(
        StringIO(f"""mi_function f scheduled registers_assigned {{
      entry(s:state, x:%RDI) {{
        f:state = FrameSetup s:state
        flags:%EFLAGS = TEST{bits}rr x:GR64{subregister}, x:GR64{subregister}
        RET64
      exit: f, x
      }}
      exit(s2:state, ret:%RDI) {{ }}
      frame {{ slot: size=8, align=8, does_not_escape=true, model=direct }}
    }}""")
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
    (function,) = parse_mir(
        StringIO("""mi_function f scheduled {
      entry(s:state, x:%RDI, y:%RSI) {
        flags:%EFLAGS = TEST8rr x:GR64@sub_8bit, y:GR64@sub_8bit
        RET64
      exit: s, x
      }
      exit(s2:state, ret:%RDI) { }
      frame { slot: size=8, align=8, does_not_escape=true, model=direct }
    }""")
    )
    test = function.entry().operations[0]
    assert fold_reload(test, 0, function.stack_objects[0]) is None
    assert fold_reload(test, 1, function.stack_objects[0]) is None


def test_allocator_folds_both_reads_of_a_spilled_byte() -> None:
    clobbers = sum(r.register_units for r in CLS_GR64 if r is not R_RSP)
    (function,) = parse_mir(
        StringIO(f"""mi_function f scheduled {{
      entry(s:state, x:%RDI) {{
        sc:state = CALL64pcrel32 clobber@PLT, {clobbers:#x} | s:state
        flags:%EFLAGS = TEST8rr x:GR64@sub_8bit, x:GR64@sub_8bit
        result:GR64@sub_8bit = SETCCr EQUAL | flags:%EFLAGS
        RET64
      exit: sc, result
      }}
      exit(s2:state, ret:%RAX) {{ }}
    }}""")
    )
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    x86_allocate_registers(function)
    operations = [op.name.name for block in function for op in block]
    assert "CMP8mi" in operations
    assert "TEST8rr" not in operations
    assert "MOV64rm" not in operations
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    assert not check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
