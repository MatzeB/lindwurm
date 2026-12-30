"""The eight-bit FMOV immediate of aarch64/operands.py."""

from __future__ import annotations

import struct

import pytest

from aarch64.operands import encode_fp_immediate, fp_immediate_value


def _bits(value: float, width: int) -> int:
    if width == 32:
        return struct.unpack("<I", struct.pack("<f", value))[0]
    return struct.unpack("<Q", struct.pack("<d", value))[0]


@pytest.mark.parametrize("width", [32, 64])
def test_every_immediate_round_trips(width: int) -> None:
    for imm in range(256):
        assert encode_fp_immediate(_bits(fp_immediate_value(imm), width), width) == imm


@pytest.mark.parametrize(
    ("value", "imm"),
    [
        (1.0, 0x70),
        (2.0, 0x00),
        (0.125, 0x40),
        (31.0, 0x3F),
        (-0.5, 0xE0),
        (0.1, None),
        (0.0, None),
        (32.0, None),
        (0.0625, None),
        (1.03125, None),
    ],
)
@pytest.mark.parametrize("width", [32, 64])
def test_examples(value: float, imm: int | None, width: int) -> None:
    assert encode_fp_immediate(_bits(value, width), width) == imm
