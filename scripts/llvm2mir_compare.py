#!/usr/bin/env python3
"""Compare the Rust `cg_test` generic MIR with Python's for the `.ll` files of the llparse tests.

    scripts/llvm2mir_compare.py WORKDIR [--python-repo ~/dev/llparse] [--refresh] [files...]

WORKDIR holds the oracle (`oracle/`: Python's `cg_test.py --stop-after=isel.llvm2mir.llvm2mir`
output, made on first use or with --refresh), the Rust output (`rust/`) and `results.txt`. Each
file is `exact`, `names` (equal up to the names of values and blocks), `diff` or `error`.
Run `cargo build --bin cg_test` first.
"""

import argparse
import collections
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN = ROOT / "target/debug/cg_test"


def normalize(text: str) -> str:
    """Rename values and blocks by first appearance within each function."""
    parts = []
    for part in re.split(r"(?m)^(?=func @)", text):
        names: dict[str, str] = {}

        def rename(match: re.Match[str]) -> str:
            key = match.group(0)
            if key not in names:
                names[key] = key[0] + str(len(names))
            return names[key]

        parts.append(re.sub(r'[%^](?:"[^"]*"|[\w.$-]+)', rename, part))
    return "".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("workdir", type=Path)
    parser.add_argument("--python-repo", type=Path, default=Path.home() / "dev/llparse")
    parser.add_argument("--refresh", action="store_true", help="make the oracle again")
    parser.add_argument(
        "--stop-after", default="isel.llvm2mir.llvm2mir", help="the pass to compare the output after"
    )
    parser.add_argument(
        "--from-stage",
        help="run the pass on Python's output after this earlier stage (MIR input, --run-pass) "
        "instead of running the pipeline on the `.ll` file",
    )
    parser.add_argument("files", nargs="*", help="`.ll` paths relative to the Python repo")
    args = parser.parse_args()
    repo = args.python_repo
    files = args.files or sorted(
        str(p.relative_to(repo)) for p in (repo / "test").rglob("*.ll")
    )
    suffix = "" if args.stop_after == "isel.llvm2mir.llvm2mir" else "-" + args.stop_after.rsplit(".", 1)[-1]
    def suffix_of(stage: str) -> str:
        return "" if stage == "isel.llvm2mir.llvm2mir" else "-" + stage.rsplit(".", 1)[-1]

    from_leaf = "-from-" + args.from_stage.rsplit(".", 1)[-1] if args.from_stage else ""
    oracle = args.workdir / ("oracle" + suffix + from_leaf)
    rust = args.workdir / ("rust" + suffix + ("-from-" + args.from_stage.rsplit(".", 1)[-1] if args.from_stage else ""))
    source_dir = args.workdir / ("oracle" + suffix_of(args.from_stage)) if args.from_stage else None
    oracle.mkdir(parents=True, exist_ok=True)
    rust.mkdir(parents=True, exist_ok=True)

    def key(path: str) -> str:
        return path.replace("/", "__") + ".mi"

    def make_oracle(path: str) -> None:
        target = oracle / key(path)
        if target.exists() and not args.refresh:
            return
        if source_dir is not None:
            # Python on the same MIR input, running just the pass.
            given = source_dir / key(path)
            if not given.exists() or not given.read_text():
                target.write_text("")
                return
            command = [repo / ".venv/bin/python", "cg_test.py", f"--run-pass={args.stop_after}", str(given)]
        else:
            command = [repo / ".venv/bin/python", "cg_test.py", f"--stop-after={args.stop_after}", path]
        result = subprocess.run(command, cwd=repo, capture_output=True, text=True, timeout=300)
        target.write_text(result.stdout if result.returncode == 0 else "")

    def compare(path: str) -> tuple[str, str, str]:
        want = (oracle / key(path)).read_text()
        if not want:
            return path, "skipped", "Python fails"
        if source_dir is not None:
            if not (source_dir / key(path)).read_text():
                return path, "skipped", "Python fails"
            command = [BIN, f"--run-pass={args.stop_after}", str(source_dir / key(path))]
        else:
            command = [BIN, f"--stop-after={args.stop_after}", path]
        result = subprocess.run(command, cwd=repo, capture_output=True, text=True, timeout=300)
        (rust / key(path)).write_text(result.stdout)
        if result.returncode != 0:
            return path, "error", (result.stderr.strip().splitlines() or [""])[0][:100]
        if result.stdout == want:
            return path, "exact", ""
        if normalize(result.stdout) == normalize(want):
            return path, "names", ""
        return path, "diff", ""

    with ThreadPoolExecutor(8) as pool:
        list(pool.map(make_oracle, files))
        results = list(pool.map(compare, files))
    counts = collections.Counter(status for _, status, _ in results)
    print(dict(counts))
    for message, count in collections.Counter(m for _, s, m in results if s == "error").most_common(15):
        print(f"{count:4} {message}")
    (args.workdir / ("results" + suffix + ("-from-" + args.from_stage.rsplit(".", 1)[-1] if args.from_stage else "") + ".txt")).write_text(
        "".join(f"{status} {path} {message}\n" for path, status, message in results)
    )
    sys.exit(0 if counts["exact"] + counts["skipped"] == len(results) else 1)


if __name__ == "__main__":
    main()
