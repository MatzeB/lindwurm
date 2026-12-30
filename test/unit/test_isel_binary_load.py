"""Choose useful binary memory operands without weakening load-fold legality."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import cast

import pytest

from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.driver import cg_function
from passes.run import PassRunContext
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.operands import AddressProperties, ImmediateSource2Properties

SHAPES = [
    ("float", "2.5", "SS"),
    ("double", "2.5", "SD"),
    ("<4 x float>", "<float 2.5, float 2.5, float 2.5, float 2.5>", "PS"),
    ("<2 x double>", "<double 2.5, double 2.5>", "PD"),
]


def _compile(source: str, stop_after: str | None = None) -> str:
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
                    check_regalloc=stop_after is None,
                ),
                function,
                number,
            )
    return output.getvalue()


def _source(
    typ: str,
    constant: str,
    opcode: str,
    *,
    avx: bool = False,
    constant_first: bool = False,
    align: int = 16,
    case: str = "plain",
) -> str:
    declaration = ""
    constant_load = ""
    if typ.startswith("<"):
        # Vector literals are synthesized in registers; use a real independent
        # load to exercise the competition between two legal memory operands.
        declaration = f"@constant_pool = private constant {typ} {constant}, align 16"
        constant_load = f"%constant = load {typ}, ptr @constant_pool, align 16"
        constant = "%constant"
    lhs, rhs = (constant, "%old") if constant_first else ("%old", constant)
    qualifier = "volatile " if case == "volatile" else ""
    barrier = f"store {typ} zeroinitializer, ptr %out" if case == "barrier" else ""
    shared = f"store {typ} %old, ptr %out" if case == "shared" else ""
    attributes = '"target-features"="+avx"' if avx else ""
    return f"""
        {declaration}
        define void @compute(ptr %p, ptr %out) {attributes} {{
            {constant_load}
            %old = load {qualifier}{typ}, ptr %p, align {align}
            {barrier}
            %result = {opcode} {typ} {lhs}, {rhs}
            {shared}
            store {typ} %result, ptr %p, align {align}
            ret void
        }}
    """


def _reads_pointer(source: str, mnemonic: str) -> bool:
    """Whether the emitted `mnemonic` reads its memory operand through the
    pointer argument rather than from a constant. Simplification turns the
    vector shapes' load of `@constant_pool` into a constant, whose pool load
    selection makes and a later pass folds, so selection's MIR no longer
    shows that choice."""
    (line,) = [
        line.strip()
        for line in _compile(source).splitlines()
        if line.strip().startswith(mnemonic + "\t")
    ]
    assert "(%rdi)" in line or "(%rip)" in line, line
    return "(%rdi)" in line


def _select(source: str) -> MIFunction:
    (function,) = list(
        parse_mir_fragment(
            StringIO(_compile(source, "x86.isel.x86_select_instructions"))
        )
    )
    return function


@pytest.mark.parametrize("typ,constant,suffix", SHAPES)
@pytest.mark.parametrize("opcode,machine", [("fadd", "ADD"), ("fmul", "MUL")])
@pytest.mark.parametrize("avx", [False, True])
@pytest.mark.parametrize("constant_first", [False, True])
def test_ordered_load_wins_over_constant(
    typ: str,
    constant: str,
    suffix: str,
    opcode: str,
    machine: str,
    avx: bool,
    constant_first: bool,
) -> None:
    source = _source(typ, constant, opcode, avx=avx, constant_first=constant_first)
    function = _select(source)
    name = f"{'V' if avx else ''}{machine}{suffix}rm"
    (binary,) = [op for op in function.entry().operations if op.name.name == name]
    address = cast(ImmediateSource2Properties, binary.properties).src2
    assert isinstance(address, AddressProperties)
    assert address.base >= 0  # The pointer argument, not the constant pool.
    store = next(
        op for op in function.entry().operations if op.name.name.endswith("mr")
    )
    assert store.operands[0].value is binary.results[0]
    _compile(source)


@pytest.mark.parametrize("typ,constant,suffix", SHAPES)
@pytest.mark.parametrize("opcode,machine", [("fsub", "SUB"), ("fdiv", "DIV")])
@pytest.mark.parametrize("constant_first", [False, True])
def test_noncommutative_operand_order(
    typ: str,
    constant: str,
    suffix: str,
    opcode: str,
    machine: str,
    constant_first: bool,
) -> None:
    source = _source(typ, constant, opcode, constant_first=constant_first)
    if typ.startswith("<"):
        mnemonic = f"{machine}{suffix}".lower()
        assert _reads_pointer(source, mnemonic) is constant_first
        return
    function = _select(source)
    (binary,) = [
        op
        for op in function.entry().operations
        if op.name.name == f"{machine}{suffix}rm"
    ]
    address = cast(ImmediateSource2Properties, binary.properties).src2
    assert isinstance(address, AddressProperties)
    assert (address.base >= 0) is constant_first
    if not constant_first:
        assert address.address is not None
        assert str(address.address.symbol_or_stackaddress).startswith("const")


@pytest.mark.parametrize("case", ["shared", "volatile", "barrier"])
@pytest.mark.parametrize("shape", [SHAPES[1], SHAPES[3]])
def test_restricted_ordered_load_memory_operand(
    case: str,
    shape: tuple[str, str, str],
) -> None:
    typ, constant, suffix = shape
    source = _source(typ, constant, "fadd", case=case)
    # The add retains the read at its original state position, in front of
    # a store that stands between the load and the add.
    kept = case == "barrier" or (case == "volatile" and suffix == "SD")
    if typ.startswith("<"):
        assert _reads_pointer(source, f"add{suffix}".lower()) is kept
        return
    function = _select(source)
    (binary,) = [
        op for op in function.entry().operations if op.name.name == f"ADD{suffix}rm"
    ]
    address = cast(ImmediateSource2Properties, binary.properties).src2
    assert isinstance(address, AddressProperties)
    if kept:
        assert address.base >= 0
    else:
        assert address.base == -1
        assert address.address is not None
        assert str(address.address.symbol_or_stackaddress).startswith("const")
    _compile(source)


@pytest.mark.parametrize("avx", [False, True])
@pytest.mark.parametrize("align", [8, 16])
def test_preference_preserves_packed_alignment_check(avx: bool, align: int) -> None:
    typ, constant, suffix = SHAPES[3]
    source = _source(typ, constant, "fadd", avx=avx, align=align)
    mnemonic = f"{'v' if avx else ''}add{suffix.lower()}"
    assert _reads_pointer(source, mnemonic) is (avx or align == 16)


@pytest.mark.parametrize(
    "opcode,machine",
    [("add", "PADDD"), ("and", "ANDPS"), ("or", "ORPS"), ("xor", "XORPS")],
)
def test_packed_integer_load_preference(opcode: str, machine: str) -> None:
    source = _source("<4 x i32>", "<i32 3, i32 3, i32 3, i32 3>", opcode)
    function = _select(source)
    (binary,) = [
        op for op in function.entry().operations if op.name.name == f"{machine}rm"
    ]
    address = cast(ImmediateSource2Properties, binary.properties).src2
    assert isinstance(address, AddressProperties)
    assert address.base >= 0
    _compile(source)


def test_repeated_adds_share_constant_outside_loop() -> None:
    assembly = _compile("""
        define void @repeated(ptr %p, i32 %count) "target-features"="+avx" {
        entry:
            br label %loop
        loop:
            %n = phi i32 [0, %entry], [%next, %loop]
            %a = load double, ptr %p
            %b = fadd double %a, 2.5
            store double %b, ptr %p
            %c = load double, ptr %p
            %d = fadd double %c, 2.5
            store double %d, ptr %p
            %next = add i32 %n, 1
            %more = icmp ult i32 %next, %count
            br i1 %more, label %loop, label %exit
        exit:
            ret void
        }
    """)
    lines = assembly.splitlines()
    loads = [i for i, line in enumerate(lines) if "vmovsd\t.Lconst." in line]
    adds = [i for i, line in enumerate(lines) if "vaddsd\t" in line]
    assert len(loads) == 1
    assert len(adds) == 2
    # The constant is shared outside the loop. The first add reads %p;
    # the second uses the value forwarded from its preceding store.
    assert sum("vaddsd\t(" in line for line in lines) == 1
    label = max(i for i in range(adds[0]) if lines[i].startswith(".LBB"))
    assert loads[0] < label


@pytest.mark.parametrize("opcode", ["fadd", "fmul", "fsub", "fdiv"])
@pytest.mark.parametrize("constant_first", [False, True])
def test_binary_memory_operand_execution(
    tmp_path: Path,
    opcode: str,
    constant_first: bool,
) -> None:
    if platform.machine().lower() not in {"x86_64", "amd64"}:
        pytest.skip("requires x86-64")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires a C compiler")
    assembly = tmp_path / "binary.s"
    assembly.write_text(
        _compile(_source("double", "2.5", opcode, constant_first=constant_first))
    )
    library = tmp_path / "binary.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    compute = lib.compute
    compute.argtypes = [
        ctypes.POINTER(ctypes.c_double),
        ctypes.POINTER(ctypes.c_double),
    ]
    compute.restype = None
    value = ctypes.c_double(8.0)
    out = ctypes.c_double()
    compute(ctypes.byref(value), ctypes.byref(out))
    a, b = (2.5, 8.0) if constant_first else (8.0, 2.5)
    expected = {"fadd": a + b, "fmul": a * b, "fsub": a - b, "fdiv": a / b}[opcode]
    assert value.value == expected
