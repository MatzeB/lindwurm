#!/usr/bin/env python3
"""Check that pseudo probes do not change code, and compare ours with llc's
(doc/pseudo_probes.md).

    python scripts/probe_check.py [--compiler PATH] [--llvm-bin DIR] [-j N] [-v]
        FILE.ll... [-- DRIVER-OPTION...]

1. **Code**: the assembly of each input, without its `.pseudoprobe` lines
   and `.pseudo_probe_desc` sections, must be byte for byte that of the
   input without its calls of `llvm.pseudoprobe`.
2. **llc**, with `--llvm-bin`: the descriptors must be llc's, and the last
   line counts how many of the probes llc writes we write too. A probe may
   be lost wherever blocks go away, in either compiler; `-v` names those
   that only one of them has.

Options behind `--` go to the selected compiler (default target/release/cg_test). The section and relocation options go to llc too.
The exit status is 1 if an input
fails to compile or check 1 or the descriptors differ.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from functools import partial
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TIMEOUT = 1800

_INTRINSIC_CALL = re.compile(
    r"^ *(?:tail |notail )?call void @llvm\.pseudoprobe\(.*\n", re.MULTILINE
)
_PROBE = re.compile(r"^\t\.pseudoprobe\t(.*)\n", re.MULTILINE)


def llc_options(options: list[str]) -> list[str]:
    relocation = "pic"
    for option in options:
        if option.startswith("--relocation-model="):
            relocation = option.split("=", 1)[1]
    result = ["-O3", f"-relocation-model={relocation}"]
    if "-function-sections" in options:
        result.append("-function-sections")
    return result


@dataclass(slots=True)
class Outcome:
    path: Path
    # Why the input failed; empty for one that passed.
    failure: str = ""
    # Distinct probes by kind (block, indirect and direct call) and by who
    # has them ("both", "llc", "ours").
    probes: Counter[tuple[str, str]] = field(default_factory=Counter)
    details: list[str] = field(default_factory=list)


def without_probe_calls(text: str) -> str:
    """LLVM IR without its calls of `llvm.pseudoprobe`."""
    return _INTRINSIC_CALL.sub("", text)


def split_probes(assembly: str) -> tuple[str, list[str], list[str]]:
    """The assembly without what probes add, the operands of its
    `.pseudoprobe` directives, and the lines of its descriptors."""
    probes = _PROBE.findall(assembly)
    code: list[str] = []
    descriptors: list[str] = []
    inside = False
    for line in _PROBE.sub("", assembly).splitlines(keepends=True):
        word = line.split(None, 1)[0] if line.strip() else ""
        if word == ".section":
            inside = ".pseudo_probe_desc" in line
        elif inside and word not in (".quad", ".byte", ".ascii"):
            inside = False
        if inside:
            descriptors.append(line)
        else:
            code.append(line)
    return "".join(code), probes, descriptors


def _run(command: list[str], source: str | None = None) -> tuple[str, str]:
    """Standard output, and why the command failed or nothing."""
    result = subprocess.run(
        command,
        input=source,
        capture_output=True,
        text=True,
        errors="surrogateescape",
        timeout=TIMEOUT,
        check=False,
    )
    if result.returncode == 0:
        return result.stdout, ""
    lines = result.stderr.strip().splitlines()
    return "", lines[-1] if lines else f"status {result.returncode}"


def _first_difference(a: str, b: str) -> str:
    for number, (x, y) in enumerate(
        zip(a.splitlines(), b.splitlines(), strict=False), start=1
    ):
        if x != y:
            return f"line {number}: {x.strip()} | without probes: {y.strip()}"
    return "one is longer"


def check(path: Path, llvm_bin: Path | None, compiler: Path, options: list[str]) -> Outcome:
    outcome = Outcome(path)
    driver = [str(compiler), "--asm=full", *options]
    ours, failure = _run([*driver, str(path)])
    if failure:
        outcome.failure = f"failed to compile: {failure}"
        return outcome
    with tempfile.TemporaryDirectory() as directory:
        # Under the same name, which the assembly may hold.
        stripped = Path(directory) / path.name
        text = path.read_text(encoding="utf-8", errors="surrogateescape")
        stripped.write_text(
            without_probe_calls(text), encoding="utf-8", errors="surrogateescape"
        )
        plain, failure = _run([*driver, str(stripped)])
    if failure:
        outcome.failure = f"failed to compile without probes: {failure}"
        return outcome
    code, probes, descriptors = split_probes(ours)
    plain_code, plain_probes, _ = split_probes(plain)
    if code != plain_code:
        outcome.failure = f"code differs: {_first_difference(code, plain_code)}"
        return outcome
    # A call's probe is in its location, which is still there.
    assert all(probe.split()[2] != "0" for probe in plain_probes)
    if llvm_bin is None:
        return outcome
    theirs, failure = _run([str(llvm_bin / "llc"), *llc_options(options), str(path), "-o", "-"])
    if failure:
        outcome.failure = f"llc failed: {failure}"
        return outcome
    _, llc_probes, llc_descriptors = split_probes(theirs)
    if descriptors != llc_descriptors:
        outcome.failure = "descriptors differ"
        return outcome
    ours_set, llc_set = set(probes), set(llc_probes)
    for probe in sorted(ours_set | llc_set):
        who = (
            "both"
            if probe in ours_set and probe in llc_set
            else "ours"
            if probe in ours_set
            else "llc"
        )
        kind = ("block", "indirect call", "direct call")[int(probe.split()[2])]
        outcome.probes[kind, who] += 1
        if who != "both":
            outcome.details.append(f"only {who}: {kind} {probe}")
    return outcome


def main() -> int:
    parser = argparse.ArgumentParser(
        description=(__doc__ or "").split("\n\n", maxsplit=1)[0]
    )
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("--compiler", type=Path, default=ROOT / "target/release/cg_test")
    parser.add_argument("--llvm-bin", type=Path, help="compare with this llc")
    parser.add_argument("-j", "--jobs", type=int, default=1)
    parser.add_argument("-v", "--verbose", action="store_true")
    arguments = sys.argv[1:]
    options: list[str] = []
    if "--" in arguments:
        position = arguments.index("--")
        arguments, options = arguments[:position], arguments[position + 1 :]
    args = parser.parse_args(arguments)
    failures = 0
    total: Counter[tuple[str, str]] = Counter()
    with ThreadPoolExecutor(args.jobs) as executor:
        for outcome in executor.map(
            partial(check, llvm_bin=args.llvm_bin, compiler=args.compiler, options=options), args.files
        ):
            if outcome.failure:
                failures += 1
                print(f"{outcome.path}: {outcome.failure}", flush=True)
            elif args.verbose:
                for line in outcome.details:
                    print(f"{outcome.path}: {line}", flush=True)
            total.update(outcome.probes)
    print(f"{len(args.files) - failures} of {len(args.files)} inputs pass")
    for kind in ("block", "indirect call", "direct call"):
        both, llc, ours = (total[kind, who] for who in ("both", "llc", "ours"))
        if both or llc or ours:
            print(f"{kind} probes: {both} in both, {llc} only llc, {ours} only ours")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
