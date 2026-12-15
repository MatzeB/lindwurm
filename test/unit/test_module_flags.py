"""A module flag key appears once in `!llvm.module.flags`, as LLVM's verifier
requires, except for `Require` entries."""

from __future__ import annotations

import io

from llvm_parse.parser import parse

HEADER = 'target triple = "x86_64-unknown-linux-gnu"\n'


def _errors(flags: str) -> list[str]:
    errors: list[str] = []
    parse(io.StringIO(HEADER + flags), errors=errors)
    return errors


def test_duplicate_key_rejected() -> None:
    # clang's pipeline run again on its own output adds a second CG Profile.
    errors = _errors(
        "!llvm.module.flags = !{!0, !1}\n"
        '!0 = !{i32 5, !"CG Profile", !2}\n'
        '!1 = !{i32 5, !"CG Profile", !2}\n'
        "!2 = distinct !{}\n"
    )
    assert errors == [
        'Duplicate module flag "CG Profile": module flag identifiers must be '
        "unique (or of 'require' type)"
    ]


def test_duplicate_across_named_metadata() -> None:
    errors = _errors(
        "!llvm.module.flags = !{!0}\n"
        "!llvm.module.flags = !{!1}\n"
        '!0 = !{i32 1, !"PIC Level", i32 2}\n'
        '!1 = !{i32 1, !"PIC Level", i32 2}\n'
    )
    assert len(errors) == 1 and '"PIC Level"' in errors[0]


def test_require_may_repeat() -> None:
    assert not _errors(
        "!llvm.module.flags = !{!0, !1, !2}\n"
        '!0 = !{i32 1, !"foo", i32 1}\n'
        '!1 = !{i32 3, !"foo", !3}\n'
        '!2 = !{i32 3, !"foo", !3}\n'
        '!3 = !{!"foo", i32 1}\n'
    )
