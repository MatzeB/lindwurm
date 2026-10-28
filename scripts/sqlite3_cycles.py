#!/usr/bin/env python3
"""Sample sqlite3 self cycles from a checked, timed bench.py work directory.

Run after bench.py --offsets 8 --all-offsets -r 5. This helper uses that
run's private runtime data, exact executables, benchmark environment, CPU
isolation and native cycle medians. It alternates configurations at each
offset and retains perf.data plus symbolized samples for independent review.
Function estimates multiply each function's share of all sampled user cycles
(including libraries and unknown symbols) by the native median at that offset.
They are statistical attribution estimates, not exact function timings.
--event cpu-clock cross-checks hardware sampling with CPU-time shares; its
estimates assume a common average cycle rate within each run. --period uses
a fixed event period instead of frequency adaptation.
"""

from __future__ import annotations

import argparse
import json
import re
import statistics
import sys
from collections import Counter
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts import bench

SAMPLE = re.compile(r"^\s*(\d+)\s+[\da-f]+\s+(.+)\s+\((.+)\)$")


def native_cycles(executable: Path) -> float:
    data = json.loads(
        executable.with_name(executable.name + ".perf.json").read_text(encoding="utf-8")
    )
    return statistics.median(run["cycles"] for run in data[0])


def summarize(samples: str, executable: Path, cycles: float) -> dict[str, Any]:
    periods: Counter[str] = Counter()
    sample_counts: Counter[str] = Counter()
    for line in samples.splitlines():
        if not line.strip():
            continue
        match = SAMPLE.fullmatch(line)
        if match is None:
            raise ValueError(f"unrecognized perf sample: {line!r}")
        period, symbol, image = match.groups()
        key = symbol if Path(image).name == executable.name else f"{image}:{symbol}"
        periods[key] += int(period)
        sample_counts[key] += 1
    total = periods.total()
    if not total:
        raise ValueError(f"no cycle samples for {executable}")
    return {
        "executable": str(executable),
        "executable_sha256": bench.file_hash(executable),
        "native_cycles": cycles,
        "sampled_period": total,
        "samples": sample_counts.total(),
        "functions": {
            symbol: {
                "period": period,
                "samples": sample_counts[symbol],
                "cycles": cycles * period / total,
            }
            for symbol, period in periods.items()
        },
    }


def profile(
    benchmark: bench.Benchmark,
    executable: Path,
    output: Path,
    cpu: int,
    frequency: int,
    event: str,
    period: int | None,
) -> dict[str, Any]:
    output.parent.mkdir(parents=True, exist_ok=True)
    data = output.with_suffix(".data")
    with bench.reserve_perf_core(cpu):
        result = bench.run_with_input(
            benchmark,
            [
                "perf",
                "record",
                "--buildid-all",
                "-e",
                f"{event}:u",
                *(["-c", str(period)] if period else ["-F", str(frequency)]),
                "-o",
                str(data),
                "--",
                "taskset",
                "-c",
                str(cpu),
                str(executable),
                *benchmark.args,
            ],
            capture=False,
        )
    output.with_suffix(".stderr").write_text(result.stderr, encoding="utf-8")
    result.check_returncode()
    decoded = bench.run(["perf", "script", "-i", str(data), "-F", "period,ip,sym,dso"])
    decoded.check_returncode()
    output.with_suffix(".samples").write_text(decoded.stdout, encoding="utf-8")
    output.with_suffix(".decode-stderr").write_text(decoded.stderr, encoding="utf-8")
    summary = summarize(decoded.stdout, executable, native_cycles(executable))
    summary["event"] = event
    summary["frequency"] = frequency if period is None else None
    summary["period"] = period
    output.with_suffix(".json").write_text(
        json.dumps(summary, indent=2) + "\n", encoding="utf-8"
    )
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--cpu", required=True, type=int)
    parser.add_argument("--frequency", type=int, default=3999)
    parser.add_argument("--event", choices=("cycles", "cpu-clock"), default="cycles")
    parser.add_argument("--period", type=int)
    parser.add_argument("--offsets", nargs="+", type=int, default=[0, 32, 64, 96])
    parser.add_argument("--repeat", type=int, default=3)
    args = parser.parse_args()
    work = args.work.resolve()
    args.out = args.out.resolve()
    args.out.mkdir(parents=True, exist_ok=True)
    directory = work / "runtime/MultiSource_Applications_sqlite3/sqlite3"
    benchmark = bench.Benchmark(
        name="MultiSource/Applications/sqlite3",
        source=directory,
        workdir=directory,
        stdin=directory / "commands",
        args=("-init", "sqlite3rc", ":memory:"),
    )
    summaries: dict[str, list[dict[str, Any]]] = {"llpc": [], "llc": []}
    for offset in args.offsets:
        for repetition in range(args.repeat):
            order = ("llpc", "llc") if repetition % 2 == 0 else ("llc", "llpc")
            for config in order:
                name = "0_sqlite3" + (f".pad{offset}" if offset else "")
                executable = work / config / "MultiSource_Applications_sqlite3" / name
                prefix = args.out / f"{config}-{offset}-{repetition}"
                uptime = bench.checked_run(["uptime"])
                print(f"{prefix.name}: {uptime}", flush=True)
                prefix.with_suffix(".uptime").write_text(
                    uptime + "\n", encoding="utf-8"
                )
                summaries[config].append(
                    profile(
                        benchmark,
                        executable,
                        prefix,
                        args.cpu,
                        args.frequency,
                        args.event,
                        args.period,
                    )
                )
                (args.out / "summary.json").write_text(
                    json.dumps(summaries, indent=2) + "\n", encoding="utf-8"
                )


if __name__ == "__main__":
    main()
