#!/usr/bin/env python3
"""Compare x86 instruction classes statically or weighted by recorded executions.

    bench_diff.py dynamic RUN_DIR [--a CONFIG] [--b CONFIG ...] [--llc CONFIG]
    bench_diff.py run RUN_DIR [--a CONFIG] [--b CONFIG] [--llc CONFIG] [PROGRAM...]
    bench_diff.py compile -c A=CHECKOUT -c B=CHECKOUT [--llc] [--out DIR] FILE.ll...

Dynamic mode is the recommended first analysis: cached exclusive instruction
counts expose executed stack traffic, moves and control flow, not cycles.
It reads bench.py's profiles and executables without rerunning the workload.
Static run/compile modes count each emitted instruction once. Both use
asm_summary's AT&T classification and show totals, category deltas, opcode
deltas and optional distances to llc; dynamic totals also show the bytes of
the executed instructions and the executed alignment padding apart, or with
--include-padding the bytes of both. --json exports per-function/benchmark
rows.
Functions match by symbol name; absent symbols are listed separately (inlining
can change boundaries). Duplicate static symbols are qualified by unit name;
objdump cannot recover translation-unit names, so dynamic duplicates aggregate.
--normalize-functions groups GCC's trailing .constprop.N/.isra.N/.part.N
clones and .cold[.N] fragments under their parent. This does not establish
equivalent function boundaries; inspect the original assembly before attributing
a difference to the backend.
See doc/bench.md for the workflow and classification limits.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from collections.abc import Callable, Iterable, Sequence
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from itertools import starmap
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts import asm_summary, bench
from scripts.asm_summary import FunctionStats

_FUNCTION_SUFFIXES = re.compile(
    r"(?:\.(?:constprop|isra|part)\.[0-9]+|\.cold(?:\.[0-9]+)?)+$"
)


def normalize_function_name(name: str) -> str:
    """Strip trailing GCC clone and cold-fragment suffixes, including chains."""
    return _FUNCTION_SUFFIXES.sub("", name)


def normalize_functions(
    functions: dict[str, FunctionStats],
) -> dict[str, FunctionStats]:
    """Sum all statistics of a parent, its clones and its cold fragments."""
    merged: dict[str, FunctionStats] = {}
    for name, stats in functions.items():
        merged.setdefault(normalize_function_name(name), FunctionStats()).add(stats)
    return merged


def function_stats(text: str) -> dict[str, FunctionStats]:
    """Shared AT&T classifier, with one count per emitted instruction."""
    return asm_summary.summarize(asm_summary.assembly_rows(text))


def program_stats(
    asms: Iterable[Path], *, normalize: bool = False
) -> dict[str, FunctionStats]:
    """The functions of all assembly files of one program."""
    merged: dict[str, FunctionStats] = {}
    per_file = [
        (asm, function_stats(asm.read_text(encoding="utf-8", errors="replace")))
        for asm in sorted(asms)
    ]
    if normalize:
        per_file = [(asm, normalize_functions(stats)) for asm, stats in per_file]
    seen: Counter[str] = Counter(name for _, stats in per_file for name in stats)
    duplicates = {name for name, count in seen.items() if count > 1}
    for asm, stats in per_file:
        for name, function in stats.items():
            key = f"{asm.name}:{name}" if name in duplicates else name
            merged.setdefault(key, FunctionStats()).add(function)
    return merged


# Program name -> function name -> statistics, for one configuration.
type ConfigStats = dict[str, dict[str, FunctionStats]]


def run_directory(
    run: Path, config: str, programs: Sequence[str], *, normalize: bool = False
) -> ConfigStats:
    """A bench.py run's assembly of `config`, by program directory name."""
    root = run / config
    if not root.is_dir():
        raise SystemExit(f"{run}: no configuration {config!r}")
    result: ConfigStats = {}
    for directory in sorted(p for p in root.iterdir() if p.is_dir()):
        if programs and not any(name in directory.name for name in programs):
            continue
        asms = [p for p in directory.glob("*.s") if ".pad" not in p.name]
        if asms:
            result[directory.name] = program_stats(asms, normalize=normalize)
    return result


def dynamic_directory(
    run: Path,
    config: str,
    programs: Sequence[str],
    state: Path,
    *,
    normalize: bool = False,
) -> ConfigStats:
    """Reuse bench.py's cached profiler/objdump pairing, or the instruction
    rows of a `--profiler bolt` run, without executing code."""
    root = run / config
    if not root.is_dir():
        raise SystemExit(f"{run}: no configuration {config!r}")
    result: ConfigStats = {}
    for directory in sorted(p for p in root.iterdir() if p.is_dir()):
        if programs and not any(name in directory.name for name in programs):
            continue
        bolt = sorted(directory.glob("*.bolt.fdata"))
        if len(bolt) == 1:
            rows = bolt[0].with_name(
                bolt[0].name.removesuffix(".bolt.fdata") + ".instructions.csv"
            )
            result[directory.name] = asm_summary.summarize(
                asm_summary.read_instruction_rows(rows)
            )
            continue
        profiles = sorted(directory.glob("*.profile"))
        if not profiles:
            profiles = sorted(
                [*directory.glob("*.callgrind"), *directory.glob("*.dynamorio")]
            )
        if not profiles:
            print(f"{directory}: missing instruction profile; skipped", file=sys.stderr)
        if len(profiles) > 1:
            raise SystemExit(f"{directory}: ambiguous profiles: {profiles}")
        if profiles:
            profile = profiles[0]
            exe = profile.with_suffix("")
            try:
                rows = bench.cached_instruction_rows(profile, exe, state)
                result[directory.name] = asm_summary.summarize(
                    asm_summary.read_instruction_rows(rows)
                )
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
                raise SystemExit(f"{profile}: {error}") from error
    if not result:
        raise SystemExit(f"{root}: no instruction profiles; run bench.py --profile")
    if normalize:
        result = {name: normalize_functions(stats) for name, stats in result.items()}
    return result


def write_json(path: Path, stats: dict[str, ConfigStats]) -> None:
    path.write_text(
        json.dumps(
            [
                {"config": config, "benchmark": program, **row}
                for config, programs in stats.items()
                for program, functions in programs.items()
                for row in asm_summary.summary_rows(functions)
            ],
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )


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
    *,
    normalize: bool = False,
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
                    "-O3",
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
        result[label][name] = program_stats([output], normalize=normalize)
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


def _values(
    total: FunctionStats, keys: Sequence[str], padding: bool = False
) -> list[int]:
    """The totals table's columns of `total`; bytes with the padding's if
    `padding`."""
    named = {"instructions": total.insts, "rsp": total.rsp, "jmp": total.jmp}
    if padding:
        named["bytes"] = total.counts["bytes"] + total.counts["padding_bytes"]
    return [named.get(key, total.counts[key]) for key in keys]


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
    exact: bool = False,
    padding: bool = False,
    write: Callable[[str], object] = print,
) -> None:
    """Print the totals, the functions B changes most, and the opcode delta;
    the totals' executed bytes include the padding's if `padding`."""
    programs = set(a) & set(b)
    missing = sorted((set(a) | set(b)) - programs)
    if missing:
        write(f"only in one configuration: {', '.join(missing)}")
    fa, fb = _flatten(a, programs), _flatten(b, programs)
    fl = _flatten(llc, programs) if llc is not None else {}
    ta, tb = _total(fa.values()), _total(fb.values())
    write(f"{len(programs):,} programs, {len(fa):,} / {len(fb):,} functions")
    rows = [(a_label, ta), (b_label, tb)]
    if llc is not None:
        rows.append(("llc", _total(fl.values())))
    # Instruction rows from objdump carry encoded lengths, assembly's not.
    keys = ["instructions", "rsp", "jmp"]
    if ta.counts["bytes"] or tb.counts["bytes"]:
        keys += ["bytes", "padding"]

    headings = {"instructions": "insts", "rsp": "(%rsp)"}
    cells = [
        ["", *(headings.get(key, key) for key in keys)],
        *[
            [
                label,
                *(
                    asm_summary.format_count(value)
                    for value in _values(total, keys, padding)
                ),
            ]
            for label, total in rows
        ],
        [
            "B - A",
            *(
                asm_summary.delta_count(new - old, old if key == "bytes" else ta.insts)
                for key, new, old in zip(
                    keys,
                    _values(tb, keys, padding),
                    _values(ta, keys, padding),
                    strict=True,
                )
            ),
        ],
        [
            "B/A",
            *starmap(
                _ratio,
                zip(
                    _values(tb, keys, padding), _values(ta, keys, padding), strict=True
                ),
            ),
        ],
    ]
    for line in asm_summary.format_table(cells):
        write(line)
    if "bytes" in keys and padding:
        write("bytes: executed bytes of the instructions, padding (alignment nops) too")
    elif "bytes" in keys:
        write("bytes: executed bytes of the instructions but padding (alignment nops)")

    write("classes, B - A: " + asm_summary.category_delta(ta, tb))
    for label, functions in ((a_label, fa), (b_label, fb)):
        write(f"\n{label} instruction classes:")
        for line in asm_summary.table(functions, 0, exact=exact):
            write(line)
    for label, own, other in ((a_label, fa, fb), (b_label, fb, fa)):
        only = sorted(set(own) - set(other), key=lambda n: (-own[n].insts, n))
        if only:
            write(f"\nfunctions only in {label} ({len(only):,}; possible inlining):")
            for name in only[:top]:
                write(f"{own[name].insts:10,}  {name}")

    empty = FunctionStats()
    deltas = sorted(
        (
            (
                fb.get(name, empty).insts - fa.get(name, empty).insts,
                fb.get(name, empty).rsp - fa.get(name, empty).rsp,
                name,
            )
            for name in set(fa) & set(fb)
        ),
        key=lambda row: (-abs(row[0]), -abs(row[1]), row[2]),
    )
    changed = [row for row in deltas if fa[row[2]].counts != fb[row[2]].counts]
    grew = sum(1 for row in changed if row[0] > 0)
    shrank = sum(1 for row in changed if row[0] < 0)
    write("")
    write(
        f"{len(changed):,} functions differ ({grew:,} longer, {shrank:,} shorter); "
        f"largest changes, B - A:"
    )
    columns = [
        "insts",
        "(%rsp)",
        "A",
        "B",
        *(["llc"] if llc is not None else []),
        "function",
    ]
    function_rows = [columns]
    for insts, rsp, name in changed[:top]:
        cells = [
            asm_summary.delta_count(insts, fa[name].insts),
            asm_summary.delta_count(rsp, fa[name].insts),
            asm_summary.format_count(fa[name].insts),
            asm_summary.format_count(fb[name].insts),
        ]
        if llc is not None:
            cells.append(
                asm_summary.format_count(fl[name].insts) if name in fl else "-"
            )
        function_rows.append([*cells, name])
    lines = asm_summary.format_table(function_rows, text_column=len(columns) - 1)
    write(lines[0])
    for line, (_, _, name) in zip(lines[1:], changed[:top], strict=True):
        write(line)
        write("    " + asm_summary.category_delta(fa[name], fb[name]))

    if llc is not None:
        gaps = sorted(
            ((fb[name].insts - fl[name].insts, name) for name in fb if name in fl),
            reverse=True,
        )
        write("")
        write(f"largest gaps of {b_label} to llc (% of llc instructions):")
        largest = [(gap, name) for gap, name in gaps[:top] if gap > 0]
        gap_rows = [
            ["insts", "(%rsp)", b_label, "llc", "function"],
            *[
                [
                    asm_summary.delta_count(gap, fl[name].insts),
                    asm_summary.delta_count(
                        fb[name].rsp - fl[name].rsp, fl[name].insts
                    ),
                    asm_summary.format_count(fb[name].insts),
                    asm_summary.format_count(fl[name].insts),
                    name,
                ]
                for gap, name in largest
            ],
        ]
        lines = asm_summary.format_table(gap_rows, text_column=4)
        write(lines[0])
        for line, (_, name) in zip(lines[1:], largest, strict=True):
            write(line)
            write("    " + asm_summary.category_delta(fl[name], fb[name]))

    histogram = [
        (tb.opcodes[op] - ta.opcodes[op], op)
        for op in set(ta.opcodes) | set(tb.opcodes)
    ]
    histogram = sorted((row for row in histogram if row[0]), key=lambda r: -abs(r[0]))
    write("")
    write("opcodes, B - A:")
    for delta, opcode in histogram[:opcodes]:
        write(
            f"{delta:+7,}  {opcode} "
            f"({ta.opcodes[opcode]:,} -> {tb.opcodes[opcode]:,}) "
            f"({asm_summary.percentage(delta, ta.insts, small=True)})"
        )


def main(argv: Sequence[str] | None = None) -> None:
    percentage_help = (
        "Delta percentages use baseline total instructions in the same scope: "
        "A for B - A, llc for llc gaps. Function rows use that function; totals "
        "and opcode rows use the compared program set. Class/stack/jump deltas "
        "use total instructions, never their own class count; executed bytes "
        "use A's executed bytes. Zero baselines: n/a. "
        "Percentages have an explicit sign and one decimal; opcode changes below "
        "0.1% show signed <0.1%. JSON counts remain integers."
    )
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n\n")[0], epilog=percentage_help
    )
    sub = parser.add_subparsers(dest="mode", required=True)
    run = sub.add_parser("run", help="static comparison of a bench.py run")
    dynamic = sub.add_parser(
        "dynamic", help="compare cached executed instruction classes"
    )
    dynamic.add_argument(
        "--state", type=Path, help="artifact state (default: RUN_DIR/../..)"
    )
    dynamic.add_argument(
        "--include-padding",
        action="store_true",
        help="count the bytes of the executed alignment padding (nops) in bytes",
    )
    for command in (run, dynamic):
        command.add_argument("run_dir", type=Path)
        command.add_argument(
            "programs", nargs="*", help="only program directories naming these"
        )
        command.add_argument("--a", help="baseline configuration")
        command.add_argument(
            "--b", action="append", help="comparison configuration, repeatable"
        )
        command.add_argument(
            "--llc", help="llc configuration (default: llc if present)"
        )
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
    for p in (run, dynamic, compile_):
        p.epilog = percentage_help
        p.add_argument(
            "--normalize-functions",
            action="store_true",
            help="merge trailing GCC .constprop.N/.isra.N/.part.N/.cold[.N] "
            "suffixes; function boundaries may still differ",
        )
        p.add_argument(
            "--exact",
            action="store_true",
            help="comma-separated exact counts in wide class tables "
            "(default: k/M/G); other counts are always exact",
        )
        p.add_argument("--json", type=Path, help="write category rows as JSON")
        p.add_argument("--top", type=int, default=20, help="functions to list")
        p.add_argument("--opcodes", type=int, default=15, help="opcodes to list")
    args = parser.parse_args(argv)

    if args.normalize_functions:
        print("GCC clone/cold suffixes grouped; function boundaries may still differ.")

    if args.top < 0 or args.opcodes < 0:
        parser.error("--top and --opcodes must be nonnegative")
    if args.mode in ("run", "dynamic"):
        configs = sorted(
            p.name for p in args.run_dir.iterdir() if p.is_dir() and p.name != "runtime"
        )
        llc_label = args.llc or ("llc" if "llc" in configs else None)
        candidates = [c for c in configs if c != llc_label]
        a_label = args.a or next(iter(candidates or configs), None)
        remaining = [c for c in candidates if c != a_label]
        if not remaining:
            remaining = [c for c in configs if c != a_label]
        b_labels = args.b or (remaining if args.mode == "dynamic" else remaining[:1])
        if a_label is None or not b_labels:
            raise SystemExit(f"{args.run_dir}: needs two configurations, has {configs}")
        selected = list(
            dict.fromkeys([a_label, *b_labels, *([llc_label] if llc_label else [])])
        )
        stats = {
            label: dynamic_directory(
                args.run_dir,
                label,
                args.programs,
                args.state or args.run_dir.resolve().parent.parent,
                normalize=args.normalize_functions,
            )
            if args.mode == "dynamic"
            else run_directory(
                args.run_dir, label, args.programs, normalize=args.normalize_functions
            )
            for label in selected
        }
        print(
            "Executed instruction counts (not cycles)"
            if args.mode == "dynamic"
            else "Static instruction counts (each instruction counts one)"
        )
        for b_label in b_labels:
            print(f"\n{b_label} versus {a_label}")
            report(
                a_label,
                stats[a_label],
                b_label,
                stats[b_label],
                stats[llc_label]
                if llc_label and llc_label not in (a_label, b_label)
                else None,
                top=args.top,
                opcodes=args.opcodes,
                exact=args.exact,
                padding=getattr(args, "include_padding", False),
            )
        if args.json:
            write_json(args.json, stats)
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
        temporary = tempfile.TemporaryDirectory(prefix="bench_diff.")
        out = Path(temporary.name)
    try:
        stats, failures = compile_files(
            checkouts,
            files,
            out,
            args.jobs,
            args.timeout,
            normalize=args.normalize_functions,
        )
        if args.json:
            write_json(args.json, stats)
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
            exact=args.exact,
        )
    finally:
        if temporary is not None:
            temporary.cleanup()


if __name__ == "__main__":
    main()
