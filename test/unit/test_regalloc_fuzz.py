"""A few fixed cases of each generator of scripts/regalloc_fuzz.py."""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "regalloc_fuzz.py"


def _run(*arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *arguments],
        capture_output=True,
        text=True,
        check=False,
    )


def _runs_haswell() -> bool:
    if sys.platform != "linux" or not shutil.which("llc") or not shutil.which("cc"):
        return False
    return (
        re.search(r"\bavx2\b", Path("/proc/cpuinfo").read_text(encoding="utf-8"))
        is not None
    )


@pytest.mark.skipif(not _runs_haswell(), reason="needs llc, cc and an AVX2 machine")
def test_fixed_cases_agree_with_llc(tmp_path: Path) -> None:
    result = _run("--cases", "3", "--jobs", "4", "--keep", str(tmp_path))
    assert result.returncode == 0, result.stdout + result.stderr
    assert "cases: 12\nllc rejects: 0\nrefusals: 0\nerrors: 0" in result.stdout


def test_a_case_follows_from_its_number(tmp_path: Path) -> None:
    for name, numbers in (("all", ["--cases", "3"]), ("one", ["--case", "2"])):
        result = _run(*numbers, "--emit-only", "--keep", str(tmp_path / name))
        assert result.returncode == 0, result.stderr
    modules = sorted((tmp_path / "one").glob("*.ll"))
    assert len(modules) == 4
    for module in modules:
        assert module.read_text() == (tmp_path / "all" / module.name).read_text()
