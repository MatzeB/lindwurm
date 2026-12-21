#!/usr/bin/env python3
"""Check that the compiler's output does not depend on hash order.

    python scripts/determinism_check.py [FILE.ll | DIR]... [--seeds N]
        [--sample K --corpus DIR] [--keep DIR] [-- DRIVER-OPTION...]

Runs `cg_test.py` on each input once as a baseline (`PYTHONHASHSEED=0`) and
once per seed with `LLPARSE_HASH_SEED` and `PYTHONHASHSEED` set to it: the
first gives every identity hash of our classes another seeded order
(llvm_ir/identity.py), the second does the same for strings and what hashes
by them. Each run's assembly, exit status and last error line must equal the
baseline's. Without inputs it takes every `.ll` below test/ except
test/unit/; `--sample K --corpus DIR` adds every K-th `.ll` of DIR in name
order. Options after `--` go to cg_test.py. It runs one compile at a time
and prints a line per input that differs and a count at the end; `--keep`
writes the differing outputs there. doc/determinism.md says what it finds.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


@dataclass(slots=True, frozen=True)
class Outcome:
    """What one compile printed: its assembly and how it ended. In bytes, as
    names and strings in assembly need not be UTF-8."""

    status: int
    output: bytes
    error: bytes

    def digest(self) -> str:
        return hashlib.sha256(self.text()).hexdigest()

    def text(self) -> bytes:
        return b"; %d %b\n%b" % (self.status, self.error, self.output)


def compile_once(path: Path, seed: int | None, options: list[str]) -> Outcome:
    env = dict(os.environ)
    env.pop("LLPARSE_HASH_SEED", None)
    env["PYTHONHASHSEED"] = str(seed or 0)
    if seed is not None:
        env["LLPARSE_HASH_SEED"] = str(seed)
    result = subprocess.run(
        [sys.executable, str(ROOT / "cg_test.py"), str(path), *options],
        capture_output=True,
        env=env,
        check=False,
    )
    lines = result.stderr.strip().splitlines()
    return Outcome(result.returncode, result.stdout, lines[-1] if lines else b"")


def inputs(arguments: list[str], corpus: Path | None, sample: int) -> list[Path]:
    paths: list[Path] = []
    for argument in arguments or [str(ROOT / "test")]:
        path = Path(argument)
        if path.is_dir():
            paths.extend(sorted(p for p in path.rglob("*.ll") if "unit" not in p.parts))
        else:
            paths.append(path)
    if corpus is not None and sample > 0:
        paths.extend(sorted(corpus.glob("*.ll"))[::sample])
    return paths


def check(path: Path, seeds: int, options: list[str], keep: Path | None) -> bool:
    """Whether every seed's compile of `path` equals the baseline."""
    baseline = compile_once(path, None, options)
    differing: list[int] = []
    for seed in range(1, seeds + 1):
        outcome = compile_once(path, seed, options)
        if outcome.digest() == baseline.digest():
            continue
        differing.append(seed)
        if keep is not None:
            keep.mkdir(parents=True, exist_ok=True)
            for name, kept in (("0", baseline), (str(seed), outcome)):
                target = keep / f"{path.stem}.{name}.s"
                target.write_bytes(kept.text())
    if differing:
        print(f"{path}: differs with seeds {differing}", flush=True)
    return not differing


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__.split("\n\n")[0],
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("inputs", nargs="*", help="files or directories")
    parser.add_argument("--seeds", type=int, default=3, help="seeds to try")
    parser.add_argument("--corpus", type=Path, help="directory of .ll files")
    parser.add_argument("--sample", type=int, default=0, help="every K-th")
    parser.add_argument("--keep", type=Path, help="write differing outputs here")
    argv = sys.argv[1:]
    split = argv.index("--") if "--" in argv else len(argv)
    args = parser.parse_args(argv[:split])
    options = argv[split + 1 :]
    paths = inputs(args.inputs, args.corpus, args.sample)
    failures = sum(not check(path, args.seeds, options, args.keep) for path in paths)
    print(f"{failures} of {len(paths)} inputs differ under {args.seeds} seeds")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
