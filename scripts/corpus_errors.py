#!/usr/bin/env python3
"""Run the Rust `cg_test` over a corpus of `.ll` files and keep a ledger of what fails.

    scripts/corpus_errors.py LEDGER_DIR [--corpus DIR] [--failing] [--jobs N] [--timeout S] [--bin PATH]

Every file is compiled to assembly (`--asm=full`). For each Rust failure, Python's `cg_test.py` runs
on the same file once and the outcome is kept in LEDGER_DIR/python-<revision>.json, so a file that
Python rejects too is not a Rust bug (`both`) and Python is not run again. The ledger holds

- `results.tsv`: status, file, Rust message, Python outcome of the last run (`rust-only` = Python
  succeeds: these are the ones to fix);
- `summary.txt`: the Rust-only failures grouped by message.

`--failing` runs only the files that failed in the last run (to check a fix quickly);
a full run starts from the corpus.
"""

import argparse
import collections
import json
import re
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PYTHON = ROOT / "python"


def normalize(message: str) -> str:
    message = re.sub(r"line: \d+", "line: N", message)
    # A parse error, as Python prints it.
    message = re.sub(r"\bline \d+:", "line N:", message)
    message = re.sub(r"0x[0-9A-Fa-f]+", "0xN", message)
    message = re.sub(r"[@%][A-Za-z_0-9.$\-]+", "@v", message)
    return message


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("ledger", type=Path)
    parser.add_argument("--corpus", type=Path, default=Path.home() / "dev/llparse_bench_ll")
    parser.add_argument("--failing", action="store_true", help="only the files that failed last time")
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--bin", type=Path, default=ROOT / "target/release/cg_test")
    parser.add_argument("--limit", type=int, help="only the first N files (sorted)")
    parser.add_argument("--only", help="with --failing: only the files whose Rust message matches this regex")
    parser.add_argument("--resume", action="store_true", help="continue an interrupted run")
    args = parser.parse_args()

    args.ledger.mkdir(parents=True, exist_ok=True)
    revision = subprocess.check_output(["git", "-C", str(PYTHON), "rev-parse", "--short=8", "HEAD"], text=True).strip()
    cache_path = args.ledger / f"python-{revision}.json"
    cache: dict[str, str] = json.loads(cache_path.read_text()) if cache_path.exists() else {}
    results_path = args.ledger / "results.tsv"

    if args.failing and results_path.exists():
        files = [
            line.split("\t")[1]
            for line in results_path.read_text().splitlines()
            if line
            and not line.startswith("ok\t")
            and (not args.only or re.search(args.only, line.split("\t")[2]))
        ]
    else:
        files = sorted(str(p) for p in args.corpus.rglob("*.ll"))
    if args.limit:
        files = files[: args.limit]

    def run_rust(path: str) -> tuple[str, str]:
        try:
            result = subprocess.run(
                [args.bin, "--asm=full", path],
                capture_output=True,
                text=True,
                errors="surrogateescape",
                timeout=args.timeout,
            )
        except subprocess.TimeoutExpired:
            return "timeout", f"timed out after {args.timeout}s"
        if result.returncode == 0:
            return "ok", ""
        lines = result.stderr.strip().splitlines() or ["exit " + str(result.returncode)]
        return "error", lines[0][:240]

    def python_outcome(path: str) -> str:
        if path in cache:
            return cache[path]
        try:
            result = subprocess.run(
                [PYTHON / ".venv/bin/python", "cg_test.py", "--asm=full", path],
                cwd=PYTHON,
                capture_output=True,
                text=True,
                errors="surrogateescape",
                timeout=args.timeout * 3,
            )
            if result.returncode == 0:
                outcome = "python-ok"
            else:
                last = (result.stderr.strip().splitlines() or ["exit"])[-1][:160]
                outcome = "both: " + last
        except subprocess.TimeoutExpired:
            outcome = "both: python timed out"
        cache[path] = outcome
        return outcome

    # Rows are appended as files finish; `--resume` continues an interrupted run (with the same
    # binary: the rows are not checked).
    partial_path = args.ledger / "partial.tsv"
    if not args.resume and partial_path.exists():
        partial_path.unlink()
    done: dict[str, tuple[str, str, str, str]] = {}
    if partial_path.exists():
        for line in partial_path.read_text().splitlines():
            row = tuple(line.split("\t"))
            if len(row) == 4:
                done[row[1]] = row
    lock = threading.Lock()
    finished = [0]

    def one(path: str) -> tuple[str, str, str, str]:
        if path in done:
            return done[path]
        status, message = run_rust(path)
        row = (status, path, "", "") if status == "ok" else (status, path, message, python_outcome(path))
        with lock:
            with partial_path.open("a") as partial:
                partial.write("\t".join(row) + "\n")
            finished[0] += 1
            if finished[0] % 200 == 0:
                cache_path.write_text(json.dumps(cache, indent=0))
                print(f"{finished[0]} files done", file=sys.stderr, flush=True)
        return row

    with ThreadPoolExecutor(args.jobs) as pool:
        results = list(pool.map(one, files))
    cache_path.write_text(json.dumps(cache, indent=0))
    partial_path.unlink(missing_ok=True)

    if args.failing and results_path.exists():
        # Keep the rows of the files that were not run again.
        again = {path for _, path, _, _ in results}
        kept = [
            tuple(line.split("\t")) for line in results_path.read_text().splitlines() if line.split("\t")[1] not in again
        ]
        results = [r for r in kept if len(r) == 4] + results
    results_path.write_text("".join("\t".join(r) + "\n" for r in sorted(results, key=lambda r: r[1])))

    counts = collections.Counter(status for status, *_ in results)
    rust_only = [r for r in results if r[0] != "ok" and r[3] == "python-ok"]
    both = [r for r in results if r[0] != "ok" and r[3] != "python-ok"]
    groups = collections.Counter(normalize(r[2]) for r in rust_only)
    lines = [
        f"python {revision}: {len(results)} files: {dict(counts)}; rust-only failures {len(rust_only)}, also failing in Python {len(both)}",
        "",
    ]
    for message, count in groups.most_common():
        lines.append(f"{count:5} {message}")
    (args.ledger / "summary.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    sys.exit(0 if not rust_only else 1)


if __name__ == "__main__":
    main()
