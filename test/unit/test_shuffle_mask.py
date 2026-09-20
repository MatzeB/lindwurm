from __future__ import annotations

import pytest

from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.instructions import shuffle_mask
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.values import Value

I32 = IntegerType(32)
MASK4 = VectorType(I32, 4)


def _constant(value: int) -> ConstantInt:
    return ConstantInt(type=I32, value=value)


def test_constant_vector_mask() -> None:
    elements = [_constant(3), PoisonValue(type=I32), _constant(0), UndefValue(type=I32)]
    assert shuffle_mask(ConstantVector(MASK4, elements)) == (3, None, 0, None)


def test_uniform_masks() -> None:
    assert shuffle_mask(ConstantAggregateZero(type=MASK4)) == (0, 0, 0, 0)
    assert shuffle_mask(PoisonValue(type=MASK4)) == (None,) * 4


def test_scalable_mask_has_no_length() -> None:
    scalable = VectorType(I32, 4, scalable=True)
    assert shuffle_mask(ConstantAggregateZero(type=scalable)) is None
    assert shuffle_mask(PoisonValue(type=scalable)) is None


def test_rejects_what_is_no_mask() -> None:
    with pytest.raises(ValueError, match="vector of i32"):
        shuffle_mask(ConstantAggregateZero(type=VectorType(IntegerType(64), 4)))
    with pytest.raises(ValueError, match="constant"):
        shuffle_mask(Value(type=MASK4))
