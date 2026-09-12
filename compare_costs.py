"""Compare llc assembly costs with this compiler's regalloc cost snapshots."""

from __future__ import annotations

import argparse
import csv
import glob
import subprocess
import sys
from contextlib import redirect_stderr, redirect_stdout
from dataclasses import dataclass
from io import StringIO
from math import fsum
from pathlib import Path
from typing import TextIO

from analysis.function_cost import FunctionCost
from asm2mir.cost import imported_function_cost
from asm2mir.parser import read_assembly
from asm2mir.ssa import build_ssa
from cg_test import CGContext, cg_function
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from llvm_parse.parser import parse
from x86.emit import x86_symbol_names
from x86.registers import R_RAX

ROOT = Path(__file__).resolve().parent


@dataclass(slots=True, frozen=True)
class Cost:
    static: float
    weighted: float
    capped: int = 0

    @classmethod
    def snapshot(cls, cost: FunctionCost) -> Cost:
        return cls(cost.static, cost.weighted, cost.capped_blocks)


@dataclass(slots=True)
class Comparison:
    file: str
    function: str
    llc: Cost | None = None
    before: Cost | None = None
    after: Cost | None = None
    errors: str = ""

    @property
    def matched(self) -> bool:
        return self.llc is not None and self.after is not None


def _failure(error: Exception | SystemExit, diagnostics: StringIO) -> str:
    details = diagnostics.getvalue().strip() or str(error)
    return f"{type(error).__name__}: {details}".replace("\n", " ")[:1000]


def compare_file(path: Path, *, timeout: float = 60) -> list[Comparison]:
    """Keep measurements from either pipeline, even if the other cannot compile.

    Assembly syntax errors currently reject the whole assembly file. Once it
    parses, SSA import and project compilation failures are isolated per function.
    The LLVM signature supplies return registers for void and scalar functions.
    """
    diagnostics = StringIO()
    try:
        with redirect_stdout(diagnostics), redirect_stderr(diagnostics):
            with path.open(encoding="utf-8") as source:
                module = parse(source)
            if module is None:
                raise ValueError("LLVM IR parsing failed")
    except (Exception, SystemExit) as error:
        return [Comparison(str(path), "*", errors=_failure(error, diagnostics))]

    functions = {function.name: function for function in module.functions if function}
    rows = {name: Comparison(str(path), name) for name in functions}
    diagnostics = StringIO()
    try:
        assembly = subprocess.run(
            [str(ROOT / "simpllc.sh"), str(path.resolve())],
            check=True,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        with redirect_stdout(diagnostics), redirect_stderr(diagnostics):
            imported = read_assembly(StringIO(assembly.stdout))
    except (Exception, SystemExit) as error:
        if isinstance(error, subprocess.CalledProcessError):
            diagnostics.write(error.stderr or "")
        for row in rows.values():
            row.errors = "llc/asm2mir: " + _failure(error, diagnostics)
    else:
        for function in imported:
            if function.name not in functions:
                continue
            row = rows[function.name]
            diagnostics = StringIO()
            try:
                signature = functions[function.name].value_type
                assert isinstance(signature, FunctionType)
                result_type = signature.return_type
                if result_type is not typ_void and not (
                    isinstance(result_type, PointerType)
                    or (isinstance(result_type, IntegerType) and result_type.bits <= 64)
                ):
                    raise ValueError(
                        "assembly import needs a void or scalar GPR return"
                    )
                returns = () if result_type is typ_void else (R_RAX,)
                with redirect_stdout(diagnostics), redirect_stderr(diagnostics):
                    mir = build_ssa(function, returns)
                    row.llc = Cost.snapshot(imported_function_cost(mir))
            except (Exception, SystemExit) as error:
                row.errors = "asm2mir: " + _failure(error, diagnostics)
        for row in rows.values():
            if row.llc is None and not row.errors:
                row.errors = "llc/asm2mir: function missing from assembly"

    for number, (name, function) in enumerate(functions.items()):
        row = rows[name]
        costs: dict[str, tuple[FunctionCost, FunctionCost]] = {}
        diagnostics = StringIO()
        context = CGContext(
            StringIO(), None, x86_symbol_names(module.globals), regalloc_costs=costs
        )
        try:
            with redirect_stdout(diagnostics), redirect_stderr(diagnostics):
                cg_function(context, function, number)
            before, after = costs[name]
            row.before, row.after = Cost.snapshot(before), Cost.snapshot(after)
        except (Exception, SystemExit) as error:
            row.errors += (
                ("; " if row.errors else "")
                + "project: "
                + _failure(error, diagnostics)
            )
    return list(rows.values())


def matched_total(rows: list[Comparison]) -> Comparison:
    matched = [row for row in rows if row.matched]

    def total(costs: list[Cost]) -> Cost:
        return Cost(
            fsum(cost.static for cost in costs),
            fsum(cost.weighted for cost in costs),
            sum(cost.capped for cost in costs),
        )

    return Comparison(
        "TOTAL",
        f"{len(matched)} matched",
        total([row.llc for row in matched if row.llc is not None]),
        total([row.before for row in matched if row.before is not None]),
        total([row.after for row in matched if row.after is not None]),
    )


def print_report(
    rows: list[Comparison],
    out: TextIO,
    *,
    csv_output: bool,
    show_before: bool = False,
) -> None:
    """Positive deltas mean this compiler costs more; missing costs stay blank."""
    all_rows = [*rows, matched_total(rows)]
    if csv_output:
        writer = csv.writer(out)
        writer.writerow(
            ["file", "function"]
            + [
                f"{pipeline}_{metric}"
                for pipeline in (
                    ("llc", "before", "after") if show_before else ("llc", "after")
                )
                for metric in ("static", "weighted", "capped_blocks")
            ]
            + ["weighted_delta", "weighted_delta_percent", "errors"]
        )
    else:
        out.write(
            "Costs are static/weighted per entry; delta is project after - llc.\n"
        )
        out.write("* marks a frequency cap. Totals include matched functions only.\n")
        out.write(
            "Imported assembly includes frame setup; "
            "project costs precede frame layout.\n\n"
        )
        out.write(
            f"{'file:function':48} {'llc':>19}"
            + (f" {'before regalloc':>19}" if show_before else "")
            + f" {'after regalloc':>19} {'weighted delta':>17}\n"
        )
    for row in all_rows:
        delta, percent = None, None
        if row.llc is not None and row.after is not None:
            delta = row.after.weighted - row.llc.weighted
            if row.llc.weighted:
                percent = 100 * delta / row.llc.weighted
        if csv_output:
            writer.writerow(
                [row.file, row.function]
                + [
                    number
                    for cost in (
                        (row.llc, row.before, row.after)
                        if show_before
                        else (row.llc, row.after)
                    )
                    for number in (
                        ("", "", "")
                        if cost is None
                        else (cost.static, cost.weighted, cost.capped)
                    )
                ]
                + [delta, percent, row.errors]
            )
        else:

            def display(cost: Cost | None) -> str:
                if cost is None:
                    return "--"
                return f"{cost.static:.2f}/{cost.weighted:.2f}" + (
                    "*" if cost.capped else ""
                )

            change = "--" if delta is None else f"{delta:+.2f}"
            if percent is not None:
                change += f" ({percent:+.1f}%)"
            out.write(
                f"{Path(row.file).name + ':' + row.function:48}"
                f" {display(row.llc):>19}"
                + (f" {display(row.before):>19}" if show_before else "")
                + f" {display(row.after):>19} {change:>17}\n"
            )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "inputs", nargs="*", help=".ll paths/globs (default: test/*.ll)"
    )
    parser.add_argument(
        "--csv", action="store_true", help="write CSV instead of a table"
    )
    parser.add_argument(
        "--show-before", action="store_true", help="include costs before regalloc"
    )
    parser.add_argument(
        "--timeout", type=float, default=60, help="llc timeout in seconds"
    )
    parser.add_argument("--strict", action="store_true", help="fail if any input fails")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    paths: set[Path] = set()
    for pattern in args.inputs or [str(ROOT / "test" / "*.ll")]:
        matches = glob.glob(pattern)
        if not matches:
            parser.error(f"no files match {pattern!r}")
        paths.update(Path(match) for match in matches)
    rows = [
        row
        for path in sorted(paths)
        for row in compare_file(path, timeout=args.timeout)
    ]
    failed = [row for row in rows if row.errors]
    for row in failed:
        print(f"{row.file}:{row.function}: {row.errors}", file=sys.stderr)
    sys.stderr.flush()
    print_report(rows, sys.stdout, csv_output=args.csv, show_before=args.show_before)
    # Preserve diagnostic/data/summary order even when both streams are piped
    # to one destination, while keeping CSV stdout free of diagnostic text.
    sys.stdout.flush()
    if failed:
        print(f"0 warnings, {len(failed)} errors", file=sys.stderr)
    if args.strict and failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
