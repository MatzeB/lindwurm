from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import KEEP, TERMINATOR, Operation
from isel import generic_ops as g
from mir.block_address import BLOCK_ADDRESS_BRANCH
from mir.jump_table import JUMP_TABLE_DISPATCH
from mir.mioperation import (
    MI_OPERATION,
    MIOperationName,
    MIOperationProperties,
    mioperation_name,
)
from mir.traits import NO_CODE
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function


def test_generic_operation_names_are_machine_pseudos() -> None:
    for opcode in g.GENERIC_OPERATION_NAMES.values():
        assert isinstance(opcode, MIOperationName)
        assert opcode.asmstring is None
        # Generic values still use semantic types, not register operand specs.
        assert not opcode.has_trait(MI_OPERATION)
    assert g.I_JumpTable.traits == {TERMINATOR, JUMP_TABLE_DISPATCH}
    assert g.I_IndirectBr.traits == {TERMINATOR, BLOCK_ADDRESS_BRANCH}
    for opcode in (g.I_LandingPad, g.I_CatchPad, g.I_CleanupPad):
        assert opcode.traits == {KEEP}


@pytest.mark.parametrize("generic", [False, True])
def test_emitter_rejects_unlowered_pseudo(generic: bool) -> None:
    opcode = (
        g.I_DbgRecord
        if generic
        else mioperation_name("unlowered", None, MIOperationProperties, ())
    )
    with pytest.raises(AssertionError, match=f"Unlowered operation: {opcode.name}"):
        _emit_with(opcode)


def test_empty_assembly_template_is_not_an_unlowered_pseudo() -> None:
    opcode = mioperation_name("empty", "", MIOperationProperties, ())
    assert "retq" in _emit_with(opcode)


def test_no_code_pseudo_needs_no_assembly_template() -> None:
    opcode = mioperation_name("no_code", None, MIOperationProperties, (NO_CODE,))
    assert "retq" in _emit_with(opcode)


def _emit_with(opcode: MIOperationName) -> str:
    function = parse_mir_fragment(
        StringIO("""func @example scheduled registers_assigned {
  ^entry(%s:state):
    x.RET64
    > ^exit %s
  ^exit(%s2:state):
}
""")
    )[0]
    layout_blocks(function)
    block = function.entry()
    block.operations.insert(0, Operation(opcode, block, MIOperationProperties()))
    out = StringIO()
    x86_emit_function(out, function.name, function)
    return out.getvalue()
