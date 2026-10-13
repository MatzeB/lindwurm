"""Exercise real llc output so metadata and syntax gaps stay covered."""

from __future__ import annotations

import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from asm2mir import parse_assembly
from mir.print import print_function
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function
from x86.print import print_context

TEST_DIR = Path(__file__).parents[1]

# Keep the supported files explicit: a new unsupported input must not silently
# weaken the regression coverage for a previously supported one.
SUPPORTED_INPUTS = (
    "inputs/abs",
    "asm2mir/alloca",
    "asm2mir/cmp",
    "asm2mir/cse",
    "inputs/euclid",
    "asm2mir/gep",
    "asm2mir/i",
    "asm2mir/isel",
    "x86/address/isel_address",
    "x86/address/isel_gep",
    "x86/isel/isel_globals",
    "asm2mir/isel_load",
    "x86/isel/isel_sext",
    "x86/isel/isel_shift",
    "x86/isel/isel_store",
    "asm2mir/isel_trunc",
    "x86/isel/isel_zext",
    "llvm_parse/jump",
    "asm2mir/llvm.abs",
    "inputs/minimal",
    "x86/emit/minimal2",
    "llvm_parse/simple",
    "x86/emit/simple_sub",
    "x86/regalloc/spill",
    "x86/regalloc/spill_branch",
)


@pytest.fixture(scope="module")
def llvm_tools() -> tuple[str, str]:
    llc = shutil.which("llc")
    cc = shutil.which("cc")
    if llc is None or cc is None or platform.machine() != "x86_64":
        pytest.skip("requires llc, cc, and an x86-64 host")
    return llc, cc


def _import_and_emit(llc: str, filename: str, function_number: int = 0) -> str:
    assembly = subprocess.run(
        [llc, "-o", "-", str(TEST_DIR / (filename + ".ll"))],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    functions = parse_assembly(StringIO(assembly))
    assert functions
    dump = StringIO()
    for function in functions:
        print_function(print_context(dump), function)
    parsed = parse_mir_fragment(StringIO(dump.getvalue()))
    again = StringIO()
    output = StringIO()
    for index, function in enumerate(parsed, function_number):
        print_function(print_context(again), function)
        layout_blocks(function)
        x86_emit_function(output, function.name, function, function_number=index)
    assert again.getvalue() == dump.getvalue()
    return output.getvalue()


@pytest.mark.parametrize(
    "filename", SUPPORTED_INPUTS, ids=lambda filename: filename.rpartition("/")[2]
)
def test_corpus_roundtrip(
    filename: str, llvm_tools: tuple[str, str], tmp_path: Path
) -> None:
    llc, cc = llvm_tools
    output = tmp_path / "output.s"
    output.write_text(_import_and_emit(llc, filename), encoding="utf-8")
    # Assemble to an object: external symbols are deliberately unresolved,
    # since the function importer does not retain global data definitions.
    subprocess.run(
        [cc, "-c", str(output), "-o", str(tmp_path / "output.o")], check=True
    )


def test_newly_supported_code_executes(
    llvm_tools: tuple[str, str], tmp_path: Path
) -> None:
    llc, cc = llvm_tools
    assembly = "".join(
        _import_and_emit(llc, filename, index * 100)
        for index, filename in enumerate(
            ("inputs/abs", "llvm_parse/simple", "asm2mir/isel", "x86/isel/isel_globals")
        )
    )
    output = tmp_path / "output.s"
    output.write_text(
        assembly + '.section .note.GNU-stack,"",@progbits\n', encoding="utf-8"
    )
    harness = tmp_path / "main.c"
    harness.write_text(
        """
        #include <assert.h>
        #include <stdint.h>
        extern int _my_abs(int);
        extern int add_two(int, int);
        extern int add_imm(int);
        extern int sub_imm(int);
        extern int add_am(int, int *);
        extern int add_am_variant(int *, int);
        extern int *_get_local_ptr(void);
        extern int _get_local(int64_t);
        extern int *_get_ptr(void);
        int _g_var = 42;
        int _g_local = 43;
        short _g_array[12];
        int main(void) {
            int stored = 25;
            for (int value = -100; value <= 100; ++value) {
                assert(_my_abs(value) == (value < 0 ? -value : value));
                assert(add_two(value, 7) == value + 7);
                assert(add_imm(value) == value + 42);
                assert(sub_imm(value) == value - 13);
                assert(add_am(value, &stored) == value + stored);
                assert(add_am_variant(&stored, value) == value + stored);
            }
            assert(_get_local_ptr() == &_g_local);
            assert(_get_local(0) == 43);
            assert(_get_ptr() == &_g_var);
            return 0;
        }
    """,
        encoding="utf-8",
    )
    executable = tmp_path / "run"
    # llc's default small/static code model uses absolute 32-bit relocations.
    subprocess.run(
        [cc, "-no-pie", str(output), str(harness), "-o", str(executable)], check=True
    )
    subprocess.run([str(executable)], check=True)


def test_binarytrees_executes(llvm_tools: tuple[str, str], tmp_path: Path) -> None:
    llc, cc = llvm_tools
    output = tmp_path / "binarytrees.s"
    # The importer returns functions only; supply the fixture's format string.
    output.write_text(
        _import_and_emit(llc, "x86/emit/binarytrees")
        + '\n.section .rodata\n.L.str:\n.asciz "check: %ld\\n"\n'
        + '.section .note.GNU-stack,"",@progbits\n',
        encoding="utf-8",
    )
    executable = tmp_path / "binarytrees"
    subprocess.run([cc, "-no-pie", str(output), "-o", str(executable)], check=True)
    for args, expected in (
        (["3"], 0),
        (["4"], 31),
        (["6"], 158),
        (["8"], 669),
        ([], 10907),
    ):
        result = subprocess.run(
            [str(executable), *args], check=True, capture_output=True, text=True
        )
        assert result.stdout == f"check: {expected}\n"
