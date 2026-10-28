#!/usr/bin/env python3
"""Join sqlite3_cycles.py samples with bench.py instruction counts as Markdown.

The optional cross-check is another sampling directory (for example cpu-clock
or a different cycle period). Counts include alignment instructions; samples
are self attribution, scaled by native cycles, with libraries kept in the
denominator. --top 0 emits every sampled main-image function in delta order.
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts import bench


def read_samples(directory: Path) -> dict[str, list[dict[str, Any]]]:
    return json.loads((directory / "summary.json").read_text(encoding="utf-8"))


def mean_cycles(records: list[dict[str, Any]], function: str) -> float:
    return statistics.mean(
        record["functions"].get(function, {}).get("cycles", 0) for record in records
    )


def symbols(executable: Path) -> dict[str, int]:
    result = {}
    for line in bench.checked_run(
        ["nm", "-S", "--defined-only", str(executable)]
    ).splitlines():
        fields = line.split()
        if len(fields) == 4:
            result[fields[3]] = int(fields[0], 16)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples", type=Path)
    parser.add_argument("instructions", type=Path)
    parser.add_argument("--crosscheck", type=Path)
    parser.add_argument("--top", type=int, default=20)
    parser.add_argument("--wins", type=int, default=10)
    args = parser.parse_args()
    data = read_samples(args.samples)
    crosscheck = read_samples(args.crosscheck) if args.crosscheck else None
    instruction_data = json.loads(args.instructions.read_text(encoding="utf-8"))
    counts = {
        result["config"]: {
            row["function"]: row["instructions"]
            for row in result["instruction_summary"]
            if row["function"]
        }
        for result in instruction_data["results"]
    }
    addresses = {
        config: symbols(Path(records[0]["executable"]))
        for config, records in data.items()
    }
    functions = set(counts["llpc"]) | set(counts["llc"])
    cycles = {
        config: {function: mean_cycles(records, function) for function in functions}
        for config, records in data.items()
    }
    ordered = sorted(
        functions,
        key=lambda function: cycles["llpc"][function] - cycles["llc"][function],
        reverse=True,
    )
    if args.top:
        ordered = ordered[: args.top] + (ordered[-args.wins :] if args.wins else [])
    for config, records in data.items():
        print(
            f"{config}: {len(records)} profiles, "
            f"{sum(record['samples'] for record in records):,} samples."
        )
    print()
    header = "| Function | llpc Mcycles | llc Mcycles | delta Mcycles |"
    separator = "|---|---:|---:|---:|"
    if crosscheck:
        header += " cross-check delta Mcycles |"
        separator += "---:|"
    print(header + " llpc Minsts | llc Minsts | start mod64 llpc/llc |")
    print(separator + "---:|---:|---:|")
    for function in ordered:
        left, right = cycles["llpc"][function], cycles["llc"][function]
        line = (
            f"| {function} | {left / 1e6:.2f} | {right / 1e6:.2f} |"
            f" {(left - right) / 1e6:+.2f} |"
        )
        if crosscheck:
            delta = mean_cycles(crosscheck["llpc"], function) - mean_cycles(
                crosscheck["llc"], function
            )
            line += f" {delta / 1e6:+.2f} |"
        line += (
            f" {counts['llpc'].get(function, 0) / 1e6:.2f} |"
            f" {counts['llc'].get(function, 0) / 1e6:.2f} |"
            f" {addresses['llpc'].get(function, 0) % 64}/"
            f"{addresses['llc'].get(function, 0) % 64} |"
        )
        print(line)


if __name__ == "__main__":
    main()
