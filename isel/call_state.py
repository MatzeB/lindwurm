"""Which calls take part in the state chain: one rule on their attributes,
which the LLVM-to-MIR transfer follows and the verifier checks.

A call is ordered against other effects through the state it reads and
writes (doc/state_dag.md) unless its attributes and its callee's say there
is nothing to order. `call_order()` sorts it into one of three kinds:

- NONE: an intrinsic that makes no code and is no boundary for memory,
  `llvm.assume` and the `llvm.dbg.*` ones, of void type; it takes no state.
- UNORDERED: `speculatable`, `willreturn`, `nounwind` and `memory(none)` (or
  `readnone`): nothing to order and safe to run anywhere. The transfer
  gives it the arbitrary state (mir/arbitrary.py); it may also have none.
  `speculatable` matters: LLVM leaves target intrinsics such as
  `llvm.x86.sse2.pmovmskb.128` without it, as a call behind a check of the
  CPU's features must not move ahead of it. A call the compiler builds
  itself says what it is on its call site (`UNORDERED_ATTRIBUTES`): an
  intrinsic it uses only where the function's features allow, or a runtime
  function that stands for a pure operation (`frem` as `fmod`).
- ORDERED: anything else, including every call with operand bundles or an
  unknown callee, threads a real state.

For example `call double @llvm.fma.f64(...)` is UNORDERED by the attributes
LLVM gives the intrinsic. Lifetime markers emit no code but stay ORDERED:
stack coloring may reuse storage across them.
"""

from __future__ import annotations

from collections.abc import Iterable
from enum import Enum, auto

from llvm_ir.attributes import Attribute

# The call-site attributes of a call the compiler builds that orders
# against nothing, which its callee's declaration may not say.
UNORDERED_ATTRIBUTES = (
    Attribute("memory", "none"),
    Attribute("nounwind"),
    Attribute("speculatable"),
    Attribute("willreturn"),
)


class CallOrder(Enum):
    NONE = auto()
    UNORDERED = auto()
    ORDERED = auto()


def call_order(
    callee: str | None,
    attributes: Iterable[Attribute],
    *,
    bundles: bool,
    void: bool,
) -> CallOrder:
    """The kind of a direct call of `callee` (None for an unknown one) with
    the call site's and the callee's function `attributes` together."""
    if callee is None or bundles:
        return CallOrder.ORDERED
    if void and (callee == "llvm.assume" or callee.startswith("llvm.dbg.")):
        return CallOrder.NONE
    names = {
        (attribute.name, attribute.argument)
        for attribute in attributes
        if not attribute.is_string
    }
    if (
        ("speculatable", None) in names
        and ("willreturn", None) in names
        and ("nounwind", None) in names
        and (("memory", "none") in names or ("readnone", None) in names)
    ):
        return CallOrder.UNORDERED
    return CallOrder.ORDERED
