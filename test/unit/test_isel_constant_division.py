"""Division and remainder by constants, run natively against Python's results."""

from __future__ import annotations

import ctypes
import platform
import random
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context

WIDTHS = (8, 16, 12, 32, 48, 64)
OPERATIONS = ("udiv", "urem", "sdiv", "srem")


def _divisors(bits: int) -> list[int]:
    """Signed and unsigned interesting divisors of `bits`, as LLVM constants."""
    top = 1 << (bits - 1)
    values = {1, -1, 2, -2, 3, -3, 5, 7, -7, 10, 16, -16, 641, -641, top - 1}
    values |= {-top, top - 3, (1 << (bits - 2)), 139968, 1000000007}
    rng = random.Random(bits)  # noqa: S311
    values |= {rng.randrange(-top, top) for _ in range(4)}
    return sorted(v for v in values if -top <= v < top and v != 0)


def _name(operation: str, bits: int, divisor: int) -> str:
    return f"{operation}{bits}_{'m' if divisor < 0 else ''}{abs(divisor)}"


def _source(attributes: str = "") -> str:
    functions: list[str] = []
    for bits in WIDTHS:
        for divisor in _divisors(bits):
            for operation in OPERATIONS:
                if bits == 64:
                    body = f"%result = {operation} i64 %x, {divisor}\nret i64 %result"
                else:
                    extend = "sext" if operation[0] == "s" else "zext"
                    body = (
                        f"%narrow = trunc i64 %x to i{bits}\n"
                        f"%r = {operation} i{bits} %narrow, {divisor}\n"
                        f"%result = {extend} i{bits} %r to i64\n"
                        "ret i64 %result"
                    )
                functions.append(
                    f"define i64 @{_name(operation, bits, divisor)}(i64 %x) "
                    f"{attributes} {{\n{body}\n}}"
                )
    return "\n".join(functions)


@pytest.fixture(scope="module", params=[False, True])
def library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("constant-division")
    attributes = '"target-features"="+bmi2,-avx"' if request.param else ""
    module = parse(StringIO(_source(attributes)))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(x86_context(output, {}), function, number)
    assembly = directory / "division.s"
    assembly.write_text(output.getvalue(), encoding="utf-8")
    mnemonics = {
        line.split()[0] for line in output.getvalue().splitlines() if line[:1] == "\t"
    }
    assert not mnemonics & {"divl", "divq", "idivl", "idivq"}, "a division was left"
    assert ("mulxq" in mnemonics) == request.param
    helper = directory / "cpu.c"
    helper.write_text(
        'int has_bmi2(void) { return __builtin_cpu_supports("bmi2"); }\n',
        encoding="utf-8",
    )
    shared = directory / "division.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(shared)],
        check=True,
        capture_output=True,
    )
    result = ctypes.CDLL(str(shared))
    if request.param and not result.has_bmi2():
        pytest.skip("host cannot execute BMI2")
    return result


def _expected(operation: str, bits: int, x: int, divisor: int) -> int:
    mask = (1 << bits) - 1
    narrow = x & mask
    if operation[0] == "u":
        dividend, d = narrow, divisor & mask
        result = dividend // d if operation == "udiv" else dividend % d
    else:
        dividend = narrow - (1 << bits) if narrow >> (bits - 1) else narrow
        d = divisor
        quotient = abs(dividend) // abs(d)
        if (dividend < 0) != (d < 0):
            quotient = -quotient
        result = quotient if operation == "sdiv" else dividend - quotient * d
    return result & mask


def _dividends(bits: int, divisor: int) -> list[int]:
    top = 1 << (bits - 1)
    mask = (1 << bits) - 1
    d = abs(divisor)
    values = {0, 1, 2, top - 1, top, top + 1, mask, mask - 1, d, d - 1, d + 1}
    values |= {mask - mask % d, mask - mask % d - 1, top - top % d, (-d) & mask}
    rng = random.Random(bits * 1000 + divisor)  # noqa: S311
    values |= {rng.randrange(1 << bits) for _ in range(40)}
    return sorted(v & mask for v in values)


@pytest.mark.parametrize("bits", WIDTHS)
@pytest.mark.parametrize("operation", OPERATIONS)
def test_division_by_constant(library: ctypes.CDLL, operation: str, bits: int) -> None:
    mask = (1 << bits) - 1
    garbage = ((1 << 64) - 1) ^ mask
    for divisor in _divisors(bits):
        function = getattr(library, _name(operation, bits, divisor))
        function.argtypes = [ctypes.c_uint64]
        function.restype = ctypes.c_uint64
        for x in _dividends(bits, divisor):
            if operation[0] == "s" and divisor == -1 and x == 1 << (bits - 1):
                # INT_MIN / -1 overflows, which LLVM leaves undefined.
                continue
            expected = _expected(operation, bits, x, divisor)
            # Garbage above a narrow dividend must not matter.
            for high in (0, garbage) if bits < 64 else (0,):
                got = function(x | high) & mask
                assert got == expected, (operation, bits, divisor, x | high)
