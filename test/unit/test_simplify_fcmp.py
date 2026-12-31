"""The rules of isel/simplify/fcmp.py against evaluated compares."""

from __future__ import annotations

import math
import struct
from itertools import product
from unittest.mock import Mock

import pytest

from isel.simplify import fcmp
from isel.simplify.floating import float_format
from isel.simplify.predicates import FP_MASK
from llvm_ir.constants import ConstantFP
from llvm_ir.types import typ_double

VALUES = (-math.inf, -3.0, -0.0, 0.0, 0.75, 3.0, math.inf)


def _bits(value: float) -> int:
    return struct.unpack("<Q", struct.pack("<d", value))[0]


@pytest.mark.parametrize("name", ["minnum", "minimumnum", "maxnum", "maximumnum"])
def test_min_max_bound(monkeypatch: pytest.MonkeyPatch, name: str) -> None:
    """A folded compare of min/max(x, inner) with a bound holds for every x,
    for each predicate, `ord` and `uno` included."""
    fmt = float_format(typ_double)
    assert fmt is not None
    pick = max if name.startswith("max") else min
    folded = set()
    for inner, bound, predicate in product(VALUES, VALUES, FP_MASK):
        arguments = (None, ConstantFP(type=typ_double, bits=_bits(inner)))
        found = Mock(return_value=(f"llvm.{name}", arguments))
        monkeypatch.setattr(fcmp, "intrinsic", found)
        left = ConstantFP(type=typ_double, bits=0)  # intrinsic() stands for it.
        answer = fcmp._min_max_bound(predicate, left, fmt, _bits(bound))
        if answer is None:
            continue
        folded.add(predicate)
        for x in (*VALUES, math.nan):
            result = inner if math.isnan(x) else pick(x, inner)
            expected = fcmp.holds(predicate, fmt, _bits(result), _bits(bound))
            assert answer is expected, (predicate, x, inner, bound)
    assert folded == set(FP_MASK)
