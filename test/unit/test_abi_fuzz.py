"""A few fixed cases of scripts/abi_fuzz.py, and that a case repeats."""

from __future__ import annotations

import importlib.util
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "abi_fuzz.py"


def _run(*arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *arguments],
        capture_output=True,
        text=True,
        check=False,
    )


def _has_llc_23() -> bool:
    """preserve_none differs between versions of LLVM (doc/abi_fuzz.md)."""
    llc = shutil.which("llc")
    if sys.platform != "linux" or llc is None or shutil.which("cc") is None:
        return False
    version = subprocess.run([llc, "--version"], capture_output=True, text=True)
    return re.search(r"LLVM version 23\.", version.stdout) is not None


@pytest.mark.skipif(not _has_llc_23(), reason="needs llc 23 and a C compiler")
def test_callers_and_callees_agree_with_llc() -> None:
    result = _run("--seed", "1", "--cases", "12", "--cpu", "x86-64")
    assert result.returncode == 0, result.stdout + result.stderr
    counts = dict(re.findall(r"^ran (\S+): (\d+)$", result.stdout, re.MULTILINE))
    # Refusals must not have left nothing to compare.
    assert int(counts["our->llc"]) >= 4 and int(counts["llc->our"]) >= 4


def _has_aarch64_tools() -> bool:
    """The cross tools of scripts/aarch64_run.py, in the flake's `aarch64`
    shell."""
    path = ROOT / "scripts" / "aarch64_run.py"
    spec = importlib.util.spec_from_file_location("aarch64_run", path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module.tools() is not None


@pytest.mark.skipif(
    not _has_llc_23() or not _has_aarch64_tools(),
    reason="needs llc 23 and the AArch64 cross tools",
)
def test_aarch64_callers_and_callees_agree_with_llc() -> None:
    result = _run("--seed", "1", "--cases", "12", "--cpu", "neoverse-v2")
    assert result.returncode == 0, result.stdout + result.stderr
    counts = dict(re.findall(r"^ran (\S+): (\d+)$", result.stdout, re.MULTILINE))
    assert int(counts["our->llc"]) >= 6 and int(counts["llc->our"]) >= 6


def test_aarch64_cases_follow_from_their_number(tmp_path: Path) -> None:
    for name in ("all", "one"):
        numbers = ["--cases", "4"] if name == "all" else ["--case", "3"]
        result = _run(
            *numbers,
            "--cpu",
            "neoverse-v2",
            "--emit-only",
            "--keep",
            str(tmp_path / name),
        )
        assert result.returncode == 0, result.stderr
    modules = sorted((tmp_path / "one").rglob("call*3.ll"))
    assert modules
    for module in modules:
        other = tmp_path / "all" / module.relative_to(tmp_path / "one")
        assert module.read_text() == other.read_text()
        assert 'target triple = "aarch64-unknown-linux-gnu"' in module.read_text()


def test_a_case_follows_from_its_number(tmp_path: Path) -> None:
    for name in ("all", "one"):
        numbers = ["--cases", "4"] if name == "all" else ["--case", "3"]
        result = _run(*numbers, "--emit-only", "--keep", str(tmp_path / name))
        assert result.returncode == 0, result.stderr
    modules = sorted((tmp_path / "one").rglob("call*3.ll"))
    assert modules
    for module in modules:
        other = tmp_path / "all" / module.relative_to(tmp_path / "one")
        assert module.read_text() == other.read_text()
