from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import KEEP, TERMINATOR, Operation
from isel import generic_ops as g
from isel.generic_ext_ops import (
    GENERIC_EXTENSION_OPERATION_NAMES,
    I_FMA,
    FMAProperties,
    GatherProperties,
    I_AddCarry,
    I_BitTest,
    I_ExtractInteger,
    I_Gather,
    I_JoinIntegers,
    I_JumpTable,
    I_PtrAdd,
    I_Scatter,
    I_SExtInReg,
    I_SMulHigh,
    I_SubBorrow,
    I_UMulHigh,
    I_WideCompare,
    I_ZExtInReg,
    ScatterProperties,
)
from isel.generic_ops import BuiltinCallProperties
from isel.llvm2mir import LLVM_TO_GENERIC
from llvm_ir.instructions import (
    AtomicOrdering,
    BinOp,
    CastInst,
    MetadataAsValue,
    Predicate,
)
from llvm_ir.types import IntegerType, typ_metadata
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

ALL_GENERIC_OPERATIONS = g.GENERIC_OPERATION_NAMES | GENERIC_EXTENSION_OPERATION_NAMES


def test_generic_operation_names_are_machine_pseudos() -> None:
    for opcode in ALL_GENERIC_OPERATIONS.values():
        assert isinstance(opcode, MIOperationName)
        assert opcode.asmstring is None
        assert issubclass(opcode.properties_type, MIOperationProperties)
        # Generic values still use semantic types, not register operand specs.
        assert not opcode.has_trait(MI_OPERATION)
    assert I_JumpTable.traits == {TERMINATOR, JUMP_TABLE_DISPATCH}
    assert g.I_IndirectBr.traits == {TERMINATOR, BLOCK_ADDRESS_BRANCH}
    for opcode in (g.I_CatchPad, g.I_CleanupPad):
        assert opcode.traits == {KEEP}


@pytest.mark.parametrize("factory", [False, True])
@pytest.mark.parametrize("properties_type", [object, int, str, type(None)])
def test_opcode_rejects_non_machine_property_classes(
    factory: bool, properties_type: type
) -> None:
    with pytest.raises(
        TypeError, match="properties_type must derive from MIOperationProperties"
    ):
        if factory:
            mioperation_name("invalid", None, properties_type, ())
        else:
            MIOperationName("invalid", None, properties_type, [])


def test_generic_properties_inherit_independent_machine_state() -> None:
    first = (
        g.IConstProperties(7),
        g.FConstProperties(0),
        g.CastProperties(),
        g.BinOpProperties(),
        g.CompareProperties(Predicate.EQ),
        g.LoadProperties(),
        g.AllocaProperties(IntegerType(8)),
        g.GetElementPtrProperties(IntegerType(8)),
        g.StoreProperties(),
        g.BranchProperties(),
        g.IndicesProperties((0,)),
        g.CatchSwitchProperties(),
        g.SelectProperties(),
        g.FNegProperties(),
        GatherProperties(1),
        g.AtomicCmpXchgProperties(AtomicOrdering.MONOTONIC, AtomicOrdering.MONOTONIC),
        g.AtomicRMWProperties("add", AtomicOrdering.MONOTONIC),
        g.FenceProperties(AtomicOrdering.ACQUIRE),
        g.DbgRecordProperties("dbg_value"),
        g.LLVMSourceProperties(MetadataAsValue(typ_metadata, None)),
    )
    second = (
        g.IConstProperties(7),
        g.FConstProperties(0),
        g.CastProperties(),
        g.BinOpProperties(),
        g.CompareProperties(Predicate.EQ),
        g.LoadProperties(),
        g.AllocaProperties(IntegerType(8)),
        g.GetElementPtrProperties(IntegerType(8)),
        g.StoreProperties(),
        g.BranchProperties(),
        g.IndicesProperties((0,)),
        g.CatchSwitchProperties(),
        g.SelectProperties(),
        g.FNegProperties(),
        GatherProperties(1),
        g.AtomicCmpXchgProperties(AtomicOrdering.MONOTONIC, AtomicOrdering.MONOTONIC),
        g.AtomicRMWProperties("add", AtomicOrdering.MONOTONIC),
        g.FenceProperties(AtomicOrdering.ACQUIRE),
        g.DbgRecordProperties("dbg_value"),
        g.LLVMSourceProperties(MetadataAsValue(typ_metadata, None)),
    )
    for left, right in zip(first, second, strict=True):
        assert isinstance(left, MIOperationProperties)
        left.operand_constraints.append(None)
        assert not right.operand_constraints


def test_generic_operation_property_types() -> None:
    special = {
        g.I_Call: g.CallProperties,
        g.I_Invoke: g.CallProperties,
        g.I_Alloca: g.AllocaProperties,
        g.I_GetElementPtr: g.GetElementPtrProperties,
        g.I_Load: g.LoadProperties,
        g.I_Store: g.StoreProperties,
        g.I_Br: g.BranchProperties,
        g.I_Switch: g.BranchProperties,
        g.I_ExtractValue: g.IndicesProperties,
        g.I_InsertValue: g.IndicesProperties,
        I_ExtractInteger: g.IndicesProperties,
        g.I_CatchSwitch: g.CatchSwitchProperties,
        g.I_Select: g.SelectProperties,
        g.I_FNeg: g.FNegProperties,
        I_Gather: GatherProperties,
        I_Scatter: ScatterProperties,
        g.I_AtomicCmpXchg: g.AtomicCmpXchgProperties,
        g.I_AtomicRMW: g.AtomicRMWProperties,
        g.I_Fence: g.FenceProperties,
        g.I_DbgRecord: g.DbgRecordProperties,
        g.I_ICmp: g.CompareProperties,
        g.I_FCmp: g.CompareProperties,
        g.I_BuiltinCall: BuiltinCallProperties,
        g.I_BuiltinCallBr: BuiltinCallProperties,
        g.I_InlineAsmCall: g.InlineAsmCallProperties,
        g.I_InlineAsmCallBr: g.InlineAsmCallProperties,
        g.I_IConst: g.IConstProperties,
        g.I_FConst: g.FConstProperties,
        g.I_Constant: g.LLVMSourceProperties,
        g.I_Global: g.LLVMSourceProperties,
        g.I_ThreadLocal: g.LLVMSourceProperties,
        g.I_MetadataAsValue: g.LLVMSourceProperties,
        g.I_UndefValue: MIOperationProperties,
        g.I_PoisonValue: MIOperationProperties,
    }
    for opcode in (
        g.I_Return,
        g.I_Unreachable,
        I_JumpTable,
        g.I_IndirectBr,
        I_BitTest,
        g.I_BSwap,
        I_PtrAdd,
        I_JoinIntegers,
        I_UMulHigh,
        I_SMulHigh,
        I_AddCarry,
        I_SubBorrow,
        g.I_ExtractElement,
        g.I_InsertElement,
        g.I_ShuffleVector,
        g.I_Freeze,
        g.I_VAArg,
        g.I_Resume,
        g.I_CatchPad,
        g.I_CleanupPad,
        g.I_CatchRet,
        g.I_CleanupRet,
    ):
        special[opcode] = MIOperationProperties
    for kind, opcode in LLVM_TO_GENERIC.items():
        if issubclass(kind, CastInst):
            special[opcode] = g.CastProperties
        elif issubclass(kind, BinOp):
            special[opcode] = g.BinOpProperties
    special[I_SExtInReg] = g.CastProperties
    special[I_ZExtInReg] = g.CastProperties
    special[I_FMA] = FMAProperties
    special[I_WideCompare] = g.CompareProperties
    for opcode in ALL_GENERIC_OPERATIONS.values():
        assert opcode.properties_type is special[opcode]


@pytest.mark.parametrize(
    "instruction",
    [
        "g.iconst [7]",
        "g.add %a, %a",
        "g.zext %a",
        "g.icmp [pred=$g.eq] %a, %a",
        "g.freeze %a",
    ],
)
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
    operation.properties = g.FConstProperties(0)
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
    assert isinstance(operation.properties, g.LLVMSourceProperties)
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
        _emit_with(opcode, g.DbgRecordProperties("dbg_value") if generic else None)


def test_empty_assembly_template_is_not_an_unlowered_pseudo() -> None:
    opcode = mioperation_name("empty", "", MIOperationProperties, ())
    assert "retq" in _emit_with(opcode)


def test_no_code_pseudo_needs_no_assembly_template() -> None:
    opcode = mioperation_name("no_code", None, MIOperationProperties, (NO_CODE,))
    assert "retq" in _emit_with(opcode)


def _emit_with(
    opcode: MIOperationName, properties: MIOperationProperties | None = None
) -> str:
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
    block.operations.insert(
        0,
        Operation(
            opcode,
            block,
            properties if properties is not None else opcode.properties_type(),
        ),
    )
    out = StringIO()
    x86_emit_function(out, function.name, function)
    return out.getvalue()
