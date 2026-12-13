"""Chains of merges longer than Python's default recursion limit allows
analyses to follow, compiled by the entry points as a user runs them."""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).parents[2]


def _chain(steps: int) -> str:
    """A loop whose address is a sum of `steps` conditional terms, each added to
    the merge before it."""
    total = "%narrow"
    lines: list[str] = []
    for i in range(steps):
        lines += [
            f"  %b{i} = load volatile i1, ptr %p",
            f"  br i1 %b{i}, label %t{i}, label %s{i + 1}",
            f"t{i}:",
            f"  %w{i} = add nsw i32 {total}, 1",
            f"  br label %s{i + 1}",
            f"s{i + 1}:",
            f"  %y{i} = phi i32 [ %w{i}, %t{i} ], [ {total}, %s{i} ]",
        ]
        total = f"%y{i}"
    return "\n".join(
        [
            'target triple = "x86_64-unknown-linux-gnu"',
            "define void @f(ptr %p, i64 %n, ptr %q) {",
            "entry:",
            "  br label %loop",
            "loop:",
            "  %i = phi i64 [ 0, %entry ], [ %next, %end ]",
            "  %narrow = trunc nsw i64 %i to i32",
            "  br label %s0",
            "s0:",
            *lines,
            "  br label %end",
            "end:",
            f"  %wide = sext i32 {total} to i64",
            "  %address = getelementptr inbounds i32, ptr %q, i64 %wide",
            "  store i32 0, ptr %address",
            "  %next = add nuw nsw i64 %i, 1",
            "  %stop = icmp eq i64 %next, %n",
            "  br i1 %stop, label %exit, label %loop",
            "exit:",
            "  ret void",
            "}",
            "",
        ]
    )


@pytest.mark.parametrize("script", ["cg_test.py", "llpc_backend.py"])
def test_long_chains_compile(tmp_path: Path, script: str) -> None:
    source = tmp_path / "chain.ll"
    source.write_text(_chain(600))
    output = tmp_path / "chain.s"
    options = ["-S"] if script == "llpc_backend.py" else []
    result = subprocess.run(
        [sys.executable, ROOT / script, *options, "-o", output, source],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr[-2000:]
    assert "f:" in output.read_text()
