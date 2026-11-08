"""Every LLVM module among the tests prints the same after parsing it again.

This parses and prints in-process: starting `llvm_parse.parser` twice for each
of hundreds of modules made the sweep the longest test of the suite.
"""

from __future__ import annotations

from io import StringIO
from pathlib import Path
from typing import TextIO

from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module

TEST_DIRECTORY = Path(__file__).parents[1]


def _printed(stream: TextIO) -> str | None:
    module = parse(stream)
    if module is None:
        return None
    output = StringIO()
    print_module(print_context(output, module), module)
    return output.getvalue()


def test_print_roundtrip() -> None:
    modules = sorted(
        path
        for path in TEST_DIRECTORY.rglob("*.ll")
        if "unit" not in path.relative_to(TEST_DIRECTORY).parts
    )
    # Guards against a glob that silently finds (almost) nothing.
    assert len(modules) >= 20
    failures = []
    for path in modules:
        with path.open(encoding="utf-8") as stream:
            first = _printed(stream)
        if first is None:
            failures.append(f"{path}: parse failed")
            continue
        second = _printed(StringIO(first))
        if second is None:
            failures.append(f"{path}: reparse failed")
        elif second != first:
            failures.append(f"{path}: differs")
    assert not failures, "\n".join(failures)
