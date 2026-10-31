from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import KEEP, TERMINATOR, Operation
from isel import generic_ops as g
from llvm_ir.instructions import MetadataAsValue
from mir.block_address import BLOCK_ADDRESS_BRANCH
from mir.jump_table import JUMP_TABLE_DISPATCH
from mir.mioperation import (
    MI_OPERATION,
    MIOperationName,
    MIOperationProperties,
    mioperation_name,
)
from mir.traits import NO_CODE
from mir.verify import MIVerifyContext, check_function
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


def test_generic_operation_property_types() -> None:
    special = {
        g.I_IConst: g.IntConstant,
        g.I_FConst: g.FloatConstant,
        g.I_Constant: g.LLVMSource,
        g.I_Global: g.LLVMSource,
        g.I_ThreadLocal: g.LLVMSource,
        g.I_MetadataAsValue: g.LLVMSource,
        g.I_UndefValue: type(None),
        g.I_PoisonValue: type(None),
    }
    for opcode in g.GENERIC_OPERATION_NAMES.values():
        assert opcode.properties_type is special.get(opcode, g.GenericAttributes)


@pytest.mark.parametrize("instruction", ["g.iconst [7]", "g.add %a, %a"])
def test_verifier_rejects_wrong_generic_properties(instruction: str) -> None:
    function = parse_mir_fragment(
        StringIO(f"""func @example {{
  ^entry(%s:state, %a:llvm<i32>):
    %v:llvm<i32> = {instruction}
    g.return
    > ^exit %s, %v
  ^exit(%s1:state, %r:llvm<i32>):
}}
""")
    )[0]
    operation = function.entry().operations[0]
    operation.properties = g.FloatConstant(0)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert isinstance(operation.name, MIOperationName)
    expected = operation.name.properties_type
    assert len(ctx.errors) == 1
    assert f"expected {expected}" in ctx.errors[0]
    assert "Wrong properties type" in ctx.errors[0]


def test_metadata_placeholder_has_its_declared_property_type() -> None:
    function = parse_mir_fragment(
        StringIO("""func @example {
  ^entry(%s:state):
    %m:llvm<metadata> = g.metadata_as_value
    g.return
    > ^exit %s
  ^exit(%s1:state):
}
""")
    )[0]
    operation = function.entry().operations[0]
    assert isinstance(operation.properties, g.LLVMSource)
    assert isinstance(operation.properties.value, MetadataAsValue)
    assert operation.properties.value.metadata is None
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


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
    block.operations.insert(0, Operation(opcode, block, opcode.properties_type()))
    out = StringIO()
    x86_emit_function(out, function.name, function)
    return out.getvalue()
