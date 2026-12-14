#!/usr/bin/env python3
"""Compare executed x86 inline-asm bindings against llc 23.1.

Run in the bench shell. Each case is reproducible by seed and index, and
only uses bits the IR and the assembly define. The same llc-built driver
calls both sets of functions with values chosen before either compilation.
Mixed-width ties also have a direct oracle to distinguish llc truncations.
Use --keep to save the generated IR and per-stage diagnostics.
"""

from __future__ import annotations

import argparse
import random
import shlex
import subprocess
import sys
import tempfile
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HEADER = 'target triple = "x86_64-unknown-linux-gnu"\n'
GPR = (
    "r",
    "q",
    "a",
    "b",
    "c",
    "S",
    "{al}",
    "{ax}",
    "{eax}",
    "{rax}",
    "{bx}",
    "{ecx}",
    "{si}",
    "{r8b}",
    "{r9w}",
    "{r10d}",
    "{r11}",
)
SUFFIX = {8: "b", 16: "w", 32: "l", 64: "q"}
MODIFIER = {**SUFFIX, 32: "k"}


@dataclass(slots=True, frozen=True)
class Case:
    index: int
    body: str
    first: int
    other: int
    expected: int | None = None


def operand(index: int, bits: int, explicit: bool) -> str:
    return f"${{{index}:{MODIFIER[bits]}}}" if explicit else f"${index}"


def convert_input(name: str, typ: str, bits: int) -> tuple[str, str]:
    """An LLVM definition of the input, and its typed asm argument."""
    if typ == "i64":
        return "", f"i64 %{name}"
    if typ == "ptr":
        return f"  %{name}.n = inttoptr i64 %{name} to ptr\n", f"ptr %{name}.n"
    if typ == "double":
        return f"  %{name}.n = bitcast i64 %{name} to double\n", f"double %{name}.n"
    code = f"  %{name}.low = trunc i64 %{name} to i{bits}\n"
    if typ == "float":
        code += f"  %{name}.n = bitcast i32 %{name}.low to float\n"
        return code, f"float %{name}.n"
    return code, f"{typ} %{name}.low"


def convert_output(typ: str, bits: int) -> str:
    if typ == "i64":
        return "  ret i64 %r\n"
    if typ == "ptr":
        return "  %wide = ptrtoint ptr %r to i64\n  ret i64 %wide\n"
    if typ == "double":
        return "  %wide = bitcast double %r to i64\n  ret i64 %wide\n"
    if typ == "float":
        return (
            "  %low = bitcast float %r to i32\n"
            "  %wide = zext i32 %low to i64\n  ret i64 %wide\n"
        )
    return f"  %wide = zext i{bits} %r to i64\n  ret i64 %wide\n"


def vector_body(index: int, rng: random.Random, lanes: int) -> str:
    """Round-trip the high lane, with either a named or class binding."""
    register = {2: "xmm", 4: "ymm", 8: "zmm"}[lanes]
    named = f"{{{register}{rng.randrange(2, 8)}}}"
    out, inp = (named, "x") if rng.getrandbits(1) else ("x", named)
    width = {2: "", 4: ' "target-cpu"="haswell"', 8: ' "target-cpu"="skylake-avx512"'}[
        lanes
    ]
    modifier = {2: "x", 4: "t", 8: "g"}[lanes]
    src, dst = (
        ("$1", "$0")
        if rng.getrandbits(1)
        else (f"${{1:{modifier}}}", f"${{0:{modifier}}}")
    )
    mnemonic = "movdqa" if lanes == 2 else "vmovdqa" if lanes == 4 else "vmovdqa64"
    typ = f"<{lanes} x i64>"
    return (
        f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b){width} {{\n"
        f"  %x = insertelement {typ} zeroinitializer, i64 %b, i32 0\n"
        f"  %y = insertelement {typ} %x, i64 %a, i32 {lanes - 1}\n"
        f'  %r = call {typ} asm "{mnemonic} {src}, {dst}", "={out},{inp}"({typ} %y)\n'
        f"  %wide = extractelement {typ} %r, i32 {lanes - 1}\n"
        "  ret i64 %wide\n}\n"
    )


def high_byte_body(index: int, rng: random.Random) -> str:
    if rng.getrandbits(1):
        asm = r'call i8 asm "movb $$181, $0", "={ah}"()'
        output = "  %wide = zext i8 %r to i64\n"
    else:
        asm = r'call i32 asm "movzbl ${1:h}, ${0:k}", "={eax},{bx}"(i64 %a)'
        output = "  %wide = zext i32 %r to i64\n"
    return (
        f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b) {{\n"
        f"  %r = {asm}\n{output}  ret i64 %wide\n}}\n"
    )


def mask_body(index: int, rng: random.Random) -> str:
    """Exercise named and class masks, including a fixed mask on AVX-512F."""
    bits = rng.choice((8, 16, 32, 64))
    cpu = "knl" if bits <= 16 and rng.getrandbits(1) else "skylake-avx512"
    typ = f"i{bits}"
    suffix = {8: "w", 16: "w", 32: "d", 64: "q"}[bits]
    out = rng.choice(("^Yk", "{k3}", "{k5}"))
    src = rng.choice(("^Yk", "{k1}", "{k2}"))
    first, argument = convert_input("a", typ, bits)
    if rng.getrandbits(1):
        extra, other = convert_input("b", typ, bits)
        first += extra
        template = f"kxor{suffix} $1, $2, $0"
        constraints = f"={out},{src},^Yk"
        argument = f"{argument}, {other}"
    else:
        template = f"knot{suffix} $1, $0"
        constraints = f"={out},0"
    return (
        f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b)"
        f' "target-cpu"="{cpu}" {{\n'
        f'{first}  %r = call {typ} asm "{template}", "{constraints}"({argument})\n'
        f"{convert_output(typ, bits)}}}\n"
    )


def mixed_case(index: int, rng: random.Random, first: int, other: int) -> Case:
    out = rng.choice(("r", "{cx}", "{r9w}"))
    early = "&" if rng.getrandbits(1) else ""
    if rng.getrandbits(1):
        bits = rng.choice((8, 16, 32))
        # The suffix of the second instruction only agrees with `$0` if that
        # has the width of the output.
        body = (
            f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b) {{\n"
            f'  %r = call i{bits} asm "shrq $$32, ${{1:q}}; '
            f'add{SUFFIX[bits]} $$0, $0", "={early}{out},0,~{{flags}}"(i64 %a)\n'
            f"  %wide = zext i{bits} %r to i64\n  ret i64 %wide\n}}\n"
        )
        return Case(index, body, first, other, (first >> 32) & ((1 << bits) - 1))
    body = (
        f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b) {{\n"
        "  %low = trunc i64 %a to i32\n"
        f'  %r = call i64 asm "incq $1", "={early}{out},0,~{{flags}}"(i32 %low)\n'
        "  ret i64 %r\n}\n"
    )
    return Case(index, body, first, other, (first & 0xFFFF_FFFF) + 1)


def make_case(seed: int, index: int, vector_lanes: int, masks: bool) -> Case:
    rng = random.Random(f"{seed}/{index}")  # noqa: S311
    first = rng.getrandbits(56) | 0xFE00_0000_0000_0041
    other = rng.getrandbits(56) | 0x9500_0000_0000_0023
    if masks and index % 7 == 0:
        return Case(index, mask_body(index, rng), first, other)
    if index % 17 == 0:
        return mixed_case(index, rng, first, other)
    if index % 13 == 0:
        return Case(index, high_byte_body(index, rng), first, other)
    if index % 11 == 0:
        lanes = rng.choice(tuple(n for n in (2, 4, 8) if n <= vector_lanes))
        return Case(index, vector_body(index, rng, lanes), first, other)
    bits = rng.choice((8, 16, 32, 64))
    typ = rng.choice(
        {32: ("i32", "float"), 64: ("i64", "ptr", "double")}.get(bits, (f"i{bits}",))
    )
    shape = rng.choice(("input", "output", "copy", "tie", "early", "shared"))
    explicit = rng.choice((False, True))
    dst, src = operand(0, bits, explicit), operand(1, bits, explicit)
    suffix = SUFFIX[bits]
    pool = tuple(name for name in GPR if name not in ("a", "b", "c", "S"))
    if typ.startswith("i") and bits > 8:
        pool = GPR
    out = rng.choice(pool)
    arguments = ""
    definitions = ""
    if shape == "output":
        immediate = 0x6D if bits == 8 else 0x6D71 if bits == 16 else 0x6D71C9F3
        mnemonic = "movabsq" if bits == 64 else f"mov{suffix}"
        if bits == 64:
            immediate |= 0x6530_0000_0000_0000
        template = f"{mnemonic} $${immediate}, {dst}"
        constraint = f"={out}"
    elif shape in ("input", "copy"):
        input_reg = rng.choice(pool)
        # A plain input must not be accidentally correct just because it
        # was already in the named ABI register at function entry.
        definitions, arguments = convert_input("a", typ, bits)
        template = f"mov{suffix} {src}, {dst}"
        constraint = f"={out if shape == 'copy' else 'r'},{input_reg}"
    elif shape == "tie":
        definitions, arguments = convert_input("a", typ, bits)
        template = f"inc{suffix} {src}"
        constraint = f"={out},0,~{{flags}}"
    else:
        # A write to operand 0 must precede the read of operand 2. In the
        # shared case both inputs are the *same* SSA value.
        definitions, arguments = convert_input("a", typ, bits)
        if shape == "shared":
            arguments = f"{arguments}, {arguments}"
        else:
            definition, argument = convert_input("b", typ, bits)
            definitions += definition
            arguments = f"{arguments}, {argument}"
        extra = operand(2, bits, explicit)
        template = f"inc{suffix} {dst}; add{suffix} {extra}, {dst}"
        constraint = f"=&{out},0,r,~{{flags}}"
    body = (
        f"define i64 @case{index}(i64 %a, i64 %unused, i64 %b) {{\n"
        f'{definitions}  %r = call {typ} asm sideeffect "{template}", '
        f'"{constraint}"({arguments})\n'
        f"{convert_output(typ, bits)}}}\n"
    )
    return Case(index, body, first, other)


def driver(cases: Sequence[Case]) -> str:
    parts = [
        HEADER,
        r'@fmt = private constant [9 x i8] c"%d %llx\0A\00"',
        "declare i32 @printf(ptr, ...)",
        *(f"declare i64 @case{case.index}(i64, i64, i64)" for case in cases),
        "define i32 @main() {",
    ]
    for case in cases:
        parts += [
            f"  %r{case.index} = call i64 @case{case.index}"
            f"(i64 {case.first}, i64 0, i64 {case.other})",
            f"  call i32 (ptr, ...) @printf"
            f"(ptr @fmt, i32 {case.index}, i64 %r{case.index})",
        ]
    return "\n".join((*parts, "  ret i32 0", "}\n"))


def run(command: Sequence[str | Path]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command,
        capture_output=True,
        text=True,
        errors="replace",
        timeout=120,
        check=False,
    )


def compile_cases(
    command: Sequence[str],
    cc: str,
    cases: Sequence[Case],
    path: Path,
) -> dict[int, Path]:
    name = f"{cases[0].index}-{cases[-1].index}"
    source = path / f"{name}.ll"
    source.write_text(HEADER + "".join(case.body for case in cases))
    assembly = source.with_suffix(".s")
    obj = source.with_suffix(".o")
    result = run((*command, source, "-o", assembly))
    if result.returncode == 0:
        result = run((cc, "-w", "-c", assembly, "-o", obj))
    if result.returncode == 0:
        return dict.fromkeys((case.index for case in cases), obj)
    source.with_suffix(".log").write_text(result.stderr)
    if len(cases) == 1:
        diagnostic = result.stderr.strip().rsplit("\n", 1)[-1]
        print(f"{path.name} case {cases[0].index}: {diagnostic}")
        return {}
    middle = len(cases) // 2
    return compile_cases(command, cc, cases[:middle], path) | compile_cases(
        command, cc, cases[middle:], path
    )


def execute(
    cases: Sequence[Case],
    objects: dict[int, Path],
    cc: str,
    harness: Path,
    exe: Path,
) -> dict[int, str]:
    # Objects may bundle several cases. Retain their original order.
    link = run(
        (
            cc,
            "-w",
            harness,
            *dict.fromkeys(objects[case.index] for case in cases),
            "-o",
            exe,
        )
    )
    if link.returncode:
        raise RuntimeError(link.stderr)
    result = run((exe,))
    exe.with_suffix(".out").write_text(result.stdout)
    if result.returncode:
        raise RuntimeError(f"{exe.name}: runtime exit {result.returncode}")
    return {
        int(index): value
        for index, value in (line.split() for line in result.stdout.splitlines())
    }


def compare(
    cases: Sequence[Case],
    path: Path,
    compiler: Sequence[str],
    llc: str,
    cc: str,
) -> int:
    controls = path / "llc"
    candidates = path / "candidate"
    controls.mkdir()
    candidates.mkdir()
    reference = (llc, "-O3", "-relocation-model=pic")
    llc_objs = compile_cases(reference, cc, cases, controls)
    our_objs = compile_cases(compiler, cc, cases, candidates)
    common = [
        case for case in cases if case.index in llc_objs and case.index in our_objs
    ]
    missing = len(llc_objs) - len(common)
    print(
        f"{len(common)} shared cases, {missing} candidate-only compile failures, "
        f"{len(cases) - len(llc_objs)} llc compile failures"
    )
    if not common:
        return 1
    ir, harness = path / "driver.ll", path / "driver.s"
    ir.write_text(driver(common))
    result = run((*reference, ir, "-o", harness))
    if result.returncode:
        raise RuntimeError(result.stderr)
    left = execute(common, llc_objs, cc, harness, path / "reference")
    right = execute(common, our_objs, cc, harness, path / "test")
    mismatches = 0
    reference_errors = 0
    for case in common:
        index = case.index
        reference_value = int(left[index], 16)
        candidate_value = int(right[index], 16)
        expected = reference_value if case.expected is None else case.expected
        if reference_value != expected:
            reference_errors += 1
            print(f"case {index}: llc {reference_value:x}, expected {expected:x}")
        if candidate_value != expected:
            mismatches += 1
            print(f"case {index}: candidate {candidate_value:x}, expected {expected:x}")
    print(f"{mismatches} result mismatches, {reference_errors} reference value errors")
    return int(bool(missing or mismatches))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--cases", type=int, default=96)
    parser.add_argument("--case", type=int, action="append")
    parser.add_argument("--keep", type=Path)
    parser.add_argument("--llc", default="llc")
    parser.add_argument("--cc", default="cc")
    parser.add_argument("--compiler", help="command accepting INPUT.ll -o OUTPUT.s")
    parser.add_argument("--vector-bits", type=int, choices=(128, 256, 512), default=128)
    parser.add_argument(
        "--masks", action="store_true", help="generate AVX-512 mask operands"
    )
    args = parser.parse_args()
    if args.vector_bits > 128 or args.masks:
        flags = Path("/proc/cpuinfo").read_text(encoding="ascii").split()
        feature = "avx2" if args.vector_bits == 256 else "avx512vl"
        if args.vector_bits > 128 and feature not in flags:
            parser.error(f"the host needs {feature} to execute those cases")
        if args.masks and "avx512bw" not in flags:
            parser.error("the host needs avx512bw to execute the mask cases")
    cases = [
        make_case(args.seed, index, args.vector_bits // 64, args.masks)
        for index in (args.case or list(range(args.cases)))
    ]
    if not cases:
        parser.error("need at least one case")
    compiler = (
        shlex.split(args.compiler)
        if args.compiler
        else [sys.executable, str(ROOT / "cg_test.py"), "--check-regalloc"]
    )
    if args.keep is not None:
        args.keep.mkdir(parents=True, exist_ok=True)
        return compare(cases, args.keep, compiler, args.llc, args.cc)
    with tempfile.TemporaryDirectory(prefix="asm-fuzz-") as directory:
        return compare(cases, Path(directory), compiler, args.llc, args.cc)


if __name__ == "__main__":
    sys.exit(main())
