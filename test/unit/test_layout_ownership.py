"""Layout-dependent MIR passes use their owning module and reject detached IR."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_rewrite import rewrite_generic_mir
from isel.llvm2mir import llvm2mir
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mimodule import MIModule
from mir.mitarget import MITarget

SOURCE = """target datalayout = "e-p:64:64"
define ptr @address(ptr %p, i64 %i) {
  %r = getelementptr i8, ptr %p, i64 %i
  ret ptr %r
}
"""


def test_layout_dependent_pass_rejects_detached_function() -> None:
    source = parse(StringIO(SOURCE))
    assert source is not None
    function = llvm2mir(source.functions[0])
    assert function.module is None
    with pytest.raises(ValueError, match="@address requires a module for data layout"):
        rewrite_generic_mir(function)


def test_pass_uses_mir_layout_instead_of_llvm_declaration_layout() -> None:
    source = parse(StringIO(SOURCE))
    assert source is not None
    module = MIModule(
        MITarget("x86_64-unknown-linux-gnu", "e-p:64:64:64:32"), data=source
    )
    function = llvm2mir(source.functions[0], module=module)
    assert function.data_layout is module.data_layout
    assert function.data_layout.index_size_bits() == 32
    assert source.data_layout.index_size_bits() == 64
    assert rewrite_generic_mir(function)
    (index_add,) = (
        operation
        for block in function
        for operation in block
        if operation.name is ops.I_Add
    )
    assert g.value_type(index_add.results[0]) == IntegerType(32)


def test_matching_mir_target_reuses_parsed_llvm_layout() -> None:
    source = parse(StringIO(SOURCE))
    assert source is not None
    module = MIModule(MITarget("x86_64-unknown-linux-gnu", "e-p:64:64"), data=source)
    assert module.data_layout is source.data_layout
