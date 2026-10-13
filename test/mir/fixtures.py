"""Explicit target setup for unit tests of target-independent MIR fragments.

Production parse_mir accepts complete files only. Fragment tests prepend the
same concrete x86 target declarations as the handwritten .mir test inputs.
"""

from __future__ import annotations

from io import StringIO
from typing import TextIO

from mir.mifunction import MIFunction
from mir.print import print_target
from x86.parse import parse_mir
from x86.print import print_context
from x86.target_info import effective_target


def parse_mir_fragment(stream: TextIO) -> list[MIFunction]:
    text = stream.read()
    first = next(
        (
            line.strip()
            for line in text.splitlines()
            if line.strip() and not line.lstrip().startswith("//")
        ),
        "",
    )
    if not first.startswith("target "):
        out = StringIO()
        print_target(print_context(out), effective_target())
        text = out.getvalue() + text
    return parse_mir(StringIO(text))
