"""Splitting struct and array values (isel/aggregates.py)."""

from __future__ import annotations

from io import StringIO

import pytest

from isel.aggregates import split_aggregates
from isel.llvm2mir import llvm2mir
from isel.simplify import insert_extract_value
from isel.simplify.insert_extract_value import _fields, extract_constant
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantDataArray,
    ConstantInt,
    ConstantStruct,
    PoisonValue,
    UndefValue,
)
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType, typ_float
from llvm_parse.parser import parse
from mir.mimodule import MIModule
from mir.mitarget import MITarget

_I8, _I32 = IntegerType(8), IntegerType(32)
_STRUCT = StructType((_I32, typ_float, PointerType(0), ArrayType(_I8, 2)))


@pytest.mark.parametrize(
    "constant",
    [
        ConstantAggregateZero(type=_STRUCT),
        UndefValue(type=_STRUCT),
        PoisonValue(type=_STRUCT),
        ConstantStruct(
            StructType((_I32, _I8)), [ConstantInt(_I32, 5), UndefValue(type=_I8)]
        ),
        ConstantArray(
            ArrayType(_I32, 2), [ConstantInt(_I32, 5), PoisonValue(type=_I32)]
        ),
        ConstantDataArray(ArrayType(_I8, 3), b"a\xff\x00"),
        ConstantInt(_I32, 5),
    ],
)
def test_one_field_is_that_of_all_fields(constant: Constant) -> None:
    fields = _fields(constant) or []
    assert [
        repr(extract_constant(constant, (index,))) for index in range(len(fields))
    ] == [repr(field) for field in fields]
    assert extract_constant(constant, (len(fields),)) is None


def test_splitting_a_constant_does_not_list_its_fields_for_each(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """One list of all fields for each leaf made large constants quadratic."""
    module = parse(
        StringIO("""target triple = "x86_64-unknown-linux-gnu"
define void @f(ptr %p) {
  store [100 x { i32, i8 }] zeroinitializer, ptr %p
  ret void
}
""")
    )
    assert module is not None
    target = MITarget("x86_64-unknown-linux-gnu", "e-p:64:64")
    function = llvm2mir(module.functions[0], module=MIModule(target, data=module))
    calls: list[Constant] = []
    monkeypatch.setattr(insert_extract_value, "_fields", calls.append)
    assert split_aggregates(function)
    assert not calls
    stores = [
        operation
        for block in function
        for operation in block
        if operation.name.name == "store"
    ]
    assert len(stores) == 200
