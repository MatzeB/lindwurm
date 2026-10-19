from __future__ import annotations

import importlib.util
import sys
from pathlib import Path
from types import ModuleType


def _load() -> ModuleType:
    path = Path(__file__).resolve().parents[2] / "scripts" / "static_diff.py"
    spec = importlib.util.spec_from_file_location("static_diff", path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


static_diff = _load()

ASM = """\
\t.text
\t.globl\tf
\t.type\tf,@function
f:
\t.cfi_startproc
\tmovq\t%rdi, 8(%rsp)
\tjmp\t.LBB0_2
.LBB0_2:
\taddq\t$1, %rax
\tretq
.Lfunc_end0:
\t.size\tf, .Lfunc_end0-f
\t.type\tg,@function
g:
\tretq
.Lfunc_end1:
\t.data
table:
\t.quad\t0
"""


def test_function_stats_counts_each_function() -> None:
    stats = static_diff.function_stats(ASM)
    assert set(stats) == {"f", "g"}
    f = stats["f"]
    assert (f.insts, f.rsp, f.jmp) == (4, 1, 1)
    assert f.opcodes["retq"] == 1
    assert stats["g"].insts == 1


def test_program_stats_tells_static_functions_apart(tmp_path: Path) -> None:
    (tmp_path / "a.s").write_text(ASM)
    (tmp_path / "b.s").write_text(
        ASM.replace("\tretq\n.Lfunc_end0", "\tretq\n\tretq\n.Lfunc_end0")
    )
    stats = static_diff.program_stats([tmp_path / "a.s", tmp_path / "b.s"])
    assert stats["a.s:f"].insts == 4
    assert stats["b.s:f"].insts == 5


def test_report_ranks_changed_functions() -> None:
    a = {"p": static_diff.function_stats(ASM)}
    b = {
        "p": static_diff.function_stats(
            ASM.replace("\tretq\n.Lfunc_end1", "\tnop\n\tretq\n.Lfunc_end1")
        )
    }
    lines: list[str] = []
    static_diff.report("a", a, "b", b, a, write=lines.append)
    text = "\n".join(lines)
    assert "1 functions differ (1 longer, 0 shorter)" in text
    assert any(line.split()[:1] == ["+1"] and line.endswith("  g") for line in lines)
    assert "+1  nop (0 -> 1)" in text
