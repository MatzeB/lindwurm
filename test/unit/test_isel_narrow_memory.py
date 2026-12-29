"""Exact-width arithmetic folds, narrow consumers, and protected-page loads."""

from __future__ import annotations

import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from x86.driver import context as x86_context
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy

OPCODES = ("add", "sub", "and", "or", "xor")


def _source(opcode: str, bits: int, left: bool, case: str = "plain") -> str:
    qualifier = case + " " if case in ("atomic", "volatile") else ""
    ordering = f" monotonic, align {max(1, bits // 8)}" if case == "atomic" else ""
    between = f"store i{bits} 7, ptr %p" if case == "store" else ""
    shared = f"store i{bits} %b, ptr %out" if case == "shared" else ""
    lhs, rhs = ("%b", "%a") if left else ("%a", "%b")
    return f"""
        define i64 @{opcode}{bits}_{int(left)}(i64 %x, ptr %p, ptr %out) {{
            %a = trunc i64 %x to i{bits}
            %b = load {qualifier}i{bits}, ptr %p{ordering}
            {between}
            %r = {opcode} i{bits} {lhs}, {rhs}
            {shared}
            %z = zext i{bits} %r to i64
            %s = sext i{bits} %r to i64
            %l = lshr i{bits} %r, 1
            %lz = zext i{bits} %l to i64
            %h = ashr i{bits} %r, 1
            %hs = sext i{bits} %h to i64
            %c = icmp slt i{bits} %r, 0
            %cz = zext i1 %c to i64
            %sum1 = add i64 %z, %s
            %sum2 = add i64 %lz, %hs
            %sum3 = add i64 %sum1, %sum2
            %sum4 = add i64 %sum3, %cz
            ret i64 %sum4
        }}
    """


@pytest.mark.parametrize("opcode", OPCODES)
@pytest.mark.parametrize(
    ("bits", "case"),
    [
        (bits, case)
        for bits in (7, 8, 15, 16)
        for case in ("plain", "volatile", "atomic", "store", "shared")
        if case != "atomic" or bits in (8, 16)
    ],
)
@pytest.mark.parametrize("left", [False, True])
def test_narrow_memory_selection(opcode: str, bits: int, left: bool, case: str) -> None:
    module = parse(StringIO(_source(opcode, bits, left, case)))
    assert module is not None
    function = module.functions[0]
    selected = lower_to_x86(function, x86_policy(function))
    verify = MIVerifyContext()
    check_function(verify, selected)
    assert not verify.errors
    names = [op.name.name for block in selected.blocks for op in block.operations]
    # A store between the load and the operation does not keep the
    # operation from reading where the load stood, in front of the store.
    folded = (
        case in ("plain", "store") and bits in (8, 16) and (opcode != "sub" or not left)
    )
    assert (f"{opcode.upper()}{bits}rm" in names) == folded
    # Even for odd logical widths, memory is never read by a widened binop.
    assert f"{opcode.upper()}32rm" not in names


@pytest.mark.parametrize("opcode", OPCODES)
@pytest.mark.parametrize("bits", [8, 16])
def test_extended_load_keeps_wide_arithmetic(opcode: str, bits: int) -> None:
    module = parse(
        StringIO(f"""
        define i32 @wide(i32 %x, ptr %p) {{
            %b = load i{bits}, ptr %p
            %wide = zext i{bits} %b to i32
            %r = {opcode} i32 %x, %wide
            ret i32 %r
        }}
    """)
    )
    assert module is not None
    output = StringIO()
    cg_function(x86_context(output, {}, check_regalloc=True), module.functions[0], 0)
    assembly = output.getvalue()
    assert ("movzbl" if bits == 8 else "movzwl") in assembly
    assert f"\t{opcode}b\t" not in assembly
    assert f"\t{opcode}w\t" not in assembly


# One inaccessible page immediately after the byte/word exposes an over-read.
# Arithmetic has multiple users, including consumers requiring defined upper
# bits and a signed comparison; the source register's upper bits are dirty.
_HARNESS = r"""
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <unistd.h>
typedef uint64_t (*function)(uint64_t, void *, void *);
DECLARATIONS
struct entry { function fn; int bits, op, left; };
static const struct entry entries[] = { ENTRIES };
int main(void) {
    long page = sysconf(_SC_PAGESIZE);
    char *memory = mmap(0, 2 * page, PROT_READ | PROT_WRITE,
                        MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (memory == MAP_FAILED || mprotect(memory + page, page, PROT_NONE)) return 1;
    for (unsigned i = 0; i < sizeof(entries) / sizeof(entries[0]); ++i) {
        struct entry e = entries[i];
        uint64_t mask = (UINT64_C(1) << e.bits) - 1;
        uint64_t sign = UINT64_C(1) << (e.bits - 1);
        uint64_t values[] = {0, 1, 3, sign - 1, sign, sign + 1, mask - 1, mask};
        void *p = memory + page - e.bits / 8;
        for (unsigned a = 0; a < 8; ++a) for (unsigned b = 0; b < 8; ++b) {
            if (e.bits == 8) *(uint8_t *)p = values[b];
            else *(uint16_t *)p = values[b];
            uint64_t x = e.left ? values[b] : values[a];
            uint64_t y = e.left ? values[a] : values[b];
            uint64_t z = e.op == 0 ? x + y : e.op == 1 ? x - y :
                         e.op == 2 ? x & y : e.op == 3 ? x | y : x ^ y;
            z &= mask;
            int64_t s = (int64_t)(z ^ sign) - (int64_t)sign;
            uint64_t expected = z + s + (z >> 1) + (s >> 1) + (s < 0);
            for (unsigned dirty = 0; dirty < 2; ++dirty) {
                uint64_t input = values[a] | (dirty ? ~mask : 0);
                uint64_t actual = e.fn(input, p, p);
                if (actual != expected) {
                    fprintf(stderr, "%u %u %u: %llu != %llu\n", i, a, b,
                            (unsigned long long)actual, (unsigned long long)expected);
                    return 2;
                }
            }
        }
    }
    return munmap(memory, 2 * page) != 0;
}
"""


def test_narrow_memory_execution(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    source = ""
    declarations = []
    entries = []
    for opcode in OPCODES:
        for bits in (8, 16):
            for left in (False, True):
                source += _source(opcode, bits, left)
                name = f"{opcode}{bits}_{int(left)}"
                declarations.append(
                    f"extern uint64_t {name}(uint64_t, void *, void *);"
                )
                entries.append(
                    f"{{{name}, {bits}, {OPCODES.index(opcode)}, {int(left)}}}"
                )
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        cg_function(x86_context(output, {}, check_regalloc=True), function, number)
    assembly = tmp_path / "narrow.s"
    assembly.write_text(output.getvalue(), encoding="utf-8")
    harness = tmp_path / "narrow.c"
    harness.write_text(
        _HARNESS.replace("DECLARATIONS", "\n".join(declarations)).replace(
            "ENTRIES", ",\n".join(entries)
        ),
        encoding="utf-8",
    )
    executable = tmp_path / "narrow"
    subprocess.run([cc, str(assembly), str(harness), "-o", str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
