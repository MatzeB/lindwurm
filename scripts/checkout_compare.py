#!/usr/bin/env python3
"""Compare what two checkouts generate and compile, for refactorings that
must not change the output.

    python scripts/checkout_compare.py BASE [NEW] [--quick] [-j N]
        [--corpus DIR]... [--sample K] [--keep DIR] [--only PART]...
        [-- DRIVER-OPTION...]

NEW defaults to this checkout. Both need their generated files (`make
generated`). The parts, each of which can be chosen with `--only`:

- `generated`: the files below x86/gen, aarch64/gen, asm2mir/gen and llvm_ir/gen,
  byte for byte, and which exist.
- `passes`: `cg_test.py --list-passes`, the pass names in their order.
- `asm`: the assembly of every `.ll` below NEW's test/ (but test/unit/),
  or of each `--input FILE` instead, and of the `.ll` files of each
  `--corpus DIR`, with exit status and everything written to stderr.
- `mir`: what every `.mi` test with a RUN line prints, so MIR text read,
  run and printed again; and for a sample of the `.ll` inputs the MIR after
  every pass (`--print-after=*`).

Both sides compile the same files, NEW's tests included, with the options
after `--` added. Both checkouts' paths are replaced by `<root>` in what
either side writes, as a message may name NEW's input on both. Of a
traceback only the exception and its message count, not the frames, whose
lines move with any change of the code; what comes before it, warnings
say, counts as written. An input differs when any of status, output or
stderr so compared does; the report also lists the inputs
either side refused (nonzero status) or crashed on (an internal error
such as an AssertionError or KeyError, a signal or the time limit),
differing or not, once with `[both]` where the two ended alike: a refusal
that both sides share still says what the comparison did not see.

`--quick` takes every 8th test input, every 40th corpus file and two
dumps, which takes about a minute with the defaults; `--sample K` sets the
corpus step instead. `--keep DIR` writes both sides of each difference
there. The exit status is 1 if anything differs, 0 otherwise.

Each side runs a server process in its checkout that imports `cg_test`
once and forks a child per compile, so an input costs its compile time
and not the import; the children run `cg_test.main()` as the command line
would.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tempfile
import threading
import time
from collections.abc import Iterator, Sequence
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

GENERATED = ("x86/gen", "aarch64/gen", "asm2mir/gen", "llvm_ir/gen")
PARTS = ("generated", "passes", "asm", "mir")
TIME_LIMIT = 600
# Exceptions that end a compile as a crash: the others, such as ValueError
# or NotImplementedError, are how the compiler refuses what it does not
# support.
INTERNAL_ERRORS = frozenset(
    name.encode()
    for name in (
        "AssertionError",
        "AttributeError",
        "IndexError",
        "KeyError",
        "MemoryError",
        "NameError",
        "RecursionError",
        "RuntimeError",
        "StopIteration",
        "TypeError",
        "UnboundLocalError",
        "ZeroDivisionError",
    )
)
QUICK_TEST_STEP = 8
QUICK_CORPUS_STEP = 40
QUICK_DUMPS = 2
DUMPS = 40

# The server: imports the driver once, then forks a child per request. A
# request is a JSON line {"argv": [...], "out": PATH, "err": PATH}; the
# answer a line {"status": N, "signal": S, "seconds": T}. A child that
# raises leaves a traceback and status 1, as the interpreter would.
SERVER = r"""
import json, os, signal, sys, time, traceback
root = sys.argv[1]
limit = int(sys.argv[2])
sys.path.insert(0, root)
os.chdir(root)
import cg_test
for line in sys.stdin:
    request = json.loads(line)
    start = time.monotonic()
    child = os.fork()
    if child == 0:
        status = 0
        try:
            out = os.open(request["out"], os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
            err = os.open(request["err"], os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
            os.dup2(out, 1)
            os.dup2(err, 2)
            signal.alarm(limit)
            sys.argv = ["cg_test.py", *request["argv"]]
            cg_test.main(request["argv"])
        except SystemExit as exit:
            code = exit.code
            if code is None:
                status = 0
            elif isinstance(code, int):
                status = code
            else:
                print(code, file=sys.stderr)
                status = 1
        except BaseException:
            traceback.print_exc()
            status = 1
        try:
            sys.stdout.flush()
            sys.stderr.flush()
        finally:
            os._exit(status)
    _, wait = os.waitpid(child, 0)
    answer = {
        "status": os.waitstatus_to_exitcode(wait),
        "seconds": time.monotonic() - start,
    }
    print(json.dumps(answer), flush=True)
"""


TRACEBACK = b"Traceback (most recent call last):"


def replace_roots(data: bytes, roots: Sequence[Path]) -> bytes:
    """`data` with each of `roots` replaced by `<root>`, the longest first,
    so that one root that begins another does not leave the rest behind."""
    for root in sorted((str(root).encode() for root in roots), key=len, reverse=True):
        data = data.replace(root, b"<root>")
    return data


def without_frames(error: bytes) -> bytes:
    """`error` with the frames of each traceback left out: the header, then
    the exception line and what follows it, a message of several lines or
    a chained exception, stay."""
    kept: list[bytes] = []
    in_frames = False
    for line in error.splitlines(keepends=True):
        if line.rstrip() == TRACEBACK:
            in_frames = True
            kept.append(line)
        elif in_frames and line[:1] in (b" ", b"\t"):
            continue
        else:
            in_frames = False
            kept.append(line)
    return b"".join(kept)


@dataclass(slots=True, frozen=True)
class Outcome:
    """How one compile ended and what it wrote, the checkouts' paths
    replaced."""

    status: int
    output: bytes
    error: bytes
    seconds: float

    def crashed(self) -> bool:
        """A signal, the time limit, or an exception that says the compiler
        is wrong rather than that it refuses the input."""
        if self.status < 0:
            return True
        lines = self.error.strip().splitlines()
        last = lines[-1] if lines else b""
        return last.split(b":", 1)[0].strip() in INTERNAL_ERRORS

    def same(self, other: Outcome) -> bool:
        return (self.status, self.output, without_frames(self.error)) == (
            other.status,
            other.output,
            without_frames(other.error),
        )

    def summary(self) -> str:
        if self.status == -14:
            return f"time limit of {TIME_LIMIT}s"
        if self.status < 0:
            return f"signal {-self.status}"
        lines = self.error.strip().splitlines()
        last = lines[-1].decode(errors="replace") if lines else ""
        return f"status {self.status}: {last[:160]}"


class Server:
    """A forking compile server in one checkout."""

    def __init__(
        self, root: Path, roots: Sequence[Path], scratch: Path, name: str
    ) -> None:
        self.root = root
        self.roots = roots
        self.scratch = scratch
        self.name = name
        self.lock = threading.Lock()
        self.count = 0
        self.process = subprocess.Popen(
            [sys.executable, "-c", SERVER, str(root), str(TIME_LIMIT)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            cwd=root,
        )

    def compile(self, argv: Sequence[str]) -> Outcome:
        with self.lock:
            self.count += 1
            stem = self.scratch / f"{self.name}.{self.count}"
        out, err = stem.with_suffix(".out"), stem.with_suffix(".err")
        request = json.dumps({"argv": list(argv), "out": str(out), "err": str(err)})
        assert self.process.stdin is not None and self.process.stdout is not None
        self.process.stdin.write(request + "\n")
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            raise RuntimeError(f"the compile server in {self.root} ended")
        answer = json.loads(line)
        result = Outcome(
            answer["status"],
            replace_roots(out.read_bytes(), self.roots),
            replace_roots(err.read_bytes(), self.roots),
            answer["seconds"],
        )
        out.unlink()
        err.unlink()
        return result

    def close(self) -> None:
        assert self.process.stdin is not None
        self.process.stdin.close()
        self.process.wait()


class Pool:
    """`jobs` servers per checkout, handed out one compile at a time."""

    def __init__(
        self, root: Path, roots: Sequence[Path], scratch: Path, name: str, jobs: int
    ) -> None:
        self.free = [Server(root, roots, scratch, f"{name}{i}") for i in range(jobs)]
        self.all = list(self.free)
        self.condition = threading.Condition()

    def compile(self, argv: Sequence[str]) -> Outcome:
        with self.condition:
            while not self.free:
                self.condition.wait()
            server = self.free.pop()
        try:
            return server.compile(argv)
        finally:
            with self.condition:
                self.free.append(server)
                self.condition.notify()

    def close(self) -> None:
        for server in self.all:
            server.close()


@dataclass(slots=True)
class Report:
    differences: list[str] = field(default_factory=list)
    refusals: list[str] = field(default_factory=list)
    crashes: list[str] = field(default_factory=list)
    compiled: int = 0

    def failed(self) -> bool:
        return bool(self.differences)


def compare_generated(base: Path, new: Path, report: Report) -> None:
    for directory in GENERATED:
        left, right = base / directory, new / directory
        if not left.is_dir() or not right.is_dir():
            missing = left if not left.is_dir() else right
            report.differences.append(f"generated: {missing} is missing")
            continue
        names = {p.relative_to(left) for p in left.rglob("*") if p.is_file()}
        names |= {p.relative_to(right) for p in right.rglob("*") if p.is_file()}
        for name in sorted(names):
            if "__pycache__" in name.parts:
                continue
            a, b = left / name, right / name
            if not a.exists() or not b.exists():
                side = "base" if not a.exists() else "new"
                report.differences.append(
                    f"generated: {directory}/{name} not in {side}"
                )
            elif a.read_bytes() != b.read_bytes():
                report.differences.append(f"generated: {directory}/{name} differs")


def _write(keep: Path | None, label: str, base: Outcome, new: Outcome) -> None:
    if keep is None:
        return
    keep.mkdir(parents=True, exist_ok=True)
    name = re.sub(r"[^\w.-]+", "_", label)[-150:]
    for side, outcome in (("base", base), ("new", new)):
        (keep / f"{name}.{side}").write_bytes(
            b"; %d\n%b\n; stderr\n%b" % (outcome.status, outcome.output, outcome.error)
        )


def compare_one(
    pools: tuple[Pool, Pool],
    label: str,
    argv: list[str],
    report: Report,
    keep: Path | None,
    lock: threading.Lock,
) -> None:
    base, new = (pool.compile(argv) for pool in pools)
    with lock:
        report.compiled += 1
        sides = [("base", base), ("new", new)]
        if base.summary() == new.summary():
            sides = [("both", base)]
        for side, outcome in sides:
            if outcome.crashed():
                report.crashes.append(f"{label} [{side}] {outcome.summary()}")
            elif outcome.status != 0:
                report.refusals.append(f"{label} [{side}] {outcome.summary()}")
        if not base.same(new):
            what = [
                part
                for part, differs in (
                    ("status", base.status != new.status),
                    ("output", base.output != new.output),
                    ("stderr", base.error != new.error),
                )
                if differs
            ]
            report.differences.append(f"{label}: {', '.join(what)} differ")
            _write(keep, label, base, new)


def test_inputs(root: Path, suffix: str) -> list[Path]:
    return sorted(
        path for path in (root / "test").rglob(f"*{suffix}") if "unit" not in path.parts
    )


def runnable_mi(path: Path) -> bool:
    with path.open(encoding="utf-8", errors="replace") as text:
        return any(line.startswith("// RUN:") for line in text)


def jobs_for(args: argparse.Namespace) -> Iterator[tuple[str, list[str]]]:
    options = list(args.options)
    if "asm" in args.only:
        step = QUICK_TEST_STEP if args.quick else 1
        for path in args.input or test_inputs(args.new, ".ll")[::step]:
            label = str(
                path.relative_to(args.new) if path.is_relative_to(args.new) else path
            )
            yield label, [str(path), *options]
        corpus_step = args.sample or (QUICK_CORPUS_STEP if args.quick else 1)
        for corpus in args.corpus:
            for path in sorted(corpus.rglob("*.ll"))[::corpus_step]:
                yield str(path), [str(path), *options]
    if "mir" in args.only:
        step = QUICK_TEST_STEP if args.quick else 1
        for path in [p for p in test_inputs(args.new, ".mi") if runnable_mi(p)][::step]:
            yield str(path.relative_to(args.new)), [str(path), *options]
        dumps = QUICK_DUMPS if args.quick else DUMPS
        inputs = test_inputs(args.new, ".ll")
        printing = ["--print-after=*"]
        for path in inputs[:: max(1, len(inputs) // dumps)][:dumps]:
            label = f"{path.relative_to(args.new)} (MIR after each pass)"
            yield label, [str(path), *printing, *options]


def main(argv: list[str] | None = None) -> int:
    arguments = sys.argv[1:] if argv is None else argv
    options: list[str] = []
    if "--" in arguments:
        at = arguments.index("--")
        arguments, options = arguments[:at], arguments[at + 1 :]
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("base", type=Path, help="the checkout to compare against")
    parser.add_argument("new", type=Path, nargs="?", default=ROOT)
    parser.add_argument("--quick", action="store_true", help="a sample, about a minute")
    parser.add_argument("-j", "--jobs", type=int, default=4, help="compiles per side")
    parser.add_argument("--corpus", type=Path, action="append", default=[])
    parser.add_argument("--sample", type=int, default=0, help="every K-th corpus file")
    parser.add_argument(
        "--input",
        type=Path,
        action="append",
        default=[],
        help="compile this file in place of the test inputs (repeatable)",
    )
    parser.add_argument("--keep", type=Path, help="write both sides of differences")
    parser.add_argument("--only", choices=PARTS, action="append")
    args = parser.parse_args(arguments)
    args.options = options
    args.only = args.only or list(PARTS)
    args.base, args.new = args.base.resolve(), args.new.resolve()
    args.input = [path.resolve() for path in args.input]
    report = Report()
    start = time.monotonic()
    if "generated" in args.only:
        compare_generated(args.base, args.new, report)
    needs_compiles = any(part in args.only for part in ("passes", "asm", "mir"))
    if needs_compiles:
        scratch = Path(tempfile.mkdtemp(prefix="checkout_compare."))
        roots = (args.base, args.new)
        pools = (
            Pool(args.base, roots, scratch, "base", args.jobs),
            Pool(args.new, roots, scratch, "new", args.jobs),
        )
        lock = threading.Lock()
        try:
            if "passes" in args.only:
                compare_one(
                    pools, "--list-passes", ["--list-passes"], report, args.keep, lock
                )
            with ThreadPoolExecutor(args.jobs) as executor:
                futures = [
                    executor.submit(
                        compare_one, pools, label, job, report, args.keep, lock
                    )
                    for label, job in jobs_for(args)
                ]
                for future in futures:
                    future.result()
        finally:
            for pool in pools:
                pool.close()
            for leftover in scratch.iterdir():
                leftover.unlink()
            scratch.rmdir()
    for title, lines in (
        ("differences", report.differences),
        ("crashes", report.crashes),
        ("refusals", report.refusals),
    ):
        print(f"{title}: {len(lines)}")
        for line in sorted(lines):
            print(f"  {line}")
    print(f"compared {report.compiled} compiles in {time.monotonic() - start:.0f}s")
    return 1 if report.failed() else 0


if __name__ == "__main__":
    sys.exit(main())
