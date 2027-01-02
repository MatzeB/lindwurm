"""AArch64 programs linked and run under QEMU by scripts/aarch64_run.py.

They need the flake's `aarch64` shell and skip elsewhere. The inputs are
compiled by llc for now; they stay below test/unit/, out of reach of the
tests that compile every module of test/ for x86.
"""

from __future__ import annotations

import importlib.util
import re
import subprocess
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
INPUTS = Path(__file__).resolve().parent / "aarch64_run"


def _load() -> ModuleType:
    path = ROOT / "scripts" / "aarch64_run.py"
    spec = importlib.util.spec_from_file_location("aarch64_run", path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


aarch64_run = _load()
TOOLS = aarch64_run.tools()
needs_tools = pytest.mark.skipif(
    TOOLS is None or TOOLS.llc is None,
    reason="needs the cross tools of `nix develop .#aarch64`",
)


@needs_tools
@pytest.mark.parametrize("dynamic", [False, True])
def test_leaf_function(tmp_path: Path, dynamic: bool) -> None:
    program = tmp_path / "leaf"
    inputs = [INPUTS / "leaf_check.ll", INPUTS / "leaf.ll"]
    aarch64_run.link(TOOLS, inputs, program, dynamic=dynamic)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_hello_world(tmp_path: Path) -> None:
    program = tmp_path / "hello"
    aarch64_run.link(TOOLS, [INPUTS / "hello.ll"], program)
    result = aarch64_run.run(TOOLS, program)
    assert (result.returncode, result.stdout) == (0, b"hello, aarch64 64\n")


def test_tools_absent(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("LINDWURM_AARCH64_LINUX_CC", raising=False)
    assert aarch64_run.tools() is None


@needs_tools
def test_frame_sharing(tmp_path: Path) -> None:
    """Our frames, allocas sharing by their lifetime regions and spill slots
    by their contents, give llc's results (checked with --check-regalloc)."""
    source = INPUTS / "frame_sharing.ll"
    ours = tmp_path / "frame_sharing.s"
    subprocess.run(
        [
            sys.executable,
            str(ROOT / "cg_test.py"),
            "--check-regalloc",
            str(source),
            "-o",
            str(ours),
        ],
        check=True,
    )
    text = source.read_text()
    reference = tmp_path / "frame_sharing_ref.ll"
    names = re.findall(r"^define i64 @(\w+)", text, re.MULTILINE)
    reference.write_text(re.sub(rf"@({'|'.join(names)})\(", r"@ref_\1(", text))
    program = tmp_path / "frame_sharing"
    inputs = [INPUTS / "frame_sharing_check.ll", ours, reference]
    aarch64_run.link(TOOLS, inputs, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


def _ours(source: Path, output: Path) -> Path:
    subprocess.run(
        [
            sys.executable,
            str(ROOT / "cg_test.py"),
            "--check-regalloc",
            str(source),
            "-o",
            str(output),
        ],
        check=True,
    )
    return output


@needs_tools
@pytest.mark.parametrize(
    ("callee", "caller"), [("ours", "llc"), ("llc", "ours"), ("ours", "ours")]
)
def test_results_in_memory(tmp_path: Path, callee: str, caller: str) -> None:
    """Results for which X0 through X7 do not suffice return through the
    pointer in X8, as llc passes them, from either side."""
    sources = {
        "callee": INPUTS / "results_in_memory.ll",
        "caller": INPUTS / "results_in_memory_check.ll",
    }
    inputs = [
        _ours(source, tmp_path / f"{role}.s") if which == "ours" else source
        for role, which, source in (
            ("callee", callee, sources["callee"]),
            ("caller", caller, sources["caller"]),
        )
    ]
    program = tmp_path / "results_in_memory"
    aarch64_run.link(TOOLS, inputs, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


def _against_llc(tmp_path: Path, stem: str) -> None:
    """Link `stem`.ll compiled by us, its copy compiled by llc with `ref_`
    before each name, and `stem`_check.ll, which compares the two."""
    source = INPUTS / f"{stem}.ll"
    ours = _ours(source, tmp_path / f"{stem}.s")
    text = source.read_text()
    names = re.findall(r"^define [^@]*@(\w+)\(", text, re.MULTILINE)
    reference = tmp_path / f"{stem}_ref.ll"
    reference.write_text(re.sub(rf"@({'|'.join(names)})\(", r"@ref_\1(", text))
    program = tmp_path / stem
    inputs = [INPUTS / f"{stem}_check.ll", ours, reference]
    aarch64_run.link(TOOLS, inputs, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_multiply_high(tmp_path: Path) -> None:
    """Products wider than a register, UMULH and SMULH, give llc's values
    for edge inputs; the checker calls each function and its llc copy."""
    _against_llc(tmp_path, "multiply_high")


@needs_tools
def test_with_overflow(tmp_path: Path) -> None:
    """`with.overflow` with its bit read by a branch, a select, a stored
    byte or the result, and of narrow widths, gives llc's values."""
    _against_llc(tmp_path, "with_overflow")


@needs_tools
def test_constant_stores(tmp_path: Path) -> None:
    """Merged neighbouring constant stores leave llc's bytes, with
    overlapping, aliasing and volatile stores and loads between them."""
    _against_llc(tmp_path, "constant_stores")


@needs_tools
def test_global_offsets(tmp_path: Path) -> None:
    """Addresses far into a global, built as ADRP and ADD of symbol+offset,
    off the global's address, or folded into a lone access, are llc's."""
    _against_llc(tmp_path, "global_offsets")


@needs_tools
def test_far_pairs(tmp_path: Path) -> None:
    """Neighbours beyond a pair's reach, paired off a nearer base, with
    accesses off the old base between them, leave llc's bytes."""
    _against_llc(tmp_path, "far_pairs")


@needs_tools
def test_boolean_chains(tmp_path: Path) -> None:
    """An AND or OR of compares with a boolean of another block, tested
    first by TST or, where it is 0 or 1, appended by CCMP #0, and a CCMP
    of a constant that tail duplication leaves, compute llc's results."""
    _against_llc(tmp_path, "boolean_chains")


@needs_tools
def test_boolean_selects(tmp_path: Path) -> None:
    """i1 selects with a constant arm on a boolean with any upper bits,
    AND, BIC, ORR or ORN of two registers, give llc's results as values
    and as branch conditions."""
    _against_llc(tmp_path, "boolean_selects")


@needs_tools
def test_all_bits_set(tmp_path: Path) -> None:
    """`(x & m) == m` and `!=` as BICS, also with a shifted x, beside a
    narrow compare and a shared AND, give llc's results."""
    _against_llc(tmp_path, "all_bits_set")


@needs_tools
def test_divisor_above_bound(tmp_path: Path) -> None:
    """Divisions and remainders by a constant above every dividend the bound
    admits, where the magic number of a bound below d - 1 was wrong or its
    shift too wide for a register, give the quotient 0 and the dividend."""
    _against_llc(tmp_path, "divisor_above_bound")


@needs_tools
def test_narrow_products(tmp_path: Path) -> None:
    """Products of doublewords whose factors fit 32 bits, SMULL and UMULL of
    their words, and factors one bit or one lane too wide give llc's
    values."""
    _against_llc(tmp_path, "narrow_products")


@needs_tools
def test_stride_shuffles(tmp_path: Path) -> None:
    """Fields of strides 2 to 4 taken out of loads and interleaved for
    stores, by UZP and ZIP trees and one-register tables, at every lane
    width, D and Q, with partial groups and poison lanes, give llc's
    values."""
    _against_llc(tmp_path, "stride_shuffles")


@needs_tools
def test_call_tails(tmp_path: Path) -> None:
    """Blocks in loops that end in the same call share that end, the
    arguments that differ set in front, with llc's results."""
    _against_llc(tmp_path, "call_tails")


@needs_tools
def test_tested_zeros(tmp_path: Path) -> None:
    """A zero move into the register a CBZ or CBNZ proved zero goes, only
    where the test covers the width written, with llc's results."""
    _against_llc(tmp_path, "tested_zeros")


@needs_tools
def test_narrow_division(tmp_path: Path) -> None:
    """Narrow divisions, remainders and non-wrapping arithmetic whose
    carriers stay zero-extended, beside wrapping ones, give llc's results."""
    _against_llc(tmp_path, "narrow_division")


@needs_tools
def test_switch_trees(tmp_path: Path) -> None:
    """Switch trees whose equality tests read the flags of the compare in
    front of them compute llc's results."""
    _against_llc(tmp_path, "switch_trees")


@needs_tools
def test_tail_return_ways(tmp_path: Path) -> None:
    """Calls whose returns are copied past lifetime ends and joins, or that
    return nothing, jump and compute llc's results."""
    _against_llc(tmp_path, "tail_return_ways")


@needs_tools
def test_jump_table_loop(tmp_path: Path) -> None:
    """A switch in a loop on a value the loop does not change sends every
    case where llc's does."""
    _against_llc(tmp_path, "jump_table_loop")


@needs_tools
def test_sibling_calls(tmp_path: Path) -> None:
    """Direct, indirect, duplicated-return and protected sibling calls,
    eight register arguments and a forwarded i1 give llc's values."""
    _against_llc(tmp_path, "sibling_calls")


@needs_tools
def test_tail_marker_frames(tmp_path: Path) -> None:
    """Calls marked `tail` jump from functions with fixed, dynamic and
    realigned allocas, also past a lifetime end, and the callee's frame
    covers the caller's; one that passes an alloca stays a call."""
    source = INPUTS / "tail_marker_frames.ll"
    ours = _ours(source, tmp_path / "tail_marker_frames.s")
    text = ours.read_text()
    assert text.count("\tb\tfill") == 4, text
    assert text.count("\tbl\tread_first") == 2, text
    program = tmp_path / "tail_marker_frames"
    aarch64_run.link(TOOLS, [INPUTS / "tail_marker_frames_check.ll", ours], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_dirty_results(tmp_path: Path) -> None:
    """Results declared zeroext or signext from callees that leave bits
    above 31 set, as AAPCS64 allows, read as whole X registers after
    forwarding through extensions, selects and block arguments, give
    llc's values."""
    _against_llc(tmp_path, "dirty_results")


@needs_tools
def test_jump_table_range(tmp_path: Path) -> None:
    """The entry of a jump table in a loop is loaded only below the range
    check: a value far beyond the table takes the default, not a fault."""
    _against_llc(tmp_path, "jump_table_range")


@needs_tools
def test_saturating(tmp_path: Path) -> None:
    """Signed saturating sums and differences, narrow ones promoted to 32
    bits and wide ones on the overflow flag, give llc's values."""
    _against_llc(tmp_path, "saturating")


@needs_tools
def test_wide_carry(tmp_path: Path) -> None:
    """i128 sums, differences, compares, a counted borrow and the overflow
    bits, on carry chains of ADDS and ADCS, SUBS and SBCS, give llc's
    values."""
    _against_llc(tmp_path, "wide_carry")


@needs_tools
def test_wide_bits(tmp_path: Path) -> None:
    """i128 division through the runtime helpers, counts, reversals,
    absolute values, saturation and funnel shifts give llc's values."""
    _against_llc(tmp_path, "wide_bits")


@needs_tools
def test_compare_shift(tmp_path: Path) -> None:
    """Three-way compares and saturating left shifts, up to i128, give
    llc's values."""
    _against_llc(tmp_path, "compare_shift")


@needs_tools
def test_inline_asm_vector(tmp_path: Path) -> None:
    """Inline assembly with w, x and named V register operands, ties, early
    clobbers, two results and integers moved to V registers gives llc's
    values."""
    _against_llc(tmp_path, "inline_asm_vector")


@needs_tools
def test_odd_truncations(tmp_path: Path) -> None:
    """Vectors truncated to lanes of odd widths and to i1, then extended,
    stored, added, compared, bitcast and selected on, give llc's values."""
    _against_llc(tmp_path, "odd_truncations")


@needs_tools
def test_zero_compares(tmp_path: Path) -> None:
    """Integer and float compares of vectors with zero on either side, with
    -0.0 for zero, give llc's masks."""
    _against_llc(tmp_path, "zero_compares")


@needs_tools
def test_narrow_loads(tmp_path: Path) -> None:
    """Loads of a word read only for its low byte or halfword, after stores
    of other widths to overlapping bytes, give llc's values and buffers."""
    _against_llc(tmp_path, "narrow_loads")


@needs_tools
@pytest.mark.parametrize("ours", ["callee", "caller", "both"])
def test_va_start(tmp_path: Path, ours: str) -> None:
    """Cross the Linux variadic boundary in both directions. The mixed
    integer and double call in the checker always comes from llc."""
    inputs = [INPUTS / "va_start_check.ll"]
    for role, name in (("caller", "va_start_caller"), ("callee", "va_start")):
        source = INPUTS / f"{name}.ll"
        if ours in (role, "both"):
            source = _ours(source, tmp_path / f"{name}.s")
        inputs.append(source)
    program = tmp_path / "va_start"
    aarch64_run.link(TOOLS, inputs, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
@pytest.mark.parametrize("level", ["-O0", "-O2"])
def test_setjmp(tmp_path: Path, level: str) -> None:
    """A second return through two jump buffers with an llc caller."""
    assert TOOLS.llc is not None
    caller = tmp_path / "caller.o"
    subprocess.run(
        [
            TOOLS.llc,
            *aarch64_run.LLC_OPTIONS,
            level,
            str(INPUTS / "setjmp_check.ll"),
            "-o",
            str(caller),
        ],
        check=True,
    )
    source = INPUTS / "setjmp.ll"
    program = tmp_path / "setjmp"
    aarch64_run.link(TOOLS, [caller, _ours(source, tmp_path / "setjmp.s")], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
@pytest.mark.parametrize("level", ["-O0", "-O2"])
def test_exceptions(tmp_path: Path, level: str) -> None:
    """Swap the throwing, cleanup and catching modules independently."""
    assert TOOLS.llc is not None
    sources = [INPUTS / f"eh_{part}.ll" for part in ("throw", "cleanup", "check")]
    ours = [_ours(s, tmp_path / s.with_suffix(".s").name) for s in sources]
    refs = []
    for source in sources:
        obj = tmp_path / source.with_suffix(".o").name
        subprocess.run(
            [
                TOOLS.llc,
                *aarch64_run.LLC_OPTIONS,
                level,
                "-relocation-model=pic",
                str(source),
                "-o",
                str(obj),
            ],
            check=True,
        )
        refs.append(obj)
    program = tmp_path / "eh"
    for inputs in (
        refs,
        *[[*refs[:i], obj, *refs[i + 1 :]] for i, obj in enumerate(ours)],
        ours,
    ):
        aarch64_run.link(TOOLS, inputs, program, cxx=True)
        result = aarch64_run.run(TOOLS, program)
        assert result.returncode == 0, (inputs, result.stdout, result.stderr)


@needs_tools
def test_dynamic_stack(tmp_path: Path) -> None:
    """Each loop iteration must reclaim its variable stack object."""
    _against_llc(tmp_path, "dynamic_stack")


@needs_tools
@pytest.mark.parametrize("dynamic", [False, True])
def test_tls(tmp_path: Path, dynamic: bool) -> None:
    """Exercise both linker relaxation and a shared object's TLS descriptors."""
    source = _ours(INPUTS / "tls.ll", tmp_path / "tls.s")
    program = tmp_path / "tls"
    if dynamic:
        library = tmp_path / "libtls.so"
        subprocess.run(
            [TOOLS.cc, "-shared", str(source), "-o", str(library)], check=True
        )
        source = library
    aarch64_run.link(TOOLS, [INPUTS / "tls_check.ll", source], program, dynamic=dynamic)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, (result.stdout, result.stderr)


@needs_tools
def test_inline_asm(tmp_path: Path) -> None:
    """Register and memory constraints, flag outputs, LR and a moving SP."""
    _against_llc(tmp_path, "inline_asm")


@needs_tools
def test_function_linkage(tmp_path: Path) -> None:
    """The two local definitions must stay distinct, the ODR copies may coalesce."""
    objects = [
        _ours(INPUTS / f"{stem}.ll", tmp_path / f"{stem}.s")
        for stem in ("linkage", "linkage_check")
    ]
    program = tmp_path / "linked"
    aarch64_run.link(TOOLS, objects, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_stack_guard(tmp_path: Path) -> None:
    """Use a writable guard and a test failure handler instead of libc's."""
    source = _ours(INPUTS / "guard.ll", tmp_path / "guard.s")
    source.write_text(
        source.read_text()
        .replace("__stack_chk_guard", "guard_word")
        .replace("__stack_chk_fail", "failure")
    )
    program = tmp_path / "guard"
    aarch64_run.link(TOOLS, [INPUTS / "guard_check.ll", source], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_frame_address(tmp_path: Path) -> None:
    """Read both frame records after a call has overwritten LR."""
    name = "frame_address"
    source = _ours(INPUTS / f"{name}.ll", tmp_path / f"{name}.s")
    program = tmp_path / name
    aarch64_run.link(TOOLS, [source], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_pattern(tmp_path: Path) -> None:
    """Fill zero or several elements with pointer and integer patterns."""
    source = _ours(INPUTS / "pattern.ll", tmp_path / "pattern.s")
    program = tmp_path / "pattern"
    aarch64_run.link(TOOLS, [source], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_fp_registers(tmp_path: Path) -> None:
    """Q8 must spill in full and the incoming D8 must survive its use."""
    output = tmp_path / "fp.s"
    subprocess.run(
        [
            sys.executable,
            str(ROOT / "cg_test.py"),
            "--start-before=aarch64.regalloc.aarch64_allocate_registers",
            "--asm=full",
            "--check-regalloc",
            "--verify-each",
            "--reparse-after=all",
            str(ROOT / "test/aarch64/fp_spills_asm.mi"),
            "-o",
            str(output),
        ],
        check=True,
    )
    program = tmp_path / "fp"
    aarch64_run.link(TOOLS, [output, INPUTS / "fp_registers_check.ll"], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_call_room_vectors(tmp_path: Path) -> None:
    """Vectors crossing a call in a loop go to memory, since the calls keep
    only the low halves of V8 to V15; the doubles beside them may stay
    there (checked with --check-regalloc)."""
    ours = tmp_path / "call_room_vectors.s"
    subprocess.run(
        [
            sys.executable,
            str(ROOT / "cg_test.py"),
            "--check-regalloc",
            str(INPUTS / "call_room_vectors.ll"),
            "-o",
            str(ours),
        ],
        check=True,
    )
    program = tmp_path / "call_room_vectors"
    aarch64_run.link(TOOLS, [ours, INPUTS / "call_room_vectors_check.ll"], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_bit_fields(tmp_path: Path) -> None:
    """Bit-field inserts, BFXIL and BFI, of fields whose width and lowest
    bit sit at the boundaries, in W and X, give llc's values."""
    _against_llc(tmp_path, "bit_fields")


@needs_tools
def test_shared_vector_forms(tmp_path: Path) -> None:
    """Vector scmp and ucmp, splices, the last active lane and arithmetic
    with overflow, by the rules x86 uses too, give llc's values."""
    _against_llc(tmp_path, "shared_vector_forms")


@needs_tools
def test_vector_bit_counts(tmp_path: Path) -> None:
    """Vector ctlz and cttz of 8- to 64-bit lanes give llc's counts."""
    _against_llc(tmp_path, "vector_bit_counts")


@needs_tools
def test_lone_lanes(tmp_path: Path) -> None:
    """Every integer reduction of one, three and five 64-bit lanes gives
    llc's values."""
    _against_llc(tmp_path, "lone_lanes")


@needs_tools
def test_long_minmax(tmp_path: Path) -> None:
    """Minimum and maximum reductions of two to four 64-bit lanes give
    llc's values."""
    _against_llc(tmp_path, "long_minmax")


@needs_tools
def test_get_rounding(tmp_path: Path) -> None:
    """llvm.get.rounding reads each mode fesetround sets, as llc's code."""
    _against_llc(tmp_path, "get_rounding")


@needs_tools
def test_population_counts(tmp_path: Path) -> None:
    """ctpop of i4 to i128 and of every vector shape through CNT, ADDV and
    UADDLP give llc's values."""
    _against_llc(tmp_path, "population_counts")


@needs_tools
def test_wide_masks(tmp_path: Path) -> None:
    """Masks of 20 to 64 lanes: any, all and parity of their lanes, their
    bits packed (also 33, 40, 48 and 63, padded to 64) and counted, give
    llc's values."""
    _against_llc(tmp_path, "wide_masks")


@needs_tools
def test_short_vector_bitcasts(tmp_path: Path) -> None:
    """Bitcasts between float and vectors split into lanes, `<2 x i16>` and
    `<4 x i8>`, built from integers, taken apart and loaded, give llc's
    values."""
    _against_llc(tmp_path, "short_vector_bitcasts")


@needs_tools
def test_float_pairs(tmp_path: Path) -> None:
    """`llvm.modf`, `llvm.frexp` and `llvm.sincos` of float and double, as
    calls of the C library with slots for the values it writes, give llc's
    values, infinities, NaN and subnormals included."""
    _against_llc(tmp_path, "float_pairs")


@needs_tools
def test_quad(tmp_path: Path) -> None:
    """fp128, Linux's long double, through the runtime library: arithmetic,
    compares, conversions, constants, memory, joins, calls with arguments
    on the stack and a pair in Q registers give llc's values."""
    _against_llc(tmp_path, "quad")


_LINUX_HEADER = (
    'target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"\n'
    'target triple = "aarch64-unknown-linux-gnu"\n'
)


def _retargeted(source: Path, output: Path, rename: tuple[str, str] = ("", "")) -> Path:
    """An x86 test module of plain integer code with AArch64 Linux's triple
    and data layout, names starting with `rename[0]` renamed to start with
    `rename[1]`."""
    lines = [
        line
        for line in source.read_text(encoding="utf-8").splitlines(keepends=True)
        if not line.startswith(("target triple", "target datalayout"))
    ]
    text = _LINUX_HEADER + "".join(lines)
    if rename[0]:
        text = text.replace(f"@{rename[0]}", f"@{rename[1]}")
    output.write_text(text, encoding="utf-8")
    return output


@needs_tools
@pytest.mark.parametrize(
    ("limbs", "abi"), [("ours", "ours"), ("ours", "llc"), ("llc", "ours")]
)
def test_wide_limbs(tmp_path: Path, limbs: str, abi: str) -> None:
    """Integers of 128 to 1000 bits, test/x86/arith/wide_limbs.ll with the
    calls it makes to wide_limbs_abi.ll, whose arguments and results take a
    word for each 64 bits begun, the first in an even register, the rest on
    into the stack: our code and llc's agree either way."""
    directory = ROOT / "test" / "x86" / "arith"
    modules = []
    for stem, side in (("wide_limbs", limbs), ("wide_limbs_abi", abi)):
        module = _retargeted(directory / f"{stem}.ll", tmp_path / f"{stem}.ll")
        modules.append(
            _ours(module, tmp_path / f"{stem}.s") if side == "ours" else module
        )
    check = _retargeted(directory / "wide_limbs_check.ll", tmp_path / "check.ll")
    program = tmp_path / "wide_limbs"
    aarch64_run.link(TOOLS, [check, *modules], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_odd_integers(tmp_path: Path) -> None:
    """Operations, stores and compares of integers of odd widths up to
    hundreds of bits, test/x86/arith/odd_integers.ll, give llc's values."""
    directory = ROOT / "test" / "x86" / "arith"
    module = _retargeted(directory / "odd_integers.ll", tmp_path / "odd.ll")
    oracle = _retargeted(
        directory / "odd_integers.ll", tmp_path / "oracle.ll", ("t_", "o_")
    )
    check = _retargeted(directory / "odd_integers_check.ll", tmp_path / "check.ll")
    program = tmp_path / "odd_integers"
    inputs = [check, _ours(module, tmp_path / "odd.s"), oracle]
    aarch64_run.link(TOOLS, inputs, program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_odd_bit_counts(tmp_path: Path) -> None:
    """Leading and trailing zero counts of i4, i13 and i97,
    test/x86/arith/odd_bit_counts.ll, zero inputs included."""
    directory = ROOT / "test" / "x86" / "arith"
    module = _retargeted(directory / "odd_bit_counts.ll", tmp_path / "counts.ll")
    check = _retargeted(directory / "odd_bit_counts_check.ll", tmp_path / "check.ll")
    program = tmp_path / "odd_bit_counts"
    aarch64_run.link(TOOLS, [check, _ours(module, tmp_path / "counts.s")], program)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_zero_call_used_regs(tmp_path: Path) -> None:
    """Functions of every "zero-call-used-regs" kind return in X0, X0 and
    X1, D0 and D1, Q0, through X8 and through sibling calls llc's values,
    whatever they zero before the exit."""
    _against_llc(tmp_path, "zero_call_used_regs")
