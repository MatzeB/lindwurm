"""Core and extension operations share one stable MIR dialect without aliases."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ext_ops as ext
from isel import generic_ops as core
from isel.generic_parse import OPERATIONS
from isel.llvm2mir import LLVM_TO_GENERIC
from llvm_ir.instructions import PtrAdd
from mir_parse.parse import ParseError
from test.mir.fixtures import parse_mir_fragment
from x86.parse import parse_context

EXTENSIONS = {
    "I_AddCarry": "add_carry",
    "I_SubBorrow": "sub_borrow",
    "I_WideCompare": "wide_compare",
    "I_ZExtInReg": "zext_in_reg",
    "I_SExtInReg": "sext_in_reg",
    "I_UMulHigh": "umul_high",
    "I_SMulHigh": "smul_high",
    "I_JoinIntegers": "join_integers",
    "I_ExtractInteger": "extract_integer",
    "I_BitTest": "bit_test",
    "I_JumpTable": "jump_table",
    "I_Gather": "gather",
    "I_Scatter": "scatter",
    "I_PtrAdd": "ptr_add",
    "I_FMA": "fma",
}


def test_extension_inventory_is_separate_from_frontend_operations() -> None:
    expected = {spelling: getattr(ext, name) for name, spelling in EXTENSIONS.items()}
    assert expected == ext.GENERIC_EXTENSION_OPERATION_NAMES
    assert not core.GENERIC_OPERATION_NAMES.keys() & expected.keys()
    assert core.GENERIC_OPERATION_NAMES | expected == OPERATIONS
    # PtrAdd is this project's prepared byte-GEP class, not an LLVM opcode.
    assert {
        kind: opcode
        for kind, opcode in LLVM_TO_GENERIC.items()
        if opcode in expected.values()
    } == {PtrAdd: ext.I_PtrAdd}
    assert not hasattr(core, "GatherProperties")
    assert ext.I_Gather.properties_type is ext.GatherProperties
    assert ext.I_ZExtInReg.properties_type is core.CastProperties
    assert ext.I_SExtInReg.properties_type is core.CastProperties
    assert ext.I_ExtractInteger.properties_type is core.IndicesProperties


@pytest.mark.parametrize("python_name,spelling", EXTENSIONS.items())
def test_extensions_keep_the_generic_dialect(python_name: str, spelling: str) -> None:
    opcode = getattr(ext, python_name)
    assert not hasattr(core, python_name)
    assert opcode.namespace == "generic"
    assert core.generic_operation_spelling(opcode) == spelling
    assert OPERATIONS[spelling] is opcode
    assert parse_context().dialect_operations["generic"][spelling] is opcode


@pytest.mark.parametrize("python_name,spelling", EXTENSIONS.items())
def test_legacy_extension_names_keep_the_spelling_hint(
    python_name: str, spelling: str
) -> None:
    with pytest.raises(
        ParseError,
        match=f"old operation spelling '{python_name}'; use 'g.{spelling}'",
    ):
        parse_mir_fragment(
            StringIO(f"func @bad {{\n  ^entry:\n    {python_name}\n}}\n")
        )
