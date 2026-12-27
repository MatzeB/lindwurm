"""Diagnostics for malformed or unsupported inline asm alternatives."""

from __future__ import annotations

import pytest

from x86.inline_asm import InlineAsmError, parse_constraints


def test_column_count() -> None:
    with pytest.raises(InlineAsmError, match=r"'rm' has 1 alternatives, expected 2"):
        parse_constraints(b"=*r|m,rm")


def test_unsupported_columns() -> None:
    with pytest.raises(
        InlineAsmError, match=r"'u\|t' has no usable alternative: .* u; .* t"
    ):
        parse_constraints(b"u|t")
