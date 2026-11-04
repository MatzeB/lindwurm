"""The parser rejects what LLVM 23's parser rejects: attribute words LLVM
does not know."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_parse.parser import parse


def _errors(source: str, capsys: pytest.CaptureFixture[str]) -> list[str]:
    module = parse(StringIO(source))
    errors = capsys.readouterr().err.splitlines()
    assert (module is None) == bool(errors)
    return errors


@pytest.mark.parametrize(
    ("source", "error"),
    [
        (
            "declare void @f(ptr brand_new_attribute)",
            "line 1: Expected ',', got 'brand_new_attribute'",
        ),
        (
            "declare void @f() brand_new_attribute",
            "line 1: Expected global, got 'brand_new_attribute'",
        ),
        (
            "attributes #0 = { brand_new_attribute }",
            "line 1: Expected '}', got 'brand_new_attribute'",
        ),
        (
            "declare void @g()\n"
            "define void @f() {\n"
            "  call void @g() brand_new_attribute\n"
            "  ret void\n"
            "}",
            "line 3: Expected instruction, got 'brand_new_attribute'",
        ),
    ],
)
def test_unknown_attribute_word(
    source: str, error: str, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _errors(source, capsys)[0] == error


def test_attribute_without_keyword(capsys: pytest.CaptureFixture[str]) -> None:
    source = "declare void @f(ptr initializes((0, 4)) dead_on_return) flatten"
    assert _errors(source, capsys) == []
