from __future__ import annotations

from io import StringIO
from pathlib import Path

from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import FunctionType, PointerType
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module

TEST_DIR = Path(__file__).parent


def test_queens_prints_as_complete_llvm_ir() -> None:
    with (TEST_DIR.parent / "inputs/queens.ll").open(encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None

    string_global = module.symbols[".str"]
    assert isinstance(string_global, GlobalVariable)
    assert isinstance(string_global.type, PointerType)

    printf = module.symbols["printf"]
    assert isinstance(printf, Function)
    assert isinstance(printf.type, PointerType)
    assert isinstance(printf.value_type, FunctionType)
    assert printf.value_type.variable_arguments

    output = StringIO()
    print_module(print_context(output, module), module)
    printed = output.getvalue()

    assert '@.str.1 = private unnamed_addr constant [41 x i8] c"' in printed
    assert 'solutions.\\0A\\00"' in printed
    assert (
        "declare noalias noundef ptr @malloc(i64 noundef) local_unnamed_addr" in printed
    )
    assert "ptr noundef nonnull dereferenceable(1) @.str.2" in printed
    assert "declare noundef i32 @printf(ptr nocapture noundef readonly, ...)" in printed
    assert "declare i32 @llvm.abs.i32(i32, i1)" in printed

    reparsed = parse(StringIO(printed))
    assert reparsed is not None
    reprinted = StringIO()
    print_module(print_context(reprinted, reparsed), reparsed)
    assert reprinted.getvalue() == printed
