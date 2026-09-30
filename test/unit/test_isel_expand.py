from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from isel import generic as g
from isel import generic_ops
from isel.expand import expand_abs_difference, expand_minmax
from isel.isel import ISelContext
from llvm_ir.module import Module
from llvm_ir.values import Value as LLVMValue
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from x86 import isel
from x86.isel_context import X86ISel
from x86.lowering import lower_to_x86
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


@pytest.mark.parametrize("fail", [False, True])
@pytest.mark.parametrize("kind", ["abs", "smin", "smax", "umin", "umax"])
def test_temporary_expressions_are_released(
    monkeypatch: pytest.MonkeyPatch, fail: bool, kind: str
) -> None:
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
    helper = expand_abs_difference if kind == "abs" else expand_minmax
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
    contexts: list[ISelContext] = []

    def expand(ctx: ISelContext, value: g.SourceValue) -> g.SourceValue | None:
        result = helper(ctx, value)
        assert g.matches(result, generic_ops.I_Select)
        contexts.append(ctx)
        block = g.value_block(result)
        assert block not in function.basic_blocks
        assert block in ctx.temporary_blocks
        assert block is not None
        assert sum(g.matches(i, generic_ops.I_Freeze) for i in block) == 2
        assert all(
            g.attr(i, "flags") == 0 for i in block if g.matches(i, generic_ops.I_Sub)
        )
        if fail:
            raise RuntimeError("failure after expansion")
        return result

    monkeypatch.setattr(isel, helper.__name__, expand)
    for _ in range(2):
        if fail:
            with pytest.raises(RuntimeError, match="failure after expansion"):
                lower_to_x86(function, x86_policy(function))
        else:
            selected = lower_to_x86(function, x86_policy(function))
            check_function(MIVerifyContext(), selected)
        assert _print(module) == original
        for value in values:
            assert value.uses == uses[value]
        assert contexts and all(not ctx.temporary_blocks for ctx in contexts)


@pytest.mark.parametrize("nsw,bits", [(False, 32), (False, 64)])
def test_fallback_does_not_allocate_temporaries(
    monkeypatch: pytest.MonkeyPatch, nsw: bool, bits: int
) -> None:
    contexts: list[ISelContext] = []
    original = isel._select_function

    def select(ctx: X86ISel) -> MIFunction:
        contexts.append(ctx)
        result = original(ctx)
        assert not ctx.temporary_blocks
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
    cg_function(CGContext(output, {}), module.functions[-1], 0)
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
