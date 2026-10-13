"""Allocated boolean widening keeps flag and register lifetimes valid."""

from __future__ import annotations

import ctypes
import operator
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment
from x86.late_combine import x86_late_combine
from x86.print import print_context


def _parse(source: str) -> MIFunction:
    function = parse_mir_fragment(StringIO(source))[0]
    _verify(function)
    return function


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors


def _print(function: MIFunction) -> str:
    out = StringIO()
    print_function(print_context(out), function)
    return out.getvalue()


@pytest.mark.parametrize("occupied", [False, True])
def test_cross_block_result_keeps_its_register_or_falls_back(occupied: bool) -> None:
    function = _parse(f"""func @boolean scheduled registers_assigned {{
      ^entry(%s:state, %x:x.{"rax" if occupied else "rdi"}):
        %f:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        %b:x.gr64<sub_8bit>[x.rax] = x.SETCCr $x.not_equal | %f:x.eflags
        %v:x.gr64<sub_32bit>[x.rax] = x.MOVZX32rr8 %b:x.gr64<sub_8bit>
        x.RET64
        > ^exit %s, %v
        ^exit(%s1:state, %result:x.rax):
    }}""")
    x86_late_combine(function)
    _verify(function)
    names = [op.name.name for op in function.entry()]
    assert ("SETCC32r" in names) is not occupied
    assert ("MOVZX32rr8" in names) is occupied
    if not occupied:
        assert names[:3] == ["MOV32r0", "TEST64rr", "SETCC32r"]
    output = _print(function)
    assert _print(_parse(output)) == output
    x86_late_combine(function)
    assert _print(function) == output


def test_local_result_can_use_a_free_register() -> None:
    function = _parse("""func @boolean scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        %b:x.gr64<sub_8bit>[x.rax] = x.SETCCr $x.not_equal | %f:x.eflags
        %v:x.gr64<sub_32bit>[x.rax] = x.MOVZX32rr8 %b:x.gr64<sub_8bit>
        %r:x.gr64<sub_32bit>[x.rdx] = x.MOV32rr %v:x.gr64<sub_32bit>
        x.RET64
        > ^exit %s, %r
        ^exit(%s1:state, %result:x.rdx):
    }""")
    x86_late_combine(function)
    _verify(function)
    output = _print(function)
    assert "SETCC32r" in output and "MOVZX32rr8" not in output
    assert _print(_parse(output)) == output


def test_renaming_does_not_turn_an_identity_copy_into_a_real_move() -> None:
    function = _parse("""func @boolean scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        %b:x.gr64<sub_8bit>[x.rax] = x.SETCCr $x.not_equal | %f:x.eflags
        %v:x.gr64<sub_32bit>[x.rax] = x.MOVZX32rr8 %b:x.gr64<sub_8bit>
        %r:x.gr64[x.rax] = x.MOV64rr %v:x.gr64
        x.RET64
        > ^exit %s, %r
        ^exit(%s1:state, %result:x.rax):
    }""")
    x86_late_combine(function)
    _verify(function)
    names = [op.name.name for op in function.entry()]
    assert "SETCC32r" not in names
    assert "MOVZX32rr8" in names
    assert "MOV64rr" not in names


def test_flags_reading_definition_cannot_have_a_zero_inserted() -> None:
    function = _parse("""func @carry scheduled registers_assigned {
      ^entry(%s:state, %x:x.rdi, %y:x.rsi):
        %f:x.eflags = x.CMP64rr %x:x.gr64, %y:x.gr64
        %sum:x.gr64[x.rdi], %f2:x.eflags = x.ADC64rr %f:x.eflags, %x:x.gr64, %y:x.gr64
        %b:x.gr64<sub_8bit>[x.rax] = x.SETCCr $x.below | %f2:x.eflags
        %v:x.gr64<sub_32bit>[x.rax] = x.MOVZX32rr8 %b:x.gr64<sub_8bit>
        x.RET64
        > ^exit %s, %v, %sum
        ^exit(%s1:state, %result:x.rax, %sum1:x.rdi):
    }""")
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


def test_live_spare_registers_are_not_clobbered() -> None:
    # Every allowed scratch register carries a value through the whole region.
    registers = ("RCX", "RDX", "RBX", "RSI", "RDI", *(f"R{i}" for i in range(8, 16)))
    arguments = ", ".join(f"%a{i}:x.{r.lower()}" for i, r in enumerate(registers))
    uses = ", ".join(f"%a{i}" for i in range(len(registers)))
    outputs = ", ".join(f"%z{i}:x.{r.lower()}" for i, r in enumerate(registers))
    function = _parse(f"""func @pressure scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax, {arguments}):
        %f:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        %b:x.gr64<sub_8bit>[x.rax] = x.SETCCr $x.not_equal | %f:x.eflags
        %v:x.gr64<sub_32bit>[x.rax] = x.MOVZX32rr8 %b:x.gr64<sub_8bit>
        %r:x.gr64<sub_32bit>[x.rax] = x.MOV32rr %v:x.gr64<sub_32bit>
        x.RET64
        > ^exit %s, %r, {uses}
        ^exit(%s1:state, %result:x.rax, {outputs}):
    }}""")
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


@pytest.mark.skipif(
    platform.machine() != "x86_64" or shutil.which("cc") is None,
    reason="requires a native x86-64 assembler and linker",
)
def test_widened_comparisons_execute_with_clean_upper_bits(tmp_path: Path) -> None:
    predicates = ("eq", "ne", "slt", "sle", "sgt", "sge", "ult", "ule", "ugt", "uge")
    source = "\n".join(
        f"""define i64 @compare_{pred}(i64 %x, i64 %y, ptr %out) {{
          %c = icmp {pred} i64 %x, %y
          %v = zext i1 %c to i64
          store i64 %v, ptr %out
          ret i64 %v
        }}"""
        for pred in predicates
    )
    module = parse(StringIO(source))
    assert module is not None
    assembly = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(CGContext(assembly, {}), function, number)
    text = assembly.getvalue()
    assert "movzbl" not in text
    asm = tmp_path / "compare.s"
    library = tmp_path / "compare.so"
    asm.write_text(text)
    compiler = shutil.which("cc")
    assert compiler is not None
    subprocess.run([compiler, "-shared", "-o", str(library), str(asm)], check=True)
    loaded = ctypes.CDLL(str(library))
    comparisons = {
        "eq": operator.eq,
        "ne": operator.ne,
        "lt": operator.lt,
        "le": operator.le,
        "gt": operator.gt,
        "ge": operator.ge,
    }
    values = (0, 1, (1 << 31) - 1, 1 << 63, (1 << 64) - 1)
    for pred in predicates:
        compare = getattr(loaded, f"compare_{pred}")
        compare.argtypes = [
            ctypes.c_uint64,
            ctypes.c_uint64,
            ctypes.POINTER(ctypes.c_uint64),
        ]
        compare.restype = ctypes.c_uint64
        for x in values:
            for y in values:
                left, right = (
                    (ctypes.c_int64(v).value for v in (x, y))
                    if pred.startswith("s")
                    else (x, y)
                )
                expected = comparisons[pred[-2:]](left, right)
                stored = ctypes.c_uint64((1 << 64) - 1)
                assert compare(x, y, ctypes.byref(stored)) == expected
                assert stored.value == expected
