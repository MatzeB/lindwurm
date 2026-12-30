"""Native-width memory updates supply flags without testing a widened result."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from passes.run import PassRunContext
from x86.driver import context as x86_context

_OPERATIONS = ("add", "sub", "and", "or", "xor")
_PREDICATES = ("eq", "ne", "slt", "sge", "sgt", "sle", "ugt", "ule", "ult", "uge")


def _source(
    bits: int,
    operation: str,
    predicate: str,
    *,
    immediate: int | None = None,
    clobber: bool = False,
    name: str = "compute",
    reverse: bool = False,
) -> str:
    other = "%x" if immediate is None else str(immediate)
    lhs, rhs = ("0", "%n") if reverse else ("%n", "0")
    call = f"call void @change{bits}(ptr %p)" if clobber else ""
    result = (
        "br i1 %c, label %yes, label %no\nyes:\nret i32 1\nno:\nret i32 0"
        if clobber
        else "%r = zext i1 %c to i32\nret i32 %r"
    )
    return f"""define i32 @{name}(ptr %p, i{bits} %x) {{
      %v = load i{bits}, ptr %p, align 1
      %n = {operation} i{bits} %v, {other}
      store i{bits} %n, ptr %p, align 1
      %c = icmp {predicate} i{bits} {lhs}, {rhs}
      {call}
      {result}
    }}"""


def _compile(source: str, stop_after: str | None = None) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for i, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(
                x86_context(
                    output,
                    {},
                    check_regalloc=True,
                    pass_context=PassRunContext(stop_after=stop_after),
                ),
                function,
                i,
            )
    return output.getvalue()


@pytest.mark.parametrize("bits", [8, 16])
@pytest.mark.parametrize("operation", _OPERATIONS)
@pytest.mark.parametrize("predicate", _PREDICATES)
# -3 is a sign-extended 8-bit immediate that is no identity of any of the
# operations (and with -1 would be the value, or with it a constant).
@pytest.mark.parametrize("immediate", [None, -3])
def test_native_memory_flags(
    bits: int, operation: str, predicate: str, immediate: int | None
) -> None:
    mir = _compile(
        _source(bits, operation, predicate, immediate=immediate),
        "x86.isel.x86_select_instructions",
    )
    # `ult 0` and `uge 0` are constants, which simplification folds.
    allowed = operation in ("and", "or", "xor") or predicate in (
        "eq",
        "ne",
        "slt",
        "sge",
        "ult",
        "uge",
    )
    memory = f"{operation.upper()}{bits}{'mr' if immediate is None else 'mi'}"
    assert (memory in mir) == allowed
    if allowed:
        assert f"TEST{bits}" not in mir
        assert f"CMP{bits}" not in mir


@pytest.mark.parametrize("bits", [8, 16])
def test_reversed_comparison(bits: int) -> None:
    assembly = _compile(_source(bits, "sub", "sgt", reverse=True))
    suffix = "b" if bits == 8 else "w"
    assert f"\tsub{suffix}\t" in assembly
    assert "\tsets\t" in assembly
    assert "\ttest" not in assembly


@pytest.mark.parametrize("bits", [8, 16])
def test_register_wrap_still_needs_narrow_test(bits: int) -> None:
    assembly = _compile(f"""define i32 @compute(i{bits} %v) {{
      %n = add i{bits} %v, 1
      %c = icmp eq i{bits} %n, 0
      %r = zext i1 %c to i32
      ret i32 %r
    }}""")
    assert f"\ttest{'b' if bits == 8 else 'w'}\t" in assembly


def _name(
    bits: int, operation: str, predicate: str, clobber: bool, immediate: bool
) -> str:
    return f"f{bits}_{operation}_{predicate}_{int(clobber)}_{int(immediate)}"


@pytest.fixture(scope="module")
def library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires an assembler/linker")
    sources = []
    for bits in (8, 16):
        # The callee changes the memory and flags; repair must use the old load.
        sources.append(f"""define void @change{bits}(ptr %p) {{
          %v = load i{bits}, ptr %p, align 1
          %w = xor i{bits} %v, -1
          store i{bits} %w, ptr %p, align 1
          ret void
        }}""")
        for operation in _OPERATIONS:
            for predicate in ("eq", "slt", "sgt", "ugt"):
                for clobber in (False, True):
                    sources.append(
                        _source(
                            bits,
                            operation,
                            predicate,
                            clobber=clobber,
                            name=_name(bits, operation, predicate, clobber, False),
                        )
                    )
            for clobber in (False, True):
                sources.append(
                    _source(
                        bits,
                        operation,
                        "eq",
                        clobber=clobber,
                        immediate=-1,
                        name=_name(bits, operation, "eq", clobber, True),
                    )
                )
    directory = tmp_path_factory.mktemp("narrow-rmw")
    asm = directory / "rmw.s"
    asm.write_text(_compile("\n".join(sources)), encoding="utf-8")
    lib = directory / "rmw.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(asm), "-o", str(lib)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(lib))


@pytest.mark.parametrize("bits", [8, 16])
@pytest.mark.parametrize("operation", _OPERATIONS)
@pytest.mark.parametrize("clobber", [False, True])
def test_execution(
    library: ctypes.CDLL, bits: int, operation: str, clobber: bool
) -> None:
    mask = (1 << bits) - 1
    sign = 1 << (bits - 1)
    samples = (0, 1, 2, sign - 1, sign, sign + 1, mask)
    typ = ctypes.c_uint8 if bits == 8 else ctypes.c_uint16
    for predicate, immediate in [
        ("eq", False),
        ("slt", False),
        ("sgt", False),
        ("ugt", False),
        ("eq", True),
    ]:
        function = getattr(
            library, _name(bits, operation, predicate, clobber, immediate)
        )
        function.argtypes = [ctypes.c_void_p, typ]
        function.restype = ctypes.c_uint32
        for a in samples:
            for b in (mask,) if immediate else samples:
                expected = {
                    "add": a + b,
                    "sub": a - b,
                    "and": a & b,
                    "or": a | b,
                    "xor": a ^ b,
                }[operation] & mask
                signed = expected - (1 << bits) if expected & sign else expected
                condition = {
                    "eq": expected == 0,
                    "slt": signed < 0,
                    "sgt": signed > 0,
                    "ugt": expected > 0,
                }[predicate]
                memory = (ctypes.c_ubyte * 4)(0xA5, 0xA5, 0xA5, 0xA5)
                pointer = ctypes.byref(memory, 1)
                ctypes.cast(pointer, ctypes.POINTER(typ))[0] = a
                assert function(pointer, b) == condition
                assert ctypes.cast(pointer, ctypes.POINTER(typ))[0] == (
                    expected ^ mask if clobber else expected
                )
                assert memory[0] == memory[1 + bits // 8] == memory[3] == 0xA5
