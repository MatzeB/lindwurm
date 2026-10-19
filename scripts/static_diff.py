#!/usr/bin/env python3
"""Static A/B comparison of x86 assembly, function by function.

Counts the instructions, `(%rsp)` accesses and `jmp`s of every function in
the assembly of two or more configurations and ranks the functions by how
much the second configuration (B) differs from the first (A), with an
opcode histogram delta and, given an llc configuration, each function's
distance from llc. Two sources of assembly:

    static_diff.py run RUN_DIR [--a CONFIG] [--b CONFIG] [--llc CONFIG] [PROGRAM...]

reads a `scripts/bench.py` run directory (`work/run-*` under its state),
which holds `CONFIG/PROGRAM/*.s` for every configuration it built;

    static_diff.py compile -c A=CHECKOUT -c B=CHECKOUT [--llc] [--out DIR] FILE.ll...

compiles LLVM IR files, or directories of them, with each checkout's
`cg_test.py` (and `llc -O2 -relocation-model=pic` with `--llc`) and
compares the results. A checkout needs its generated tables
(`make generated`); pinned ones are `git worktree add --detach` copies.

The counting is the same as `bench.py`'s static summary: a line starting
with a tab whose first character is not `.` or `#` is an instruction. A
function runs from its label, a symbol `.type`d `@function`, to the next
one; a symbol defined twice in one program (a static function of two
units) is counted under `unit.s:name`. doc/bench.md, "Static A/B
comparison", has the workflow.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from collections.abc import Callable, Iterable, Sequence
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from functools import partial
from pathlib import Path


@dataclass(slots=True)
class FunctionStats:
    insts: int = 0
    rsp: int = 0
    jmp: int = 0
    opcodes: Counter[str] = field(default_factory=Counter)

    def add(self, other: FunctionStats) -> None:
        self.insts += other.insts
        self.rsp += other.rsp
        self.jmp += other.jmp
        self.opcodes.update(other.opcodes)


def _function_symbols(lines: Sequence[str]) -> set[str]:
    symbols: set[str] = set()
    for line in lines:
        stripped = line.strip()
        if stripped.startswith(".type") and "@function" in stripped:
            name = stripped.split(None, 1)[1].split(",", 1)[0].strip()
            symbols.add(name)
    return symbols


def function_stats(text: str) -> dict[str, FunctionStats]:
    """The statistics of each function of one assembly file. Instructions
    outside any function, such as in a data section, are not counted."""
    lines = text.splitlines()
    functions = _function_symbols(lines)
    stats: dict[str, FunctionStats] = {}
    current: FunctionStats | None = None
    for line in lines:
        if not line or line[0] in " \t":
            if current is None or not line.startswith("\t"):
                continue
            stripped = line.strip()
            if not stripped or stripped[0] in ".#":
                continue
            opcode = stripped.split(None, 1)[0]
            current.insts += 1
            current.rsp += "(%rsp)" in stripped
            current.jmp += opcode == "jmp"
            current.opcodes[opcode] += 1
            continue
        label = line.split(":", 1)[0] if ":" in line else None
        if label is not None and label.strip('"') in functions:
            current = stats.setdefault(label.strip('"'), FunctionStats())
        elif label is not None and line.startswith(".Lfunc_end"):
            current = None
    return stats


def program_stats(asms: Iterable[Path]) -> dict[str, FunctionStats]:
    """The functions of all assembly files of one program."""
    merged: dict[str, FunctionStats] = {}
    per_file = [
        (asm, function_stats(asm.read_text(encoding="utf-8", errors="replace")))
        for asm in sorted(asms)
    ]
    seen: Counter[str] = Counter(name for _, stats in per_file for name in stats)
    duplicates = {name for name, count in seen.items() if count > 1}
    for asm, stats in per_file:
        for name, function in stats.items():
            key = f"{asm.name}:{name}" if name in duplicates else name
            merged.setdefault(key, FunctionStats()).add(function)
    return merged


# Program name -> function name -> statistics, for one configuration.
type ConfigStats = dict[str, dict[str, FunctionStats]]


def run_directory(run: Path, config: str, programs: Sequence[str]) -> ConfigStats:
    """A bench.py run's assembly of `config`, by program directory name."""
    root = run / config
    if not root.is_dir():
        raise SystemExit(f"{run}: no configuration {config!r}")
    result: ConfigStats = {}
    for directory in sorted(p for p in root.iterdir() if p.is_dir()):
        if programs and not any(name in directory.name for name in programs):
            continue
        asms = list(directory.glob("*.s"))
        if asms:
            result[directory.name] = program_stats(asms)
    return result


def _ir_files(paths: Sequence[str]) -> list[Path]:
    files: list[Path] = []
    for item in paths:
        if item.startswith("@"):
            files.extend(_ir_files(Path(item[1:]).read_text(encoding="utf-8").split()))
            continue
        path = Path(item)
        files.extend(sorted(path.rglob("*.ll")) if path.is_dir() else [path])
    return files


def _output_name(file: Path, files: Sequence[Path]) -> str:
    """A name for `file`'s assembly that stays unique among `files`."""
    clashes = [f for f in files if f.name == file.name]
    if len(clashes) == 1:
        return file.stem
    return "_".join(file.with_suffix("").parts[-2:])


def _compile_one(timeout: int, task: tuple[str, str, Path, list[str]]) -> str | None:
    """Run one compilation of `compile_files()`; why it failed, or None."""
    _, _, output, command = task
    output.parent.mkdir(parents=True, exist_ok=True)
    try:
        result = subprocess.run(
            command, capture_output=True, text=True, timeout=timeout, check=False
        )
    except subprocess.TimeoutExpired:
        return f"timeout after {timeout}s"
    if result.returncode != 0:
        lines = (result.stderr or result.stdout).strip().splitlines()
        return lines[-1][:200] if lines else f"exit {result.returncode}"
    return None


def compile_files(
    configs: Sequence[tuple[str, Path | None]],
    files: Sequence[Path],
    out: Path,
    jobs: int,
    timeout: int,
) -> tuple[dict[str, ConfigStats], list[str]]:
    """Compile each IR file with each configuration (a checkout, or None for
    llc) into `out/CONFIG/NAME.s`; the statistics by configuration, each IR
    file a program, and the failures."""
    llc = os.environ.get("LLC") or shutil.which("llc") or "llc"
    tasks: list[tuple[str, str, Path, list[str]]] = []
    for label, checkout in configs:
        for file in files:
            name = _output_name(file, files)
            output = out / label / f"{name}.s"
            if checkout is None:
                command = [
                    llc,
                    "-O2",
                    "-relocation-model=pic",
                    str(file),
                    "-o",
                    str(output),
                ]
            else:
                command = [
                    sys.executable,
                    str(checkout / "cg_test.py"),
                    str(file.resolve()),
                    "-o",
                    str(output),
                ]
            tasks.append((label, name, output, command))
    failures: list[str] = []
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        errors = list(pool.map(partial(_compile_one, timeout), tasks))
    result: dict[str, ConfigStats] = {label: {} for label, _ in configs}
    for (label, name, output, _), error in zip(tasks, errors, strict=True):
        if error is not None:
            failures.append(f"{label}: {name}: {error}")
            continue
        result[label][name] = program_stats([output])
    return result, failures


# ------------------------------------------------------------------ report


def _flatten(stats: ConfigStats, programs: set[str]) -> dict[str, FunctionStats]:
    """Functions keyed by `program/function` where several programs are
    compared, by function name for one."""
    flat: dict[str, FunctionStats] = {}
    for program, functions in stats.items():
        if program not in programs:
            continue
        for name, function in functions.items():
            key = name if len(programs) == 1 else f"{program}/{name}"
            flat[key] = function
    return flat


def _total(functions: Iterable[FunctionStats]) -> FunctionStats:
    total = FunctionStats()
    for function in functions:
        total.add(function)
    return total


def _ratio(new: int, old: int) -> str:
    return f"{new / old:.3f}" if old else "-"


def report(
    a_label: str,
    a: ConfigStats,
    b_label: str,
    b: ConfigStats,
    llc: ConfigStats | None = None,
    *,
    top: int = 20,
    opcodes: int = 15,
    write: Callable[[str], object] = print,
) -> None:
    """Print the totals, the functions B changes most, and the opcode delta."""
    programs = set(a) & set(b)
    missing = sorted((set(a) | set(b)) - programs)
    if missing:
        write(f"only in one configuration: {', '.join(missing)}")
    fa, fb = _flatten(a, programs), _flatten(b, programs)
    fl = _flatten(llc, programs) if llc is not None else {}
    ta, tb = _total(fa.values()), _total(fb.values())
    write(f"{len(programs)} programs, {len(fa)} / {len(fb)} functions")
    header = f"{'':12} {'insts':>10} {'(%rsp)':>9} {'jmp':>8}"
    write(header)
    rows = [(a_label, ta), (b_label, tb)]
    if llc is not None:
        rows.append(("llc", _total(fl.values())))
    for label, total in rows:
        write(f"{label[:12]:12} {total.insts:10} {total.rsp:9} {total.jmp:8}")
    write(
        f"{'B/A':12} {_ratio(tb.insts, ta.insts):>10} "
        f"{_ratio(tb.rsp, ta.rsp):>9} {_ratio(tb.jmp, ta.jmp):>8}"
    )

    empty = FunctionStats()
    deltas = sorted(
        (
            (
                fb.get(name, empty).insts - fa.get(name, empty).insts,
                fb.get(name, empty).rsp - fa.get(name, empty).rsp,
                name,
            )
            for name in set(fa) | set(fb)
        ),
        key=lambda row: (-abs(row[0]), -abs(row[1]), row[2]),
    )
    changed = [row for row in deltas if row[0] or row[1]]
    grew = sum(1 for row in changed if row[0] > 0)
    shrank = sum(1 for row in changed if row[0] < 0)
    write("")
    write(
        f"{len(changed)} functions differ ({grew} longer, {shrank} shorter); "
        f"largest changes, B - A:"
    )
    columns = f"{'insts':>7} {'(%rsp)':>7}  {'A':>6} {'B':>6}"
    if llc is not None:
        columns += f" {'llc':>6}"
    write(f"{columns}  function")
    for insts, rsp, name in changed[:top]:
        line = (
            f"{insts:+7} {rsp:+7}  {fa.get(name, empty).insts:6} "
            f"{fb.get(name, empty).insts:6}"
        )
        if llc is not None:
            line += f" {fl[name].insts if name in fl else '-':>6}"
        write(f"{line}  {name}")

    if llc is not None:
        gaps = sorted(
            ((fb[name].insts - fl[name].insts, name) for name in fb if name in fl),
            reverse=True,
        )
        write("")
        write(f"largest gaps of {b_label} to llc:")
        for gap, name in gaps[:top]:
            if gap <= 0:
                break
            write(
                f"{gap:+7} {fb[name].rsp - fl[name].rsp:+7}  "
                f"{fb[name].insts:6} {fl[name].insts:6}  {name}"
            )

    histogram = [
        (tb.opcodes[op] - ta.opcodes[op], op)
        for op in set(ta.opcodes) | set(tb.opcodes)
    ]
    histogram = sorted((row for row in histogram if row[0]), key=lambda r: -abs(r[0]))
    write("")
    write("opcodes, B - A:")
    for delta, opcode in histogram[:opcodes]:
        write(f"{delta:+7}  {opcode} ({ta.opcodes[opcode]} -> {tb.opcodes[opcode]})")


def main(argv: Sequence[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="mode", required=True)
    run = sub.add_parser("run", help="compare configurations of a bench.py run")
    run.add_argument("run_dir", type=Path)
    run.add_argument(
        "programs", nargs="*", help="only program directories naming these"
    )
    run.add_argument("--a", help="first configuration (default: the first one)")
    run.add_argument("--b", help="second configuration (default: the next one)")
    run.add_argument("--llc", help="llc's configuration (default: 'llc' if present)")
    compile_ = sub.add_parser("compile", help="compile IR files with two checkouts")
    compile_.add_argument("files", nargs="+", help="FILE.ll, directories, @LISTFILE")
    compile_.add_argument(
        "-c",
        "--config",
        action="append",
        required=True,
        help="LABEL=CHECKOUT, twice: A, then B",
    )
    compile_.add_argument("--llc", action="store_true", help="also compile with llc")
    compile_.add_argument("--out", type=Path, help="keep the assembly here")
    compile_.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    compile_.add_argument("--timeout", type=int, default=1800)
    for p in (run, compile_):
        p.add_argument("--top", type=int, default=20, help="functions to list")
        p.add_argument("--opcodes", type=int, default=15, help="opcodes to list")
    args = parser.parse_args(argv)

    if args.mode == "run":
        configs = sorted(
            p.name for p in args.run_dir.iterdir() if p.is_dir() and p.name != "runtime"
        )
        llc_label = args.llc or ("llc" if "llc" in configs else None)
        candidates = [c for c in configs if c != llc_label]
        a_label = args.a or (candidates[0] if candidates else None)
        b_label = args.b or next((c for c in candidates if c != a_label), None)
        if a_label is None or b_label is None:
            raise SystemExit(f"{args.run_dir}: needs two configurations, has {configs}")
        a = run_directory(args.run_dir, a_label, args.programs)
        b = run_directory(args.run_dir, b_label, args.programs)
        llc = (
            run_directory(args.run_dir, llc_label, args.programs)
            if llc_label and llc_label not in (a_label, b_label)
            else None
        )
        report(a_label, a, b_label, b, llc, top=args.top, opcodes=args.opcodes)
        return

    if len(args.config) != 2 or any("=" not in c for c in args.config):
        raise SystemExit("compile takes two -c LABEL=CHECKOUT")
    checkouts: list[tuple[str, Path | None]] = []
    for config in args.config:
        label, _, path = config.partition("=")
        checkout = Path(path).expanduser().resolve()
        if not (checkout / "cg_test.py").exists():
            raise SystemExit(f"{checkout}: no cg_test.py")
        checkouts.append((label, checkout))
    if args.llc:
        checkouts.append(("llc", None))
    files = _ir_files(args.files)
    if not files:
        raise SystemExit("no IR files")
    temporary = None
    out = args.out
    if out is None:
        temporary = tempfile.TemporaryDirectory(prefix="static_diff.")
        out = Path(temporary.name)
    try:
        stats, failures = compile_files(checkouts, files, out, args.jobs, args.timeout)
        for failure in failures:
            print(f"FAILED {failure}")
        (a_label, _), (b_label, _) = checkouts[:2]
        report(
            a_label,
            stats[a_label],
            b_label,
            stats[b_label],
            stats.get("llc") if args.llc else None,
            top=args.top,
            opcodes=args.opcodes,
        )
    finally:
        if temporary is not None:
            temporary.cleanup()


if __name__ == "__main__":
    main()
