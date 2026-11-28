"""Which calls take part in the state chain: one rule on their attributes,
which the LLVM-to-MIR transfer follows and the verifier checks.

A call is ordered against other effects through the state it reads and
writes (doc/state_dag.md) unless its attributes and its callee's say there
is nothing to order. `call_order()` sorts it into one of three kinds:

- NONE: an intrinsic that makes no code and is no boundary for memory,
  `llvm.assume` and the `llvm.dbg.*` ones, of void type; it takes no state.
- UNORDERED: `willreturn`, `nounwind` and `memory(none)` (or `readnone`):
  nothing to order. A call of a function also needs `speculatable`, as a
  call that reads no real state may move to paths it was not on, where it
  might have undefined behavior; an intrinsic does not, as it becomes an
  instruction, whose own description orders it, or a call the lowering
  vouches for: LLVM leaves most target intrinsics, such as
  `llvm.x86.sse2.pmovmskb.128`, without `speculatable`. The transfer gives
  it the arbitrary state (mir/arbitrary.py); it may also have none.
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
        (("speculatable", None) in names or callee.startswith("llvm."))
        and ("willreturn", None) in names
        and ("nounwind", None) in names
        and (("memory", "none") in names or ("readnone", None) in names)
    ):
        return CallOrder.UNORDERED
    return CallOrder.ORDERED
