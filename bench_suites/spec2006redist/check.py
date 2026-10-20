#!/usr/bin/env python3
"""Run the tests of a SPEC CPU2006 redist build directory natively.

    python check.py BUILD [--cc clang] [--update] [FILTER...]

Each `BENCHMARK/RUNTYPE.INPUT.test` below BUILD runs as lit would run it:
the RUN line and then each VERIFY line under bash, with `%S` the test's
directory, its run directory a private copy (symlinks followed), `%o` a
file with what the program printed and `%t` a temporary file. The program
has to exit with 0 and every VERIFY line to succeed. FILTER keeps the tests
whose name (`445.gobmk/test.capture`) contains one of them.

--cc COMPILER first configures and builds BUILD with that compiler at -O2,
or with --cflags instead, from the sources --spec names (default
$SPEC2006_REDIST_ROOT, which the flake's shell sets), without the hardening
a Nix compiler wrapper adds and keeping -march=native, which it drops
(`--cflags=-O0` for flags starting with a dash). --runs N runs every test N
times and requires the same output each time. --update writes the output as
the reference instead of comparing it (compressed where the test
decompresses it), then checks it. The flake's `regen-references` uses both
(README.md).
"""

from __future__ import annotations

import argparse
import functools
import os
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
DEFAULT_SPEC = Path(os.environ.get("SPEC2006_REDIST_ROOT", "~/dev/spec-cpu2006-redist"))
# What the programs see: nothing of the shell's locale or session.
RUN_ENV = {"PATH": os.environ["PATH"], "LC_ALL": "C", "HOME": "/nonexistent"}


@dataclass(slots=True)
class Test:
    name: str
    path: Path
    run: str
    verify: list[str]

    @property
    def directory(self) -> Path:
        return self.path.parent


def read_test(path: Path, build: Path) -> Test:
    run = ""
    verify = []
    for line in path.read_text(encoding="utf-8").splitlines():
        kind, _, command = line.partition(":")
        if kind == "RUN":
            run = command.strip()
        elif kind == "VERIFY":
            verify.append(command.strip())
    if not run or not verify:
        raise SystemExit(f"{path}: needs a RUN and a VERIFY line")
    name = str(path.relative_to(build).with_suffix(""))
    return Test(name, path, run, verify)


def run_directory(test: Test) -> str:
    """The run directory's path relative to %S, from `cd %S/DIR ; ...`."""
    first = shlex.split(test.run.split(";", 1)[0])
    if first[0] != "cd" or not first[1].startswith("%S/"):
        raise SystemExit(f"{test.path}: RUN does not start with `cd %S/DIR ;`")
    return first[1].removeprefix("%S/")


def substitute(command: str, test: Test, private: Path, relative: str) -> str:
    command = command.replace(f"%S/{relative}", str(private / relative))
    command = command.replace("%S", str(test.directory))
    command = command.replace("%o", str(private / "output"))
    return command.replace("%t", str(private / "temporary"))


def reference_of(test: Test) -> tuple[Path, str, bool]:
    """Where the reference is, what is compared to it, and whether it is
    stored compressed."""
    words = shlex.split(test.verify[-1])
    reference, output = words[-2], words[-1]
    if reference == "%t":
        return Path(shlex.split(test.verify[0])[-1]), output, True
    return Path(reference), output, False


def execute(test: Test, private: Path) -> tuple[str | None, float]:
    """Run the test in `private`; why it failed, if it did, and the seconds
    the program took."""
    relative = run_directory(test)
    shutil.copytree(test.directory / relative, private / relative)
    command = substitute(test.run, test, private, relative)
    start = time.monotonic()
    result = subprocess.run(
        ["bash", "-c", f"{{ {command} ; }} > {private / 'output'} 2>&1"],  # noqa: S607 - tools of the shell
        env=RUN_ENV,
        check=False,
    )
    seconds = time.monotonic() - start
    if result.returncode:
        return f"exit status {result.returncode}", seconds
    return None, seconds


def verify(test: Test, private: Path) -> str | None:
    relative = run_directory(test)
    for line in test.verify:
        result = subprocess.run(
            ["bash", "-c", substitute(line, test, private, relative)],  # noqa: S607 - tools of the shell
            capture_output=True,
            text=True,
            errors="replace",
            env=RUN_ENV,
            check=False,
        )
        if result.returncode:
            lines = (result.stdout + result.stderr).splitlines()
            return f"`{line}` failed: " + " | ".join(lines[:4])[:300]
    return None


def output_file(test: Test, private: Path) -> Path:
    _, output, _ = reference_of(test)
    return Path(substitute(output, test, private, run_directory(test)))


def update(test: Test, private: Path) -> None:
    reference, _, compressed = reference_of(test)
    output = output_file(test, private)
    reference.parent.mkdir(parents=True, exist_ok=True)
    if compressed:
        subprocess.run(
            ["zstd", "-19", "-q", "-f", "-o", str(reference), str(output)],  # noqa: S607 - tools of the shell
            check=True,
        )
    else:
        shutil.copyfile(output, reference)


def check(test: Test, runs: int, write: bool) -> tuple[str | None, float]:
    """Why the test failed, or None, and the seconds of its first run."""
    first: bytes | None = None
    seconds = 0.0
    for index in range(runs):
        with tempfile.TemporaryDirectory(prefix="spec-") as name:
            private = Path(name)
            error, elapsed = execute(test, private)
            if error is not None:
                return error, elapsed
            if index == 0:
                seconds = elapsed
                if write:
                    update(test, private)
            data = output_file(test, private).read_bytes()
            if first is not None and data != first:
                return f"run {index + 1} printed something else than run 1", seconds
            first = data
            error = verify(test, private)
            if error is not None:
                return error, seconds
    return None, seconds


def configure(build: Path, cc: str, cflags: str, spec: Path) -> None:
    # As scripts/bench.py builds: a Nix compiler wrapper would otherwise add
    # hardening and drop -march=native.
    environment = {
        **os.environ,
        "NIX_HARDENING_ENABLE": "",
        "NIX_ENFORCE_NO_NATIVE": "0",
    }
    subprocess.run(
        [  # noqa: S607 - tools of the shell
            "cmake",
            "-G",
            "Ninja",
            f"-DCMAKE_C_COMPILER={cc}",
            f"-DCMAKE_C_FLAGS={cflags}",
            # A build type without flags of its own: --cflags replace -O2.
            f"-DCMAKE_BUILD_TYPE={'Flags' if cflags else 'Release'}",
            "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
            f"-DSPEC2006_REDIST_ROOT={spec}",
            "-S",
            str(SOURCE),
            "-B",
            str(build),
        ],
        check=True,
        env=environment,
        stdout=subprocess.DEVNULL,
    )
    subprocess.run(["ninja", "-C", str(build)], check=True, env=environment)  # noqa: S607 - tools of the shell


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("build", type=Path, help="the configured build directory")
    parser.add_argument("filters", nargs="*", help="substrings of test names")
    parser.add_argument("--cc", help="configure and build with this compiler first")
    parser.add_argument("--cflags", default="", help="more flags for --cc")
    parser.add_argument("--spec", type=Path, default=DEFAULT_SPEC)
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--update", action="store_true")
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    args = parser.parse_args()
    build = args.build.expanduser().resolve()
    if args.cc:
        configure(build, args.cc, args.cflags, args.spec.expanduser().resolve())
    tests = [read_test(path, build) for path in sorted(build.rglob("*.test"))]
    if args.filters:
        tests = [t for t in tests if any(f in t.name for f in args.filters)]
    if not tests:
        raise SystemExit(f"no tests below {build}")
    with ThreadPoolExecutor(args.jobs) as pool:
        results = list(
            pool.map(functools.partial(check, runs=args.runs, write=args.update), tests)
        )
    failed = 0
    for test, (error, seconds) in zip(tests, results, strict=True):
        status = "ok" if error is None else f"FAIL: {error}"
        print(f"{test.name:40} {seconds:8.2f} s  {status}")
        failed += error is not None
    print(f"{len(tests) - failed} of {len(tests)} passed", file=sys.stderr)
    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
