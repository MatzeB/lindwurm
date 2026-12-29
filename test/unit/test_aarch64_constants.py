"""AArch64 logical mask encodings and integer construction order."""

from __future__ import annotations

import pytest

from aarch64.constants import Move, materialize
from aarch64.gen import instructions as i
from aarch64.gen import registers as r
from aarch64.operands import (
    ImmediateOperand,
    LogicalImmediateOperand,
    decode_logical,
    encode_logical,
)
from mir.mioperation import ReadRegister, WriteRegister


@pytest.mark.parametrize(("width", "count"), [(32, 1302), (64, 5334)])
def test_logical_masks(width: int, count: int) -> None:
    masks = set()
    for encoding in range(8192):
        value = decode_logical(encoding, width)
        if value is not None:
            masks.add(value)
            canonical = encode_logical(value, width)
            assert canonical is not None
            assert decode_logical(canonical, width) == value
    assert len(masks) == count
    for invalid in (0, (1 << width) - 1, 1 << width, 5):
        assert encode_logical(invalid, width) is None
    assert encode_logical(0x80000001, 32) == 65


def test_integer_layouts() -> None:
    assert i.I_ORRXri.RES_Rd == WriteRegister("Rd", 0, r.CLS_GPR64sp)
    assert i.I_ORRXri.OP_Rn == ReadRegister("Rn", 0, r.CLS_GPR64)
    mask = i.I_ANDWri.OP_imm
    assert isinstance(mask, LogicalImmediateOperand)
    assert mask.accepts(60) and not mask.accepts(4096)
    assert i.I_MADDXrrr.OP_Ra == ReadRegister("Ra", 2, r.CLS_GPR64)
    for spec, width in (
        (i.I_SBFMWri.OP_imms, 32),
        (i.I_UBFMXri.OP_immr, 64),
        (i.I_EXTRXrri.OP_imm, 64),
    ):
        assert isinstance(spec, ImmediateOperand)
        assert spec.accepts(width - 1) and not spec.accepts(width)


def test_wide_moves() -> None:
    assert materialize(-1, 32) == (Move(i.I_MOVNWi, 0),)
    assert materialize(0xFFFF, 64) == (Move(i.I_MOVZXi, 0xFFFF),)
    assert materialize(0xFFFF12345678FFFF, 64) == (
        Move(i.I_MOVNXi, 0xA987, 16),
        Move(i.I_MOVKXi, 0x1234, 32),
    )
    assert materialize(0xABCD0000FFFF1122, 64) == (
        Move(i.I_MOVZXi, 0x1122),
        Move(i.I_MOVKXi, 0xFFFF, 16),
        Move(i.I_MOVKXi, 0xABCD, 48),
    )


def test_logical_base() -> None:
    assert materialize(0xFFFFFFFF, 64) == (Move(i.I_ORRXri, 4127),)
    assert materialize(0x123400FF00FF00FF, 64) == (
        Move(i.I_ORRXri, 39),
        Move(i.I_MOVKXi, 0x1234, 48),
    )
    assert materialize(0x123400FF567800FF, 64) == (
        Move(i.I_ORRXri, 39),
        Move(i.I_MOVKXi, 0x5678, 16),
        Move(i.I_MOVKXi, 0x1234, 48),
    )
    assert materialize(0x1234FFF056780007, 64) == (
        Move(i.I_ORRXri, 5918),
        Move(i.I_MOVKXi, 0x5678, 16),
        Move(i.I_MOVKXi, 0x1234, 48),
    )
    # Two equally frequent encodable words. LLVM chooses 2 before 3.
    assert materialize(0x0003000200020003, 64) == (
        Move(i.I_ORRXri, 992),
        Move(i.I_MOVKXi, 3),
        Move(i.I_MOVKXi, 3, 48),
    )


def test_two_logical_immediates() -> None:
    assert materialize(0x0002000300020003, 64) == (
        Move(i.I_ORRXri, 992),
        Move(i.I_ORRXri, 1),
    )
    assert materialize(0x5555000155550001, 64) == (
        Move(i.I_ORRXri, 1040),
        Move(i.I_ANDXri, 60),
    )
    assert materialize(0xFF0FF00007000FFF, 64) == (
        Move(i.I_ORRXri, 531),
        Move(i.I_EORXri, 6488),
    )


def test_shifted_copy() -> None:
    assert materialize(0xACEFFD4C4, 64) == (
        Move(i.I_MOVNXi, 0x2B3B),
        Move(i.I_EORXrs, 0, 22),
    )
    assert materialize(0xFFFFFFF531002B3B, 64) == (
        Move(i.I_MOVNXi, 0x2B3B),
        Move(i.I_EONXrs, 0, 22),
    )
    assert materialize(0xFFEBDA7561962B3B, 64) == (
        Move(i.I_MOVNXi, 0x2B3B),
        Move(i.I_MOVKXi, 0xAF69, 16),
        Move(i.I_EONXrs, 0, 22),
    )
    assert materialize(0xAF69D4C4AF69D4C4, 64) == (
        Move(i.I_MOVZXi, 0xD4C4),
        Move(i.I_MOVKXi, 0xAF69, 16),
        Move(i.I_ORRXrs, 0, 32),
    )
