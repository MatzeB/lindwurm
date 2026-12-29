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


def test_traceback_frames_do_not_count() -> None:
    """A refusal compares by its exception and message, and by what came
    before the traceback, not by the frames, which move with the code."""
    base = _outcome(
        1,
        b"warning: odd\nTraceback (most recent call last):\n"
        b'  File "<root>/x86/a.py", line 10, in f\n    g()\n    ^^^\n'
        b"ValueError: no\nsecond line of the message\n",
    )
    new = _outcome(
        1,
        b"warning: odd\nTraceback (most recent call last):\n"
        b'  File "<root>/x86/b.py", line 11, in h\n    g()\n'
        b"ValueError: no\nsecond line of the message\n",
    )
    assert base.same(new)
    other = _outcome(1, new.error.replace(b"second", b"other"))
    assert not base.same(other)
    warned = _outcome(1, new.error.replace(b"odd", b"even"))
    assert not base.same(warned)


def test_both_roots_replaced_on_both_sides() -> None:
    """Each side names NEW's inputs; a root that begins the other root is
    replaced after it."""
    base, new = Path("/home/u/dev/lindwurm"), Path("/home/u/dev/lindwurm_claude_2")
    text = b"/home/u/dev/lindwurm_claude_2/test/x.ll and /home/u/dev/lindwurm/x86/a.py"
    expected = b"<root>/test/x.ll and <root>/x86/a.py"
    assert checkout_compare.replace_roots(text, (base, new)) == expected
    assert checkout_compare.replace_roots(text, (new, base)) == expected
