"""`call_order()`: which calls take part in the state chain (isel/call_state.py)."""

from __future__ import annotations

import pytest

from isel.call_state import UNORDERED_ATTRIBUTES, CallOrder, call_order
from llvm_ir.attributes import Attribute
from llvm_ir.intrinsics import intrinsic_attributes

_PURE = (
    Attribute("memory", "none"),
    Attribute("nounwind"),
    Attribute("willreturn"),
)


@pytest.mark.parametrize(
    ("callee", "attributes", "bundles", "void", "order"),
    [
        ("f", (*_PURE, Attribute("speculatable")), False, False, CallOrder.UNORDERED),
        # Without `speculatable` it might move ahead of a check of its
        # preconditions, as of the CPU's features for a target intrinsic.
        ("f", _PURE, False, False, CallOrder.ORDERED),
        ("llvm.x86.sse2.pmovmskb.128", _PURE, False, False, CallOrder.ORDERED),
        # What a pass that builds the call itself says on its call site.
        (
            "llvm.x86.sse2.pmovmskb.128",
            UNORDERED_ATTRIBUTES,
            False,
            False,
            CallOrder.UNORDERED,
        ),
        (
            "llvm.x86.sse2.pmovmskb.128",
            UNORDERED_ATTRIBUTES,
            True,
            False,
            CallOrder.ORDERED,
        ),
        ("llvm.assume", (), False, True, CallOrder.NONE),
        ("llvm.dbg.value", (), False, True, CallOrder.NONE),
        (None, (*_PURE, Attribute("speculatable")), False, False, CallOrder.ORDERED),
    ],
)
def test_call_order(
    callee: str | None,
    attributes: tuple[Attribute, ...],
    bundles: bool,
    void: bool,
    order: CallOrder,
) -> None:
    assert call_order(callee, attributes, bundles=bundles, void=void) is order


def test_intrinsics_by_their_attributes() -> None:
    def order(name: str, void: bool = False) -> CallOrder:
        attributes = intrinsic_attributes(name)
        assert attributes is not None, name
        return call_order(name, attributes, bundles=False, void=void)

    assert order("llvm.fma.f64") is CallOrder.UNORDERED
    assert order("llvm.x86.sse2.pmovmskb.128") is CallOrder.ORDERED
    # Lifetime markers make no code but order memory for stack coloring.
    assert order("llvm.lifetime.start.p0", void=True) is CallOrder.ORDERED
    assert order("llvm.memcpy.p0.p0.i64", void=True) is CallOrder.ORDERED
