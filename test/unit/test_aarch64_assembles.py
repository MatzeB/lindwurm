"""The assembly that AArch64 .mi tests expect assembles with llvm-mc.

The .mi tests compare text only, so a form the assembler rejects (an
operand missing in a special case of the printer) would pass them. Each
`*_asm.mi` output block is assembled for its triple; a reference to a
local data label, whose data the blocks leave out, is not an error.
"""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path

import pytest

_TESTS = sorted((Path(__file__).parents[1] / "aarch64").glob("*_asm.mi"))
_MISSING_DATA = re.compile(r"Undefined temporary symbol \.L")


def _output(text: str) -> str:
    lines: list[str] = []
    inside = False
    for line in text.splitlines():
        if line.startswith("// ```output"):
            inside = True
        elif line.startswith("// ```"):
            inside = False
        elif inside and line.startswith("//"):
            lines.append(line.removeprefix("//").removeprefix(" "))
    return "\n".join(lines) + "\n"


@pytest.mark.parametrize("path", _TESTS, ids=[path.name for path in _TESTS])
def test_output_assembles(path: Path) -> None:
    mc = shutil.which("llvm-mc")
    if mc is None:
        pytest.skip("llvm-mc not found")
    text = path.read_text(encoding="utf-8")
    triple = re.search(r'target triple = "([^"]+)"', text)
    assert triple is not None
    result = subprocess.run(
        [
            mc,
            f"-triple={triple.group(1)}",
            "-mcpu=neoverse-v2",
            "-filetype=obj",
            "-o",
            "/dev/null",
        ],
        input=_output(text),
        text=True,
        capture_output=True,
        check=False,
    )
    errors = [
        line
        for line in result.stderr.splitlines()
        if "error:" in line and not _MISSING_DATA.search(line)
    ]
    assert not errors, "\n".join(errors[:5])
