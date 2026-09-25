from __future__ import annotations

import pytest

from llvm_ir.target import ObjectFormat, recommended_object_format


@pytest.mark.parametrize(
    ("triple", "expected"),
    [
        (b"", ObjectFormat.ELF),
        (b"x86_64-unknown-linux-gnu", ObjectFormat.ELF),
        (b"x86_64-apple-darwin25.0.0", ObjectFormat.MACHO),
        (b"x86_64-apple-macosx11.0.0", ObjectFormat.MACHO),
        (b"x86_64-pc-windows-msvc", ObjectFormat.COFF),
        (b"x86_64-w64-windows-gnu", ObjectFormat.COFF),
    ],
)
def test_recommended_object_format(triple: bytes, expected: ObjectFormat) -> None:
    assert recommended_object_format(triple) is expected
