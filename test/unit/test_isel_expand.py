from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops
from llvm_ir.module import Module
from llvm_ir.values import Value as LLVMValue
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86 import isel
from x86.driver import context as x86_context
from x86.isel.isel_context import X86ISel
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy


def _source(bits: int, nsw: bool = True, poison: bool = False) -> str:
    return f"""
        declare i{bits} @llvm.abs.i{bits}(i{bits}, i1)
        define i{bits} @compute(i{bits} %a, i{bits} %b) {{
            %d = sub {"nsw" if nsw else ""} i{bits} %a, %b
            %r = call i{bits} @llvm.abs.i{bits}(i{bits} %d, i1 {str(poison).lower()})
            ret i{bits} %r
        }}
    """


def _parse(source: str) -> Module:
    module = parse(StringIO(source))
    assert module is not None
    return module


def _print(module: Module) -> str:
    stream = StringIO()
    print_module(print_context(stream, module), module)
    return stream.getvalue()


@pytest.mark.parametrize("kind", ["abs", "smin", "smax", "umin", "umax"])
def test_expansions_are_real_mir_and_preserve_llvm(kind: str) -> None:
    source = (
        _source(32)
        if kind == "abs"
        else f"""
        declare i32 @llvm.{kind}.i32(i32, i32)
        define i32 @compute(i32 %a, i32 %b) {{
            %r = call i32 @llvm.{kind}.i32(i32 %a, i32 %b)
            ret i32 %r
        }}
    """
    )
    module = _parse(source)
    function = module.functions[-1]
    original = _print(module)
    values: set[LLVMValue] = set(function.arguments)
    for block in function:
        values.add(block)
        for instruction in block:
            values.add(instruction)
            values.update(instruction.operands)
    uses = {value: list(value.uses) for value in values}
    for _ in range(2):
        mir = llvm2mir(function)
        assert lower_x86_mir(mir, x86_policy(function))
        assert not any(op.name is generic_ops.I_Call for block in mir for op in block)
        assert (
            sum(op.name is generic_ops.I_Freeze for block in mir for op in block) == 2
        )
        assert any(op.name is generic_ops.I_Select for block in mir for op in block)
        ctx = MIVerifyContext()
        check_function(ctx, mir)
        assert not ctx.errors
        assert not lower_x86_mir(mir, x86_policy(function))
        assert _print(module) == original
        assert all(value.uses == uses[value] for value in values)


@pytest.mark.parametrize("nsw,bits", [(False, 32), (False, 64)])
def test_selection_does_not_build_generic_operations(
    monkeypatch: pytest.MonkeyPatch, nsw: bool, bits: int
) -> None:
    contexts: list[X86ISel] = []
    original = isel._select_function

    def select(ctx: X86ISel) -> MIFunction:
        contexts.append(ctx)
        operations = tuple(op for block in ctx.source for op in block)
        result = original(ctx)
        assert tuple(op for block in ctx.source for op in block) == operations
        return result

    monkeypatch.setattr(isel, "_select_function", select)
    function = _parse(_source(bits, nsw)).functions[-1]
    lower_to_x86(function, x86_policy(function))
    assert len(contexts) == 1


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("nsw", [False, True])
@pytest.mark.parametrize("poison", [False, True])
def test_absolute_difference_native(
    tmp_path: Path, bits: int, nsw: bool, poison: bool
) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    module = _parse(_source(bits, nsw, poison))
    output = StringIO()
    cg_function(x86_context(output, {}), module.functions[-1], 0)
    text = output.getvalue()
    if nsw:
        assert "\tneg" not in text
        assert "\tcmp" not in text
        assert "\ttest" not in text
        assert "\tcmovs" in text or "\tcmovns" in text
    assembly, library = tmp_path / "abs.s", tmp_path / "abs.so"
    assembly.write_text(text)
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    run = ctypes.CDLL(str(library)).compute
    integer = ctypes.c_int32 if bits == 32 else ctypes.c_int64
    run.argtypes, run.restype = [integer, integer], integer
    high = 1 << (bits - 1)
    values = (-high, -high + 1, -2, -1, 0, 1, 2, high - 2, high - 1)
    for a in values:
        for b in values:
            if nsw and not -high <= a - b < high:
                continue
            difference = integer(a - b).value
            if poison and difference == -high:
                continue
            assert run(a, b) == integer(abs(difference)).value
