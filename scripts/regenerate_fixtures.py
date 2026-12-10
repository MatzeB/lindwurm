#!/usr/bin/env python3
"""Regenerate the stored Python outputs under `tests/fixtures/` where Rust's output equals Python's.

    python/.venv/bin/python scripts/regenerate_fixtures.py

After a pin move, `cargo test` compares Rust with outputs Python made at the old pin. This runs
Python's and Rust's `cg_test` on each fixture input: where both agree and the stored output
differs, the stored output is rewritten. Where they disagree, or Python fails, the fixture is
left as it is and reported; that is a port difference to fix, not a fixture to update.

Covers `tests/fixtures/llvm2mir`, the call-rewrite directories and the `mir_passes` directories
`tests/compiler/mir_passes.rs` checks (with their `--print-analysis` names). Run
`cargo build --bin cg_test` first.
"""

import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from llvm2mir_compare import BIN, ROOT, check_binary  # noqa: E402

FIXTURES = ROOT / "tests/fixtures"
REWRITES = [
    ("rewrite", "x86.isel.call_rewrites.x86_rewrite_libcalls"),
    ("rewrite_memory", "x86.isel.call_rewrites.x86_rewrite_memory_calls"),
    ("rewrite_tail", "isel.tail_returns.duplicate_returns_for_tail_calls"),
]


def jobs() -> list[tuple[list[str], Path, Path]]:
    """The cg_test arguments, input and stored output of each fixture."""
    found = []
    for path in sorted((FIXTURES / "llvm2mir").glob("*.ll")):
        found.append((["--stop-after=isel.llvm2mir.llvm2mir"], path, path.with_suffix(".mi")))
    for directory, stage in REWRITES:
        for path in sorted((FIXTURES / directory).glob("*.ll")):
            found.append(([f"--stop-after={stage}"], path, path.with_suffix(".mi")))
    checks = (ROOT / "tests/compiler/mir_passes.rs").read_text()
    for match in re.finditer(
        r'check(?:_with)?\(\s*"([^"]+)",\s*"([^"]*)",\s*(?:&\[([^\]]*)\],\s*)?\d+', checks
    ):
        directory, stage, analyses = match.groups()
        arguments = [f"--run-pass={stage}"]
        if analyses:
            arguments.append("--print-analysis=" + ",".join(re.findall(r'"([^"]+)"', analyses)))
        for path in sorted((FIXTURES / "mir_passes" / directory).glob("*.in.mi")):
            found.append((arguments, path, path.with_name(path.name.replace(".in.mi", ".out.mi"))))
    return found


def main() -> None:
    check_binary()
    python_repo = ROOT / "python"
    found = jobs()
    updated = unequal = 0
    for arguments, path, stored in found:
        name = path.relative_to(ROOT)
        python = subprocess.run(
            [python_repo / ".venv/bin/python", "cg_test.py", *arguments, path],
            capture_output=True, text=True, errors="surrogateescape", cwd=python_repo,
        )
        rust = subprocess.run(
            [BIN, *arguments, name], capture_output=True, text=True, errors="surrogateescape", cwd=ROOT
        )
        if python.returncode != 0:
            last = python.stderr.strip().splitlines()[-1:] or [""]
            print(f"PYTHON FAILS {name}: {last[0]}")
            unequal += 1
        elif python.stdout != rust.stdout:
            print(f"DIFFERS {name}")
            unequal += 1
        elif stored.read_text() != python.stdout:
            stored.write_text(python.stdout)
            updated += 1
    print(f"{len(found)} fixtures; {updated} updated; {unequal} where Rust and Python disagree")
    sys.exit(1 if unequal else 0)


if __name__ == "__main__":
    main()
