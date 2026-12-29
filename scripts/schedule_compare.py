#!/usr/bin/env python3
"""Compare current/experimental schedules and post-allocation costs as CSV.

Each scheduler gets freshly parsed LLVM IR. Both pipelines run MIR verification
and emission. Costs are heuristic instruction/memory units, not cycles. Failed
functions remain explicit rows; baseline failures do not masquerade as wins.
"""

from __future__ import annotations

import argparse
import csv
import sys
from io import StringIO
from pathlib import Path
from typing import Literal

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from analysis.block_frequency import compute_block_frequencies
from analysis.function_cost import FunctionCost, estimate_function_cost
from analysis.register_pressure import RegisterPressure
from graph.loops import compute_loopinfo
from ir.ir import predecessor_blocks, successor_blocks
from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from passes.driver import cg_function
from passes.run import PassRunContext, pass_name
from x86.cost import X86CostModel
from x86.driver import context as x86_context
from x86.regalloc import x86_allocate_registers


def _measure(
    function: Function,
    scheduler: Literal["current", "pressure"],
) -> tuple[dict[str, float | int], str]:
    pressures: dict[str, RegisterPressure] = {}
    costs: list[FunctionCost] = []

    def collect_cost(_ctx: PassRunContext, name: str, value: object) -> None:
        if name != pass_name(x86_allocate_registers):
            return
        assert isinstance(value, MIFunction)
        # Allocation may create edge blocks, so the cost takes the CFG's
        # frequencies as they are afterwards.
        loops = compute_loopinfo(value.entry(), predecessor_blocks, successor_blocks)
        frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
        costs.append(estimate_function_cost(value, frequencies, X86CostModel()))

    try:
        cg_function(
            x86_context(
                StringIO(),
                {},
                scheduler=scheduler,
                register_pressures=pressures,
                pass_context=PassRunContext(hooks_after=[collect_cost]),
            ),
            function,
            0,
        )
        pressure = pressures[function.name]
        cost = costs[0]
        return {
            "gpr": pressure.maximum["GPR"],
            "xmm": pressure.maximum["XMM"],
            "static": cost.static,
            "weighted": cost.weighted,
        }, ""
    except (Exception, SystemExit) as error:
        return {}, f"{type(error).__name__}: {error}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument(
        "--strict", action="store_true", help="fail if either pipeline fails"
    )
    args = parser.parse_args()
    fields = (
        ["source", "function", "status"]
        + [
            f"{metric}_{scheduler}"
            for metric in ("gpr", "xmm", "static", "weighted")
            for scheduler in ("current", "pressure")
        ]
        + ["error"]
    )
    writer = csv.DictWriter(sys.stdout, fieldnames=fields)
    writer.writeheader()
    failed = 0
    for path in args.inputs:
        try:
            modules = []
            for _ in range(2):
                with path.open(encoding="utf-8") as fp:
                    module = parse(fp)
                if module is None:
                    raise ValueError("parse returned no module")
                modules.append(module)
        except Exception as error:
            writer.writerow(
                {"source": path, "status": "parse-failed", "error": str(error)}
            )
            failed += 1
            continue
        for current, experimental in zip(
            modules[0].functions, modules[1].functions, strict=True
        ):
            if not current:
                continue
            assert experimental is not None
            before, first_error = _measure(current, "current")
            after, second_error = _measure(experimental, "pressure")
            status = "ok"
            if first_error or second_error:
                status = "baseline-failed" if first_error else "pressure-failed"
                failed += 1
            row: dict[str, object] = {
                "source": path,
                "function": current.name,
                "status": status,
            }
            row.update((f"{key}_current", value) for key, value in before.items())
            row.update((f"{key}_pressure", value) for key, value in after.items())
            row["error"] = " | ".join(
                error for error in (first_error, second_error) if error
            )
            writer.writerow(row)
            sys.stdout.flush()
    if failed:
        print(f"{failed} comparison rows failed", file=sys.stderr)
        if args.strict:
            sys.exit(1)


if __name__ == "__main__":
    main()
