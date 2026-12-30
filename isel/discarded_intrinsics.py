"""Intrinsic calls that make no code: optimizer facts and markers.

LLVM's SelectionDAGBuilder discards them; so does every target here. A
target's selection passes their state on, where they have one, and does
not materialize an operand used only by them (`is_discarded_intrinsic()`).
Lifetime markers make no code either, but a target may turn the ones of a
static alloca into markers for stack coloring (`is_lifetime_marker()`).
"""

from __future__ import annotations

# `llvm.var.annotation.*` is overloaded on its pointers.
_DISCARDED_INTRINSICS = frozenset(
    (
        "llvm.assume",
        "llvm.experimental.noalias.scope.decl",
        "llvm.sideeffect",
        "llvm.var.annotation",
    )
)


def is_discarded_intrinsic(name: str) -> bool:
    """Whether a call of the intrinsic `name` makes no code."""
    return name in _DISCARDED_INTRINSICS or name.startswith(
        ("llvm.var.annotation.", "llvm.invariant.end.")
    )


def is_lifetime_marker(name: str) -> bool:
    """Whether `name` is `llvm.lifetime.start` or `llvm.lifetime.end`."""
    return name.startswith(("llvm.lifetime.start", "llvm.lifetime.end"))
