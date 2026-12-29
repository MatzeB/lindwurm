"""scripts/checkout_compare.py and scripts/import_report.py."""

from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
from types import ModuleType
from typing import Any

ROOT = Path(__file__).resolve().parents[2]


def _load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / f"{name}.py")
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


checkout_compare = _load("checkout_compare")
import_report = _load("import_report")


def _outcome(status: int, error: bytes) -> Any:
    return checkout_compare.Outcome(status, b"", error, 0.0)


def test_refusals_and_crashes() -> None:
    refusal = _outcome(1, b"Traceback (most recent call last):\nValueError: no\n")
    assert not refusal.crashed()
    crash = _outcome(1, b"Traceback (most recent call last):\nKeyError: 3\n")
    assert crash.crashed()
    assert _outcome(-11, b"").crashed()
    assert "time limit" in _outcome(-14, b"").summary()
    assert not _outcome(0, b"").crashed()


def _checkout(path: Path, text: str) -> None:
    for directory in checkout_compare.GENERATED:
        (path / directory).mkdir(parents=True)
    (path / "x86/gen/registers.py").write_text(text)


def test_generated_files(tmp_path: Path) -> None:
    base, new = tmp_path / "base", tmp_path / "new"
    _checkout(base, "a = 1\n")
    _checkout(new, "a = 1\n")
    report = checkout_compare.Report()
    checkout_compare.compare_generated(base, new, report)
    assert report.differences == []
    (new / "x86/gen/registers.py").write_text("a = 2\n")
    (new / "llvm_ir/gen/intrinsics.py").write_text("")
    checkout_compare.compare_generated(base, new, report)
    assert report.differences == [
        "generated: x86/gen/registers.py differs",
        "generated: llvm_ir/gen/intrinsics.py not in base",
    ]


def test_identical_checkouts_compare_equal(tmp_path: Path) -> None:
    """The same checkout twice, through the compile servers, on one test
    input and one refused by design."""
    inputs = [
        ROOT / "test/x86/emit/global_data_check.ll",
        ROOT / "test/x86/calls/calling_convention_reject.ll",
    ]
    keep = tmp_path / "keep"
    arguments = [str(ROOT), str(ROOT), "--only", "passes", "--only", "asm"]
    for path in inputs:
        arguments += ["--input", str(path)]
    assert checkout_compare.main([*arguments, "--keep", str(keep)]) == 0
    assert not keep.exists()


def test_mir_parser_loads_no_instruction_tables() -> None:
    loaded = import_report.loaded_modules("mir_parse.parse")
    assert "mir_parse.parse" in loaded
    assert "x86.gen.instructions" not in loaded
