#!/usr/bin/env python3
"""Every integer instruction and intrinsic of LangRef at every width: what we
refuse, and whether what we take computes llc's values.

    python scripts/integer_sweep.py [--target aarch64|x86] [-j N]
        [--width W]... [--only SUBSTRING]... [--keep DIR] [--no-run]
        [--one-insn-per-tb]

One function per operation and width (i1, i8, i16, i32, i64, i128 and the
odd i33 by default): the binary operators, `icmp` with each predicate,
`select`, `freeze`, the casts between the widths, funnel shifts, saturating
and overflow arithmetic, min, max, abs, three-way compares, bit counting,
`bswap`, `bitreverse` and the fixed-point intrinsics; each of two operands
also with 0, 1, -1 or 2 as the second, as `add_i32_c1`. Each is compiled on
its own by cg_test.py, so a refusal names its function; the report lists
the refusals by message and the crashes.

The functions we compile are then linked with llc's code of the same
module, renamed, and a checker, also compiled by llc, that calls both with
a handful of edge inputs and names each call whose results differ. The
inputs keep clear of poison and undefined behavior, which either compiler
may resolve its own way: shift amounts below the width, no division by
zero or of the minimum by -1, no zero into a `ctlz` or `cttz` whose zero is
poison, small factors for the fixed-point operations that are undefined on
overflow. AArch64 programs run under QEMU inside the flake's `aarch64`
shell (scripts/aarch64_run.py), x86 ones natively.

The exit status is 0 when every compiled function gave llc's values, 1
otherwise; refusals alone do not count.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass, field
from functools import partial
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import aarch64_run  # noqa: E402

HEADERS = {
    "aarch64": (
        'target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32'
        '-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"\n'
        'target triple = "aarch64-unknown-linux-gnu"\n'
    ),
    "x86": (
        'target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64'
        '-i128:128-f80:128-n8:16:32:64-S128"\n'
        'target triple = "x86_64-unknown-linux-gnu"\n'
    ),
}
WIDTHS = (1, 8, 16, 32, 64, 128, 33)
BINARY = ("add", "sub", "mul", "and", "or", "xor")
DIVISIONS = ("udiv", "sdiv", "urem", "srem")
SHIFTS = ("shl", "lshr", "ashr")
PREDICATES = ("eq", "ne", "ugt", "uge", "ult", "ule", "sgt", "sge", "slt", "sle")
SATURATING = ("uadd.sat", "usub.sat", "sadd.sat", "ssub.sat")
SHIFT_SATURATING = ("ushl.sat", "sshl.sat")
OVERFLOW = tuple(f"{s}{op}.with.overflow" for op in ("add", "sub", "mul") for s in "us")
MINMAX = ("smin", "smax", "umin", "umax")
FIXED = ("smul.fix", "umul.fix", "smul.fix.sat", "umul.fix.sat")
FIXED_DIVISION = ("sdiv.fix", "udiv.fix", "sdiv.fix.sat", "udiv.fix.sat")
TIME_LIMIT = 300


@dataclass(slots=True)
class Function:
    """One function of the sweep: its name, its text, the types of its
    parameters and result, and the argument tuples the checker passes."""

    name: str
    text: str
    parameters: tuple[str, ...]
    result: str
    inputs: list[tuple[int, ...]] = field(default_factory=list)
    declarations: tuple[str, ...] = ()


def _type(width: int) -> str:
    return f"i{width}"


def _signed(value: int, width: int) -> int:
    value &= (1 << width) - 1
    return value - (1 << width) if value >> (width - 1) else value


def edge_values(width: int) -> list[int]:
    """Zero, one, all ones, the minimum and maximum, alternating bits and
    two, as signed values of `width`, each once."""
    mask = (1 << width) - 1
    raw = (
        0,
        1,
        mask,
        1 << (width - 1),
        mask >> 1,
        0xAAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA,
        2,
    )
    values: list[int] = []
    for value in raw:
        signed = _signed(value, width)
        if signed not in values:
            values.append(signed)
    return values


def _pairs(width: int) -> list[tuple[int, int]]:
    values = edge_values(width)
    return [(a, b) for a in values for b in values]


def _amounts(width: int) -> list[int]:
    """Shift amounts below the width."""
    return sorted({0, 1, width // 2, width - 1} & set(range(width)))


def _division_pairs(width: int, *, signed: bool) -> list[tuple[int, int]]:
    minimum = _signed(1 << (width - 1), width)
    pairs = []
    for a, b in _pairs(width):
        if b == 0 or (signed and a == minimum and b == -1 and width > 1):
            continue
        if signed and width == 1 and b == -1 and a == -1:
            # i1: -1 / -1 overflows as the minimum divided by -1 does.
            continue
        pairs.append((a, b))
    return pairs


def _intrinsic(name: str, typ: str, result: str | None = None) -> str:
    suffix = f"{result}.{typ}" if result is not None else typ
    return f"llvm.{name}.{suffix}"


def _make(
    name: str,
    parameters: tuple[str, ...],
    result: str,
    body: str,
    inputs: Sequence[tuple[int, ...]],
    declarations: tuple[str, ...] = (),
) -> Function:
    arguments = ", ".join(f"{t} %a{k}" for k, t in enumerate(parameters))
    text = f"define {result} @{name}({arguments}) {{\n{body}}}\n"
    return Function(name, text, parameters, result, list(inputs), declarations)


def _binary_function(op: str, width: int, inputs: list[tuple[int, ...]]) -> Function:
    typ = _type(width)
    return _make(
        f"{op}_{typ}",
        (typ, typ),
        typ,
        f"  %r = {op} {typ} %a0, %a1\n  ret {typ} %r\n",
        inputs,
    )


def _call_function(
    stem: str,
    callee: str,
    parameters: tuple[str, ...],
    result: str,
    extra: str,
    inputs: Sequence[tuple[int, ...]],
) -> Function:
    """A function that calls the intrinsic `callee` on its parameters and
    the constant arguments `extra`."""
    arguments = ", ".join(f"{t} %a{k}" for k, t in enumerate(parameters)) + extra
    declared = ", ".join(parameters) + re.sub(r" -?\d+|true|false", "", extra)
    declaration = f"declare {result} @{callee}({declared})"
    return _make(
        stem,
        parameters,
        result,
        f"  %r = call {result} @{callee}({arguments})\n  ret {result} %r\n",
        inputs,
        (declaration,),
    )


def functions(widths: tuple[int, ...]) -> list[Function]:
    """The sweep's functions for `widths`."""
    result: list[Function] = []
    for width in widths:
        typ = _type(width)
        pairs: list[tuple[int, ...]] = list(_pairs(width))
        singles: list[tuple[int, ...]] = [(v,) for v in edge_values(width)]
        shifts: list[tuple[int, ...]] = [
            (a, s) for a in edge_values(width) for s in _amounts(width)
        ]
        result.extend(_binary_function(op, width, pairs) for op in BINARY)
        for op in DIVISIONS:
            signed = op.startswith("s")
            division: list[tuple[int, ...]] = list(
                _division_pairs(width, signed=signed)
            )
            result.append(_binary_function(op, width, division))
        result.extend(_binary_function(op, width, shifts) for op in SHIFTS)
        for predicate in PREDICATES:
            result.append(
                _make(
                    f"icmp_{predicate}_{typ}",
                    (typ, typ),
                    "i1",
                    f"  %r = icmp {predicate} {typ} %a0, %a1\n  ret i1 %r\n",
                    pairs,
                )
            )
        result.append(
            _make(
                f"select_{typ}",
                ("i1", typ, typ),
                typ,
                f"  %r = select i1 %a0, {typ} %a1, {typ} %a2\n  ret {typ} %r\n",
                [(c, a, b) for c in (0, -1) for a, b in _pairs(width)[:12]],
            )
        )
        result.append(
            _make(
                f"freeze_{typ}",
                (typ,),
                typ,
                f"  %r = freeze {typ} %a0\n  ret {typ} %r\n",
                singles,
            )
        )
        for other in widths:
            if other == width:
                continue
            target = _type(other)
            casts = ("zext", "sext") if other > width else ("trunc",)
            result.extend(
                _make(
                    f"{cast}_{typ}_{target}",
                    (typ,),
                    target,
                    f"  %r = {cast} {typ} %a0 to {target}\n  ret {target} %r\n",
                    singles,
                )
                for cast in casts
            )
        for name in ("fshl", "fshr"):
            triples: list[tuple[int, ...]] = [
                (a, b, s)
                for a, b in _pairs(width)[:16]
                for s in (0, 1, width - 1, width, 2 * width + 1)
            ]
            result.append(
                _call_function(
                    f"{name}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ, typ),
                    typ,
                    "",
                    triples,
                )
            )
        for name in (*SATURATING, *MINMAX):
            result.append(
                _call_function(
                    f"{name.replace('.', '_')}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ),
                    typ,
                    "",
                    pairs,
                )
            )
        for name in SHIFT_SATURATING:
            result.append(
                _call_function(
                    f"{name.replace('.', '_')}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ),
                    typ,
                    "",
                    shifts,
                )
            )
        for name in OVERFLOW:
            result.append(
                _call_function(
                    f"{name.replace('.', '_')}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ),
                    f"{{ {typ}, i1 }}",
                    "",
                    pairs,
                )
            )
        for name in ("scmp", "ucmp"):
            result.append(
                _call_function(
                    f"{name}_{typ}",
                    _intrinsic(name, typ, "i8"),
                    (typ, typ),
                    "i8",
                    "",
                    pairs,
                )
            )
        minimum = _signed(1 << (width - 1), width)
        for poison in (False, True):
            flag = "true" if poison else "false"
            tail = "_poison" if poison else ""
            result.append(
                _call_function(
                    f"abs{tail}_{typ}",
                    _intrinsic("abs", typ),
                    (typ,),
                    typ,
                    f", i1 {flag}",
                    [v for v in singles if not poison or v[0] != minimum],
                )
            )
            for name in ("ctlz", "cttz"):
                result.append(
                    _call_function(
                        f"{name}{tail}_{typ}",
                        _intrinsic(name, typ),
                        (typ,),
                        typ,
                        f", i1 {flag}",
                        [v for v in singles if not poison or v[0] != 0],
                    )
                )
        unary = ["ctpop", "bitreverse"] + (["bswap"] if width % 16 == 0 else [])
        for name in unary:
            result.append(
                _call_function(
                    f"{name}_{typ}",
                    _intrinsic(name, typ),
                    (typ,),
                    typ,
                    "",
                    singles,
                )
            )
        scale = width // 2
        small: list[tuple[int, ...]] = [(a, b) for a in (0, 1, 2) for b in (0, 1, 2)]
        for name in FIXED:
            saturating = name.endswith(".sat")
            inputs = pairs if saturating else small
            if width < 4:
                inputs = [(0, 0)]
            result.append(
                _call_function(
                    f"{name.replace('.', '_')}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ),
                    typ,
                    f", i32 {scale}",
                    inputs,
                )
            )
        for name in FIXED_DIVISION:
            inputs = [(a, b) for a in (0, 1, 2) for b in (1, 2)]
            if width < 4:
                inputs = [(0, 1)]
            result.append(
                _call_function(
                    f"{name.replace('.', '_')}_{typ}",
                    _intrinsic(name, typ),
                    (typ, typ),
                    typ,
                    f", i32 {scale if width >= 4 else 0}",
                    inputs,
                )
            )
    return result + [c for f in result for c in _constant_variants(f)]


# The constants a second operand takes besides a variable, and their tags.
CONSTANTS = ((0, "0"), (1, "1"), (-1, "m1"), (2, "2"))


def _constant_variants(function: Function) -> list[Function]:
    """`function` of two operands of one type with each of CONSTANTS as its
    second, as `add_i32_c1`: its inputs are those of the variable form
    whose second value is that constant, so the limits that keep them clear
    of poison and undefined behavior carry over; a constant none of them
    takes gives no function."""
    parameters = function.parameters
    if len(parameters) != 2 or parameters[0] != parameters[1]:
        return []
    variants: list[Function] = []
    for value, tag in CONSTANTS:
        inputs: list[tuple[int, ...]] = sorted(
            {(a,) for a, b, *_ in function.inputs if b == value}
        )
        if not inputs:
            continue
        name = f"{function.name}_c{tag}"
        text = function.text.replace(f"@{function.name}(", f"@{name}(", 1)
        text = text.replace(
            f"{parameters[0]} %a0, {parameters[1]} %a1)", f"{parameters[0]} %a0)", 1
        )
        text = text.replace("%a1", str(value))
        variants.append(
            Function(
                name,
                text,
                parameters[:1],
                function.result,
                inputs,
                function.declarations,
            )
        )
    return variants


def module(header: str, members: list[Function], prefix: str = "") -> str:
    """The functions `members`, renamed with `prefix`, in one module."""
    declarations = dict.fromkeys(d for f in members for d in f.declarations)
    texts = [f.text.replace(f"@{f.name}(", f"@{prefix}{f.name}(", 1) for f in members]
    return header + "\n".join([*declarations, "", *texts])


def _literal(value: int, typ: str) -> str:
    if typ == "i1":
        return "true" if value & 1 else "false"
    return str(value)


def checker(header: str, members: list[Function]) -> str:
    """A `main` that calls each function and its `ref_` copy with each of
    its inputs and prints the name and input number of every difference;
    it returns the number of differences, at most 255."""
    lines = [header, "declare i32 @puts(ptr)"]
    body: list[str] = ["define i32 @main() {", "entry:", "  br label %c0"]
    names: list[str] = []
    count = 0
    for f in members:
        arguments = ", ".join(f.parameters)
        lines.append(f"declare {f.result} @{f.name}({arguments})")
        lines.append(f"declare {f.result} @ref_{f.name}({arguments})")
        for number, values in enumerate(f.inputs):
            label = f"{f.name} #{number}"
            names.append(label)
            passed = ", ".join(
                f"{t} {_literal(v, t)}"
                for t, v in zip(f.parameters, values, strict=True)
            )
            k = count
            body.append(f"c{k}:")
            body.append(f"  %o{k} = call {f.result} @{f.name}({passed})")
            body.append(f"  %r{k} = call {f.result} @ref_{f.name}({passed})")
            if f.result.startswith("{"):
                value = f.result.strip("{} ").split(",")[0]
                for part, typ in ((0, value), (1, "i1")):
                    body.append(
                        f"  %o{k}.{part} = extractvalue {f.result} %o{k}, {part}"
                    )
                    body.append(
                        f"  %r{k}.{part} = extractvalue {f.result} %r{k}, {part}"
                    )
                    body.append(
                        f"  %e{k}.{part} = icmp eq {typ} %o{k}.{part}, %r{k}.{part}"
                    )
                body.append(f"  %e{k} = and i1 %e{k}.0, %e{k}.1")
            else:
                body.append(f"  %e{k} = icmp eq {f.result} %o{k}, %r{k}")
            body.append(f"  br i1 %e{k}, label %c{k + 1}, label %f{k}")
            body.append(f"f{k}:")
            body.append(f"  call i32 @puts(ptr @n{k})")
            body.append(f"  %b{k} = load i32, ptr @bad")
            body.append(f"  %b{k}.1 = add i32 %b{k}, 1")
            body.append(f"  store i32 %b{k}.1, ptr @bad")
            body.append(f"  br label %c{k + 1}")
            count += 1
    body.append(f"c{count}:")
    body.append("  %total = load i32, ptr @bad")
    body.append("  %capped = call i32 @llvm.umin.i32(i32 %total, i32 255)")
    body.append("  ret i32 %capped")
    body.append("}")
    lines.append("declare i32 @llvm.umin.i32(i32, i32)")
    lines.append("@bad = internal global i32 0")
    for k, label in enumerate(names):
        data = label.encode() + b"\0"
        escaped = "".join(
            chr(c) if 32 <= c < 127 and c not in (34, 92) else f"\\{c:02X}"
            for c in data
        )
        lines.append(f'@n{k} = private constant [{len(data)} x i8] c"{escaped}"')
    return "\n".join(lines + body) + "\n"


@dataclass(slots=True)
class Compiled:
    function: Function
    status: str  # "ok", "refused" or "crashed"
    message: str = ""


def _error_line(stderr: str) -> str:
    lines = [line for line in stderr.splitlines() if line.strip()]
    for line in reversed(lines):
        if line.startswith("error:") or "Error" in line or "error" in line:
            return line.strip()
    return lines[-1].strip() if lines else ""


def compile_one(header: str, function: Function, *, directory: Path) -> Compiled:
    source = directory / f"{function.name}.ll"
    source.write_text(module(header, [function]))
    try:
        run = subprocess.run(
            [
                sys.executable,
                str(ROOT / "cg_test.py"),
                "--check-regalloc",
                str(source),
                "-o",
                str(directory / f"{function.name}.s"),
            ],
            capture_output=True,
            text=True,
            timeout=TIME_LIMIT,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return Compiled(function, "crashed", "time limit")
    if run.returncode == 0:
        return Compiled(function, "ok")
    message = _error_line(run.stderr)
    crashed = "Traceback" in run.stderr
    # The message without the function's name, so that equal ones group.
    message = re.sub(rf"@{re.escape(function.name)}: ", "", message)
    return Compiled(function, "crashed" if crashed else "refused", message)


def _width_of(name: str) -> int:
    match = re.search(r"_i(\d+)(?:_i\d+)?(?:_c\w+)?$", name)
    return int(match.group(1)) if match else 0


def run_values(
    target: str,
    header: str,
    members: list[Function],
    directory: Path,
    *,
    one_insn_per_tb: bool = False,
) -> tuple[int, str]:
    """Link our assembly of `members` with llc's and the checker, run it, and
    return its exit status and output."""
    (directory / "check.ll").write_text(checker(header, members))
    (directory / "reference.ll").write_text(module(header, members, "ref_"))
    assembly = [directory / f"{f.name}.s" for f in members]
    program = directory / "sweep"
    if target == "aarch64":
        tools = aarch64_run.tools()
        if tools is None:
            raise SystemExit("integer_sweep: AArch64 needs `nix develop .#aarch64`")
        aarch64_run.link(
            tools,
            [directory / "check.ll", directory / "reference.ll", *assembly],
            program,
        )
        result = aarch64_run.run(tools, program, one_insn_per_tb=one_insn_per_tb)
        return result.returncode, result.stdout.decode()
    llc, cc = shutil.which("llc"), shutil.which("cc")
    if llc is None or cc is None:
        raise SystemExit("integer_sweep: needs llc and cc on the path")
    objects = []
    for name in ("check", "reference"):
        out = directory / f"{name}.llc.s"
        subprocess.run(
            [
                llc,
                "-O2",
                "-relocation-model=pic",
                str(directory / f"{name}.ll"),
                "-o",
                str(out),
            ],
            check=True,
        )
        objects.append(str(out))
    subprocess.run(
        [cc, "-w", *objects, *map(str, assembly), "-o", str(program)], check=True
    )
    done = subprocess.run(
        [str(program)], capture_output=True, timeout=TIME_LIMIT, check=False
    )
    return done.returncode, done.stdout.decode()


def report(compiled: list[Compiled]) -> str:
    """The refusals grouped by message, the functions of each, and the
    crashes."""
    lines: list[str] = []
    for status in ("refused", "crashed"):
        groups: dict[str, list[str]] = defaultdict(list)
        for c in compiled:
            if c.status == status:
                # One group for a message at every width.
                groups[re.sub(r"\bi\d+\b", "iN", c.message)].append(c.function.name)
        total = sum(len(v) for v in groups.values())
        lines.append(f"{status}: {total}")
        for message, names in sorted(
            groups.items(), key=lambda kv: (-len(kv[1]), kv[0])
        ):
            lines.append(f"  {len(names):4} {message}")
            lines.append(
                f"       {' '.join(sorted(names, key=lambda n: (_width_of(n), n)))}"
            )
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--target", choices=sorted(HEADERS), default="aarch64")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    parser.add_argument(
        "--width", type=int, action="append", help="instead of the defaults"
    )
    parser.add_argument(
        "--only", action="append", default=[], help="functions whose name has it"
    )
    parser.add_argument("--keep", type=Path, help="write the modules and assembly here")
    parser.add_argument("--no-run", action="store_true", help="only list the refusals")
    parser.add_argument(
        "--one-insn-per-tb",
        action="store_true",
        help="QEMU translates one instruction at a time (scripts/aarch64_run.py)",
    )
    args = parser.parse_args(argv)
    header = HEADERS[args.target]
    members = functions(tuple(args.width) if args.width else WIDTHS)
    if args.only:
        members = [f for f in members if any(s in f.name for s in args.only)]
    with tempfile.TemporaryDirectory(prefix="integer_sweep_") as temporary:
        directory = args.keep or Path(temporary)
        directory.mkdir(parents=True, exist_ok=True)
        with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
            compiled = list(
                pool.map(partial(compile_one, header, directory=directory), members)
            )
        taken = [c.function for c in compiled if c.status == "ok"]
        print(f"functions: {len(members)}, compiled: {len(taken)}")
        print(report(compiled))
        if args.no_run or not taken:
            return 0
        status, output = run_values(
            args.target,
            header,
            taken,
            directory,
            one_insn_per_tb=args.one_insn_per_tb,
        )
        calls = sum(len(f.inputs) for f in taken)
        print(f"calls compared: {calls}, differences: {status}")
        if output:
            print(output, end="")
        return 0 if status == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
