"""phi.md: the rules of PHIs, which are block arguments fed by edges here.

`simplify_phi()` is LLVM 23's simplifyPHINode: the common incoming value,
ignoring the PHI itself and literal poison and undef, which with poison or
undef inputs must dominate the PHI and, with undef inputs, not be poison;
without a common value undef if an input is undef, else poison.
"""

from __future__ import annotations

from ir.ir import Value
from llvm_ir.constants import PoisonValue, UndefValue

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    dominates_phi,
    incoming,
    is_poison,
    same,
    term_type,
    undef,
)
from .poison import guaranteed_not_poison


def simplify_phi(ctx: SimplifyContext, phi: Value) -> Simplified | None:
    """phi.common-input, phi.self-reference, phi.poison-input,
    phi.undef-input and phi.no-common-input."""
    common: Term | None = None
    has_poison = has_undef = False
    for _source, value in incoming(phi):
        if value is phi:
            continue
        if is_poison(value):
            has_poison = True
            continue
        if undef(ctx, value):
            has_undef = True
            continue
        if common is not None and not same(value, common):
            return None
        common = value
    typ = term_type(phi)
    if typ is None:
        return None
    if common is None:
        return UndefValue(type=typ) if has_undef else PoisonValue(type=typ)
    if has_poison or has_undef:
        if not dominates_phi(ctx, common, phi):
            return None
        if has_undef and not guaranteed_not_poison(common):
            return None
    return common
