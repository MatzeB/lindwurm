from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path
from typing import cast

import pytest

from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction, Property
from mir.mioperation import RegisterClassResult
from mir.symbol import SymbolName
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function
from x86.gen.instructions import LEA64rProperties
from x86.gen.registers import R_RCX
from x86.late_combine import x86_late_combine
from x86.operands import (
    CCODE,
    ConstantAddress,
    ImmediateSource2Properties,
)
from x86.parse import parse_mir
from x86.policy import X86Policy
from x86.print import print_context


def _parse(source: str) -> MIFunction:
    function = parse_mir_fragment(StringIO(source))[0]
    _verify(function)
    return function


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)


def _print(function: MIFunction) -> str:
    stream = StringIO()
    print_function(print_context(stream), function)
    return stream.getvalue()


def _simple(bits: int, amount: int, opcode: str = "LEA") -> MIFunction:
    suffix = "<sub_32bit>" if bits == 32 else ""
    if opcode == "LEA":
        name = "LEA64_32r" if bits == 32 else "LEA64r"
        operation = f"%y:x.gr64{suffix}[x.rdi] = x.{name} [{amount}(#0)] %x:x.gr64"
    else:
        name = f"{opcode}{bits}{'ri' if bits == 32 else 'ri32'}"
        operation = (
            f"%y:x.gr64{suffix}[x.rdi], %f:x.eflags = x.{name} [{amount}] "
            f"%x:x.gr64{suffix}"
        )
    return _parse(f"""func @compute scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi):
        {operation}
        %r:x.gr64[x.rax] = x.MOV64rr %y:x.gr64
        x.RET64
        > ^exit %s, %r
        ^exit(%s1:state, %result:x.rax):
    }}""")


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("amount", [-1, 1])
@pytest.mark.parametrize("opcode", ["LEA", "ADD", "SUB"])
def test_incdec_and_roundtrip(bits: int, amount: int, opcode: str) -> None:
    function = _simple(bits, amount, opcode)
    x86_late_combine(function)
    _verify(function)
    delta = -amount if opcode == "SUB" else amount
    expected = f"{'INC' if delta == 1 else 'DEC'}{bits}r"
    assert function.entry().operations[0].name.name == expected
    output = _print(function)
    assert _print(_parse(output)) == output
    x86_late_combine(function)
    assert _print(function) == output


@pytest.mark.parametrize(
    "case", ["different_register", "symbol", "scale", "two_inputs"]
)
def test_ineligible_lea(case: str) -> None:
    function = _simple(64, 1)
    lea = function.entry().operations[0]
    address = lea.props(LEA64rProperties).src
    if case == "different_register":
        constraint = lea.results[0].type
        assert isinstance(constraint, RegisterClassResult)
        constraint._register = R_RCX
    elif case == "symbol":
        address.address = ConstantAddress(
            1, symbol_or_stackaddress=SymbolName("global")
        )
    elif case == "scale":
        address.base, address.index, address.scale = -1, 0, 1
    else:
        assert case == "two_inputs"
        address.index = 0
    _verify(function)
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


@pytest.mark.parametrize("cross_block", [False, True])
def test_flags_live_across_lea(cross_block: bool) -> None:
    split = (
        "x.JMP_1\n        > ^next %s\n      ^next(%s2:state):\n" if cross_block else ""
    )
    state = "s2" if cross_block else "s"
    function = _parse(f"""func @live scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.CMP64ri32 [5] %x:x.gr64
        %y:x.gr64[x.rax] = x.LEA64r [1(#0)] %x:x.gr64
        {split}
        %z:x.gr64<sub_8bit>[x.rcx] = x.SETCCr [$x.below] %f:x.eflags
        x.RET64
        > ^exit %{state}, %y, %z
        ^exit(%s3:state, %result:x.rax, %condition:x.rcx<sub_8bit>):
    }}""")
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


def test_flags_live_around_closed_loop() -> None:
    function = _parse("""func @loop scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.CMP64ri32 [5] %x:x.gr64
        x.JMP_1
        > ^loop %s, %x
      ^loop(%s1:state, %i:x.rax):
        %y:x.gr64[x.rax] = x.LEA64r [1(#0)] %i:x.gr64
        %z:x.gr64<sub_8bit>[x.rcx] = x.SETCCr [$x.below] %f:x.eflags
        x.JMP_1
        > ^loop %s1, %y
        ^exit():
    }""")
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


@pytest.mark.parametrize("condition", [condition.name for condition in CCODE])
@pytest.mark.parametrize("enabled", [True, False])
def test_used_add_flags_are_preserved(condition: str, enabled: bool) -> None:
    function = _parse(f"""func @carry scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax):
        %y:x.gr64[x.rax], %f:x.eflags = x.ADD64ri32 [1] %x:x.gr64
        %z:x.gr64<sub_8bit>[x.rcx] = x.SETCCr [$x.{condition.lower()}] %f:x.eflags
        x.RET64
        > ^exit %s, %y, %z
        ^exit(%s1:state, %result:x.rax, %condition:x.rcx<sub_8bit>):
    }}""")
    x86_late_combine(function, X86Policy(use_inc_dec=enabled))
    _verify(function)
    uses_carry = condition in ("BELOW", "ABOVE", "BELOW_EQUAL", "ABOVE_EQUAL")
    expected = "INC64r" if enabled and not uses_carry else "ADD64ri32"
    assert function.entry().operations[0].name.name == expected


def test_lahf_blocks_incdec() -> None:
    function = _parse("""func @flags scheduled registers_assigned {
      ^entry(%s:state, %x:x.rdi):
        %y:x.gr64[x.rdi], %f:x.eflags = x.ADD64ri32 [-1] %x:x.gr64
        %h:x.ah = x.LAHF %f:x.eflags
        x.RET64
        > ^exit %s, %y, %h
        ^exit(%s1:state, %result:x.rdi, %flags:x.ah):
    }""")
    before = _print(function)
    x86_late_combine(function)
    _verify(function)
    assert _print(function) == before


@pytest.mark.parametrize("property", [SCHEDULED, REGISTERS_ASSIGNED])
def test_requires_allocated_schedule(property: Property) -> None:
    function = _simple(64, 1)
    function.properties.remove(property)
    with pytest.raises(ValueError, match="scheduled, allocated"):
        x86_late_combine(function)


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("amount", [-2147483648, -17, -1, 1, 42, 2147483647])
def test_lea_immediate_without_incdec(bits: int, amount: int) -> None:
    function = _simple(bits, amount)
    x86_late_combine(function, X86Policy(use_inc_dec=False))
    _verify(function)
    operation = function.entry().operations[0]
    subtract = -2147483648 < amount < 0
    family = "SUB" if subtract else "ADD"
    assert operation.name.name == f"{family}{bits}{'ri' if bits == 32 else 'ri32'}"
    assert cast(ImmediateSource2Properties, operation.properties).src2 == (
        -amount if subtract else amount
    )


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("destination", ["RAX", "RCX"])
def test_lea_register_add(bits: int, destination: str) -> None:
    suffix = "<sub_32bit>" if bits == 32 else ""
    name = "LEA64_32r" if bits == 32 else "LEA64r"
    operation = (
        f"%z:x.gr64{suffix}[x.{destination.lower()}] = x.{name} "
        "[0(#0, #1, 1)] %x:x.gr64, %y:x.gr64"
    )
    function = _parse(f"""func @sum scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax, %y:x.rcx):
        {operation}
        x.RET64
        > ^exit %s, %z
        ^exit(%s1:state, %result:x.{destination.lower()}{suffix}):
    }}""")
    x86_late_combine(function)
    _verify(function)
    assert function.entry().operations[0].name.name == f"ADD{bits}rr"


def test_lea_doubled_index() -> None:
    function = _simple(64, 0)
    lea = function.entry().operations[0]
    lea.props(LEA64rProperties).src.base = -1
    lea.props(LEA64rProperties).src.index = 0
    lea.props(LEA64rProperties).src.scale = 1
    _verify(function)
    x86_late_combine(function)
    _verify(function)
    operation = function.entry().operations[0]
    assert operation.name.name == "ADD64rr"
    assert operation.operands[0].value is operation.operands[1].value


@pytest.mark.parametrize("opcode", ["ADD", "SUB"])
def test_unsigned_immediate_bits(opcode: str) -> None:
    function = _simple(32, 0xFFFFFFFF, opcode)
    x86_late_combine(function)
    _verify(function)
    expected = "DEC32r" if opcode == "ADD" else "INC32r"
    assert function.entry().operations[0].name.name == expected


def test_lazy_liveness_continues_through_flag_definition() -> None:
    function = _parse("""func @walk scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %a:x.gr64[x.rax] = x.LEA64r [1(#0)] %x:x.gr64
        %f:x.eflags = x.CMP64ri32 [5] %a:x.gr64
        %b:x.gr64[x.rax] = x.LEA64r [1(#0)] %a:x.gr64
        %z:x.gr64<sub_8bit>[x.rcx] = x.SETCCr [$x.below] %f:x.eflags
        %c:x.gr64[x.rax] = x.LEA64r [1(#0)] %b:x.gr64
        x.RET64
        > ^exit %s, %c, %z
        ^exit(%s1:state, %result:x.rax, %condition:x.rcx<sub_8bit>):
    }""")
    x86_late_combine(function)
    _verify(function)
    assert [op.name.name for op in function.entry().operations] == [
        "INC64r",
        "CMP64ri32",
        "LEA64r",
        "SETCCr",
        "INC64r",
        "RET64",
    ]


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("amount", [-1, 1])
def test_native_wraparound(tmp_path: Path, bits: int, amount: int) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    function = _simple(bits, amount)
    x86_late_combine(function)
    layout_blocks(function)
    _verify(function)
    output = StringIO()
    x86_emit_function(output, "compute", function)
    assembly, library = tmp_path / "incdec.s", tmp_path / "incdec.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    run = ctypes.CDLL(str(library)).compute
    run.argtypes, run.restype = [ctypes.c_uint64], ctypes.c_uint64
    mask, sign = (1 << bits) - 1, 1 << (bits - 1)
    for value in (0, 1, sign - 1, sign, mask, 0xAAAAAAAAFFFFFFFF):
        assert run(value) == (value + amount) & mask


def test_native_redundant_vector_zero(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    if "avx" not in Path("/proc/cpuinfo").read_text(encoding="utf-8").split():
        pytest.skip("requires AVX")
    fixture = Path(__file__).parents[1] / "x86/regalloc/redundant_vector_zero.mi"
    with fixture.open() as stream:
        module = parse_mir(stream)
    output = StringIO()
    names: list[str] = []
    for function in module.functions:
        if function.name in ("call_clobber", "entry_backedge"):
            continue
        x86_late_combine(function)
        layout_blocks(function)
        _verify(function)
        x86_emit_function(output, function.name, function, function_number=len(names))
        names.append(function.name)
    assembly, library = tmp_path / "zero.s", tmp_path / "zero.so"
    assembly.write_text(output.getvalue())
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    loaded = ctypes.CDLL(str(library))
    for name in names:
        run = getattr(loaded, name)
        run.restype = ctypes.c_double
        if name == "join":
            run.argtypes = [ctypes.c_int]
            assert run(0).hex() == "0x0.0p+0"
            assert run(1).hex() == "0x0.0p+0"
        else:
            run.argtypes = [ctypes.c_double, ctypes.c_double]
            assert run(1.0, 3.0).hex() == "0x0.0p+0"


def _zero_then_test(between_compare_and_use: bool) -> MIFunction:
    compare = "%f:x.eflags = x.CMP64ri32 [5] %x:x.gr64"
    zero = "%z:x.gr64<sub_32bit>[x.rcx] = x.MOV32ri [0]"
    first, second = (compare, zero) if between_compare_and_use else (zero, compare)
    return _parse(f"""func @zero scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax):
        {first}
        {second}
        %c:x.gr64<sub_8bit>[x.rdx] = x.SETCCr [$x.below] %f:x.eflags
        x.RET64
        > ^exit %s, %z, %c
        ^exit(%s1:state, %result:x.rcx<sub_32bit>, %condition:x.rdx<sub_8bit>):
    }}""")


def test_zero_move_becomes_xor_where_flags_are_dead() -> None:
    function = _zero_then_test(between_compare_and_use=False)
    x86_late_combine(function)
    _verify(function)
    text = _print(function)
    assert "MOV32r0" in text and "MOV32ri" not in text
    # The MIR roundtrips, and emission writes the zeroing idiom.
    (reparsed,) = parse_mir_fragment(StringIO(text))
    _verify(reparsed)
    layout_blocks(function)
    out = StringIO()
    x86_emit_function(out, "zero", function)
    assert "\txorl\t%ecx, %ecx\n" in out.getvalue()


def test_zero_move_hoists_before_flags_definition() -> None:
    function = _zero_then_test(between_compare_and_use=True)
    x86_late_combine(function)
    _verify(function)
    assert [op.name.name for op in function.entry().operations[:2]] == [
        "MOV32r0",
        "CMP64ri32",
    ]
    before = _print(function)
    x86_late_combine(function)
    assert _print(function) == before


def test_cross_block_flags_do_not_disable_unrelated_zeroing() -> None:
    function = _parse("""func @precise scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.CMP64ri32 [5] %x:x.gr64
        %z:x.gr64<sub_32bit>[x.rcx] = x.MOV32ri [0]
        x.JMP_1
        > ^use %s, %z
      ^use(%s1:state, %zero:x.rcx<sub_32bit>):
        %c:x.gr64<sub_8bit>[x.rdx] = x.SETCCr [$x.below] %f:x.eflags
        %z1:x.gr64<sub_32bit>[x.rax] = x.MOV32ri [0]
        x.JMP_1
        > ^done %s1, %z1, %c
      ^done(%s2:state, %result:x.rax<sub_32bit>, %condition:x.rdx<sub_8bit>):
        x.RET64
        > ^exit %s2, %result, %condition
        ^exit(%s3:state, %result1:x.rax<sub_32bit>, %condition1:x.rdx<sub_8bit>):
    }""")
    x86_late_combine(function)
    _verify(function)
    assert function.blocks[0].operations[0].name.name == "MOV32r0"
    assert function.blocks[1].operations[1].name.name == "MOV32r0"


@pytest.mark.parametrize(
    "intervening",
    [
        "%f:x.eflags = x.CMP64ri32 [5] %x:x.gr64",
        "%f:x.eflags = x.CMP64ri32 [5] %y:x.gr64\n "
        "%t:x.gr64[x.rcx] = x.MOV64rr %y:x.gr64",
        "%f:x.eflags = x.CMP64ri32 [5] %y:x.gr64\n "
        "%t:x.gr64[x.rdi] = x.MOV64rr %x:x.gr64",
    ],
)
def test_zero_cannot_hoist_across_destination_access(intervening: str) -> None:
    function = _parse(f"""func @live scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rcx, %y:x.rax):
        {intervening}
        %z:x.gr64<sub_32bit>[x.rcx] = x.MOV32ri [0]
        %c:x.gr64<sub_8bit>[x.rdx] = x.SETCCr [$x.below] %f:x.eflags
        x.RET64
        > ^exit %s, %z, %c
        ^exit(%s1:state, %result:x.rcx<sub_32bit>, %condition:x.rdx<sub_8bit>):
    }}""")
    x86_late_combine(function)
    _verify(function)
    assert any(op.name.name == "MOV32ri" for op in function.entry().operations)


def test_zero_keeps_flags_defined_in_predecessor() -> None:
    function = _parse("""func @incoming scheduled registers_assigned {
      ^entry(%s:state, %x:x.rax):
        %f:x.eflags = x.CMP64ri32 [5] %x:x.gr64
        x.JMP_1
        > ^use %s
      ^use(%s1:state):
        %z:x.gr64<sub_32bit>[x.rcx] = x.MOV32ri [0]
        %c:x.gr64<sub_8bit>[x.rdx] = x.SETCCr [$x.below] %f:x.eflags
        x.RET64
        > ^exit %s1, %z, %c
        ^exit(%s2:state, %result:x.rcx<sub_32bit>, %condition:x.rdx<sub_8bit>):
    }""")
    x86_late_combine(function)
    _verify(function)
    assert function.blocks[1].operations[0].name.name == "MOV32ri"


@pytest.mark.parametrize("bits", [32, 64])
def test_identity_copy_removal_preserves_narrow_zero_extension(bits: int) -> None:
    suffix = "<sub_32bit>" if bits == 32 else ""
    function = _parse(f"""func @identity scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rax):
        %y:x.gr64{suffix}[x.rax] = x.MOV{bits}rr %x:x.gr64{suffix}
        x.RET64
        > ^exit %s, %y
        ^exit(%s1:state, %result:x.rax):
    }}""")
    x86_late_combine(function)
    _verify(function)
    names = [op.name.name for op in function.entry().operations]
    assert (f"MOV{bits}rr" in names) == (bits == 32)
    if bits == 64:
        assert (
            function.entry().outs[0].operands[1].value is function.entry().arguments[1]
        )
