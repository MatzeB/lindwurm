#!/usr/bin/env python3
"""Which modules an import loads, and how long it takes.

    python scripts/import_report.py [MODULE]... [--runs N] [--top K]
        [--modules] [--json FILE]

For each MODULE (default: cg_test, llpc_backend, mir_parse.parse) it imports
the module in fresh interpreters with `-X importtime`, a first run to warm
the bytecode caches and then `--runs` more, and reports the median of each
run's times: the import as a whole, the modules of this repository it loads
and their time by package, counting each module's own time (`self`) so that
nested packages are not counted twice, and the `--top` slowest modules.
`--modules` lists every repository module loaded, in import order. Standard
library and site packages are summed apart.

`loaded_modules(name)` gives the set of modules a fresh import of `name`
loads, for tests that forbid one part of the compiler loading another.
"""

from __future__ import annotations

import argparse
import json
import statistics
import subprocess
import sys
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_MODULES = ("cg_test", "llpc_backend", "mir_parse.parse")


@dataclass(slots=True, frozen=True)
class Timing:
    """One module of an `-X importtime` report, in microseconds."""

    name: str
    own: int
    cumulative: int


def _repository_packages() -> frozenset[str]:
    names = {path.stem for path in ROOT.glob("*.py")}
    names |= {path.parent.name for path in ROOT.glob("*/__init__.py")}
    # Namespace packages: directories of Python files without __init__.py.
    names |= {path.parent.name for path in ROOT.glob("*/*.py")}
    return frozenset(names - {"scripts", "test"})


def import_times(module: str) -> list[Timing]:
    """The modules a fresh `import module` loads, in import order."""
    result = subprocess.run(
        [sys.executable, "-X", "importtime", "-c", f"import {module}"],
        capture_output=True,
        text=True,
        cwd=ROOT,
        check=True,
    )
    timings: list[Timing] = []
    for line in result.stderr.splitlines():
        if not line.startswith("import time:") or "self [us]" in line:
            continue
        own, cumulative, name = line.removeprefix("import time:").split("|")
        timings.append(Timing(name.strip(), int(own), int(cumulative)))
    return timings


def loaded_modules(module: str) -> frozenset[str]:
    """The names of the modules a fresh import of `module` loads."""
    return frozenset(timing.name for timing in import_times(module))


def _package(name: str, packages: frozenset[str]) -> str:
    top = name.split(".", 1)[0]
    if top not in packages:
        return "(not ours)"
    parts = name.split(".")
    # Generated tables are reported apart from the code around them.
    if len(parts) > 2 and parts[1] == "gen":
        return ".".join(parts[:2])
    return top


def report(module: str, runs: int, top: int, listing: bool) -> dict[str, object]:
    packages = _repository_packages()
    import_times(module)
    samples = [import_times(module) for _ in range(runs)]
    order = [timing.name for timing in samples[0]]
    own = {
        name: statistics.median(
            next((t.own for t in sample if t.name == name), 0) for sample in samples
        )
        for name in order
    }
    total = statistics.median(
        next((t.cumulative for t in sample if t.name == module), 0)
        for sample in samples
    )
    by_package: dict[str, float] = defaultdict(float)
    counts: dict[str, int] = defaultdict(int)
    for name in order:
        package = _package(name, packages)
        by_package[package] += own[name]
        counts[package] += 1
    ours = [name for name in order if _package(name, packages) != "(not ours)"]
    print(
        f"import {module}: {total / 1000:.1f} ms, {len(order)} modules, "
        f"{len(ours)} of this repository (median of {runs})"
    )
    for package, micros in sorted(by_package.items(), key=lambda item: -item[1]):
        print(f"  {package:28} {micros / 1000:8.1f} ms  {counts[package]:4} modules")
    if top:
        print("  slowest modules (own time):")
        for name in sorted(ours, key=lambda name: -own[name])[:top]:
            print(f"    {name:40} {own[name] / 1000:8.1f} ms")
    if listing:
        print("  loaded, in import order:")
        for name in ours:
            print(f"    {name}")
    return {
        "module": module,
        "total_ms": total / 1000,
        "packages": {
            p: {"ms": m / 1000, "modules": counts[p]} for p, m in by_package.items()
        },
        "modules": {name: own[name] / 1000 for name in ours},
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("modules", nargs="*", default=list(DEFAULT_MODULES))
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--top", type=int, default=10)
    parser.add_argument("--modules", dest="listing", action="store_true")
    parser.add_argument("--json", type=Path, help="write the results here")
    args = parser.parse_args(argv)
    results = [report(m, args.runs, args.top, args.listing) for m in args.modules]
    if args.json is not None:
        args.json.write_text(json.dumps(results, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
