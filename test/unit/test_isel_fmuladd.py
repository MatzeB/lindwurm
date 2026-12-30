"""Feature-gated scalar fmuladd selection and fused/non-fused execution."""

from __future__ import annotations

import ctypes
import math
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_parse.parser import parse
from mir_print.print import print_file
from passes.driver import cg_function
from passes.run import PassRunContext
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.print import print_context


def _source(bits: int, attributes: str = "", groups: str = "") -> str:
    ty = "float" if bits == 32 else "double"
    return f"""
        declare {ty} @llvm.fmuladd.f{bits}({ty}, {ty}, {ty})
        define {ty} @compute({ty} %a, {ty} %b, {ty} %c, ptr %p) {attributes} {{
            %old = load {ty}, ptr %p
            %r = call {ty} @llvm.fmuladd.f{bits}({ty} %a, {ty} %b, {ty} %c)
            store {ty} %r, ptr %p
            %result = fadd {ty} %r, %old
            ret {ty} %result
        }}
        {groups}
    """


def _compile(
    source: str, stop_after: str | None = None, *, check_regalloc: bool = False
) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(
                x86_context(
                    output,
                    {},
                    pass_context=PassRunContext(stop_after=stop_after),
                    check_regalloc=check_regalloc,
                ),
                function,
                number,
            )
    return output.getvalue()


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize(
    "attributes,groups,fused,avx",
    [
        ("", "", False, False),
        ('"target-features"="+avx"', "", False, True),
        ('"target-features"="+fma"', "", True, True),
        ('"target-features"="+avx,+fma"', "", True, True),
        ('"target-features"="+fma,-fma"', "", False, True),
        ('"target-features"="+fma,-avx"', "", False, False),
        ("#0", 'attributes #0 = { "target-features"="+avx,+fma" }', True, True),
    ],
)
def test_instruction_selection(
    bits: int, attributes: str, groups: str, fused: bool, avx: bool
) -> None:
    source = _source(bits, attributes, groups)
    assembly = _compile(source)
    suffix = "ss" if bits == 32 else "sd"
    assert "call" not in assembly
    assert assembly.count(f"vfmadd213{suffix}") == int(fused)
    prefix = "v" if avx else ""
    assert assembly.count(f"\t{prefix}mul{suffix}\t") == int(not fused)
    assert assembly.count(f"\t{prefix}add{suffix}\t") == (1 if fused else 2)

    # The FMA's tied destination and scalar register classes survive MIR IO.
    mir = _compile(source, "x86.isel.x86_select_instructions")
    (function,) = list(parse_mir_fragment(StringIO(mir)))
    output = StringIO()
    assert function.module is not None
    print_file(print_context(output), function.module)
    assert output.getvalue() == mir


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("fused", [False, True])
def test_execution(tmp_path: Path, bits: int, fused: bool) -> None:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires the Linux x86-64 ABI")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires a C compiler")
    attributes = '"target-features"="+avx,+fma"' if fused else ""
    assembly = tmp_path / "fmuladd.s"
    assembly.write_text(_compile(_source(bits, attributes)), encoding="utf-8")
    helper = tmp_path / "cpu.c"
    helper.write_text(
        'int has_fma(void) { return __builtin_cpu_supports("avx") && '
        '__builtin_cpu_supports("fma"); }\n',
        encoding="utf-8",
    )
    library = tmp_path / "fmuladd.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    if fused and not lib.has_fma():
        pytest.skip("host cannot execute FMA/AVX")
    ty = ctypes.c_float if bits == 32 else ctypes.c_double
    compute = lib.compute
    compute.argtypes, compute.restype = [ty, ty, ty, ctypes.POINTER(ty)], ty
    memory = ty(8.0)
    assert compute(2.0, 3.0, 4.0, ctypes.byref(memory)) == 18.0
    assert memory.value == 10.0
    # (1+e)*(1-e)-1 is -e^2 if fused, but zero with intermediate rounding.
    exponent = -23 if bits == 32 else -52
    epsilon = 2.0**exponent
    memory.value = 0.0
    result = compute(1.0 + epsilon, 1.0 - epsilon, -1.0, ctypes.byref(memory))
    assert result == (-(epsilon**2) if fused else 0.0)
    assert memory.value == result
    memory.value = 0.0
    assert math.isnan(compute(math.inf, 0.0, 1.0, ctypes.byref(memory)))
    assert math.isnan(memory.value)


@pytest.mark.parametrize("bits", [32, 64])
def test_invalid_signature(bits: int) -> None:
    ty = "float" if bits == 32 else "double"
    source = f"""
        declare {ty} @llvm.fmuladd.f{bits}({ty}, {ty})
        define {ty} @bad({ty} %a, {ty} %b) {{
            %v = call {ty} @llvm.fmuladd.f{bits}({ty} %a, {ty} %b)
            ret {ty} %v
        }}
    """
    with pytest.raises(ValueError, match="Invalid floating-point intrinsic"):
        _compile(source)


def _hoisted_source(typ: str, suffix: str, slot: int, *, case: str = "plain") -> str:
    scalar = "float" if suffix.endswith("f32") else "double"
    parameters = f"{typ} %a, {typ} %b"
    setup = ""
    result = f"ret {typ} %r"
    if typ.startswith("<"):
        lanes = 4 if scalar == "float" else 2
        parameters = f"{scalar} %sa, {scalar} %sb"
        setup = f"""
            %va = insertelement {typ} poison, {scalar} %sa, i32 0
            %a = shufflevector {typ} %va, {typ} poison, <{lanes} x i32> zeroinitializer
            %vb = insertelement {typ} poison, {scalar} %sb, i32 0
            %b = shufflevector {typ} %vb, {typ} poison, <{lanes} x i32> zeroinitializer
        """
        result = f"%lane = extractelement {typ} %r, i32 0\nret {scalar} %lane"
    qualifier = case + " " if case in ("volatile", "atomic") else ""
    ordering = " monotonic" if case == "atomic" else ""
    alignment = (4 if scalar == "float" else 8) if case == "atomic" else 1
    shared = f"store {typ} %old, ptr %out" if case == "shared" else ""
    # A distinct, possibly aliasing address keeps a real late read; reading
    # %q itself would forward its immediately preceding stored zero.
    late = f"%late = load {typ}, ptr %out" if case == "dependent" else ""
    first = "%late" if case == "dependent" else "%a"
    operands = [first, "%b"]
    operands.insert(slot, "%old")
    arguments = ", ".join(f"{typ} {value}" for value in operands)
    return f"""
        declare {typ} @llvm.fmuladd.{suffix}({typ}, {typ}, {typ})
        define {scalar} @hoisted({parameters}, ptr %p, ptr %q, ptr %out)
            "target-features"="+avx,+fma" {{
            {setup}
            %old = load {qualifier}{typ}, ptr %p{ordering}, align {alignment}
            store {typ} zeroinitializer, ptr %q, align 1
            {late}
            %r = call {typ} @llvm.fmuladd.{suffix}({arguments})
            {shared}
            {result}
        }}
    """


@pytest.mark.parametrize(
    "typ,suffix,form",
    [
        ("float", "f32", "SS"),
        ("double", "f64", "SD"),
        ("<4 x float>", "v4f32", "PS"),
        ("<2 x double>", "v2f64", "PD"),
    ],
)
@pytest.mark.parametrize("slot", [0, 1, 2])
@pytest.mark.parametrize("case", ["plain", "dependent", "shared", "volatile"])
def test_hoist_fmuladd_to_load(
    typ: str, suffix: str, form: str, slot: int, case: str
) -> None:
    mir = _compile(
        _hoisted_source(typ, suffix, slot, case=case),
        "x86.isel.x86_select_instructions",
    )
    (function,) = list(parse_mir_fragment(StringIO(mir)))
    operations = function.entry().operations
    if case == "plain":
        opcode = f"VFMADD{213 if slot == 2 else 132}{form}m"
        (fma,) = [op for op in operations if op.name.name == opcode]
        # A folded load retains its state position, so even an aliasing store
        # waits for the FMA's read. The later pure computation moves up to it.
        store = next(
            op for op in operations if op.name.name.endswith(("mr", "mi", "mi32"))
        )
        assert store.operands[0].value is fma.results[0]
        assert fma.operands[0].value is function.entry().arguments[0]
    elif case in ("shared", "volatile"):
        assert not any(op.name.name.endswith(f"{form}m") for op in operations)
    else:
        # The later load depends on the store which consumes the old read's
        # state: moving the FMA before that store would make a cycle. The
        # later load may itself fold, but the old one must remain separate.
        old_load = next(op for op in operations if op.name.name.endswith("rm"))
        store = next(
            op for op in operations if op.name.name.endswith(("mr", "mi", "mi32"))
        )
        assert store.operands[0].value is old_load.results[0]
    # Verify the complete schedule and allocation, too.
    _compile(_hoisted_source(typ, suffix, slot, case=case), check_regalloc=True)


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("slot", [0, 1, 2])
def test_hoisted_fmuladd_executes_before_aliasing_store(
    tmp_path: Path, bits: int, slot: int
) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C compiler")
    typ = "float" if bits == 32 else "double"
    assembly = tmp_path / "hoisted.s"
    assembly.write_text(
        _compile(_hoisted_source(typ, f"f{bits}", slot), check_regalloc=True),
        encoding="utf-8",
    )
    helper = tmp_path / "cpu.c"
    helper.write_text(
        'int has_fma(void) { return __builtin_cpu_supports("avx") && '
        '__builtin_cpu_supports("fma"); }\n',
        encoding="utf-8",
    )
    library = tmp_path / "hoisted.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    if not lib.has_fma():
        pytest.skip("host cannot execute FMA/AVX")
    ty = ctypes.c_float if bits == 32 else ctypes.c_double
    pointer = ctypes.POINTER(ty)
    compute = lib.hoisted
    compute.argtypes, compute.restype = [ty, ty, pointer, pointer, pointer], ty
    epsilon = 2.0 ** (-23 if bits == 32 else -52)
    cases = [(2.0, 3.0, 7.0, 13.0 if slot == 2 else 17.0)]
    cases.append(
        (1.0 + epsilon, 1.0 - epsilon, -1.0, -(epsilon**2))
        if slot == 2
        else (1.0 - epsilon, -1.0, 1.0 + epsilon, -(epsilon**2))
    )
    for alias in (False, True):
        for a, b, old, expected in cases:
            value, separate, unused = ty(old), ty(99.0), ty(0.0)
            destination = value if alias else separate
            assert (
                compute(
                    a,
                    b,
                    ctypes.byref(value),
                    ctypes.byref(destination),
                    ctypes.byref(unused),
                )
                == expected
            )
            assert destination.value == 0.0
            if not alias:
                assert value.value == old


@pytest.mark.parametrize("bits", [32, 64])
def test_hoisted_fmuladd_keeps_atomic_load_separate(bits: int) -> None:
    typ = "float" if bits == 32 else "double"
    mir = _compile(
        _hoisted_source(typ, f"f{bits}", 2, case="atomic"),
        "x86.isel.x86_select_instructions",
    )
    assert f"MOV{bits}rm" in mir
    form = "SS" if bits == 32 else "SD"
    assert f"VFMADD213{form}r" in mir
    assert f"VFMADD213{form}m" not in mir


def test_hoisted_fmuladd_stays_in_load_block() -> None:
    mir = _compile(
        """
        declare double @llvm.fmuladd.f64(double, double, double)
        define double @across_blocks(double %a, double %b, ptr %p, i1 %cond)
            "target-features"="+avx,+fma" {
            %old = load double, ptr %p
            br i1 %cond, label %yes, label %no
        yes:
            %r = call double @llvm.fmuladd.f64(double %a, double %b, double %old)
            ret double %r
        no:
            ret double 0.0
        }
    """,
        "x86.isel.x86_select_instructions",
    )
    assert "VFMADD213SDr" in mir
    assert "VFMADD213SDm" not in mir
