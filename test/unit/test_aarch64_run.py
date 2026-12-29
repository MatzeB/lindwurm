"""AArch64 programs linked and run under QEMU by scripts/aarch64_run.py.

They need the flake's `aarch64` shell and skip elsewhere. The inputs are
compiled by llc for now; they stay below test/unit/, out of reach of the
tests that compile every module of test/ for x86.
"""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]
INPUTS = Path(__file__).resolve().parent / "aarch64_run"


def _load() -> ModuleType:
    path = ROOT / "scripts" / "aarch64_run.py"
    spec = importlib.util.spec_from_file_location("aarch64_run", path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


aarch64_run = _load()
TOOLS = aarch64_run.tools()
needs_tools = pytest.mark.skipif(
    TOOLS is None or TOOLS.llc is None,
    reason="needs the cross tools of `nix develop .#aarch64`",
)


@needs_tools
@pytest.mark.parametrize("dynamic", [False, True])
def test_leaf_function(tmp_path: Path, dynamic: bool) -> None:
    program = tmp_path / "leaf"
    inputs = [INPUTS / "leaf_check.ll", INPUTS / "leaf.ll"]
    aarch64_run.link(TOOLS, inputs, program, dynamic=dynamic)
    result = aarch64_run.run(TOOLS, program)
    assert result.returncode == 0, result.stdout.decode()


@needs_tools
def test_hello_world(tmp_path: Path) -> None:
    program = tmp_path / "hello"
    aarch64_run.link(TOOLS, [INPUTS / "hello.ll"], program)
    result = aarch64_run.run(TOOLS, program)
    assert (result.returncode, result.stdout) == (0, b"hello, aarch64 64\n")


def test_tools_absent(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("LINDWURM_AARCH64_LINUX_CC", raising=False)
    assert aarch64_run.tools() is None
