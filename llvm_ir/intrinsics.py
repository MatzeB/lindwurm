"""The function attributes LLVM gives an intrinsic by its identity.

LLVM replaces the attributes of every `llvm.*` declaration it reads with
those of the intrinsic its name selects (`Intrinsic::getAttributes()`,
applied by `UpgradeIntrinsicFunction()` when the module is read), so a
declaration written without them, as in hand-written tests, still calls a
`nounwind speculatable willreturn memory(none)` function. The parsed
declaration keeps its own attributes, which the printer writes out as they
were; readers that decide on a callee's attributes ask
`function_attributes()` instead, which gives the intrinsic's where the name
selects one.

The table, llvm_ir/gen/intrinsics.py, is generated from LLVM's
Intrinsics.td with the x86 tables (`make generated`,
x86/llvmtables/README). It lists the target-independent intrinsics and
those of x86, with their function attributes only. A name it does not
know, such as an intrinsic another release added or one LLVM upgrades on
reading, keeps the declaration's attributes. Unlike LLVM, the signature is
not checked first.
"""

from __future__ import annotations

from bisect import bisect_left, bisect_right
from functools import cache
from itertools import starmap

from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.gen.intrinsics import ATTRIBUTE_SETS, INTRINSICS

_NAMES = sorted(INTRINSICS)


@cache
def lookup_intrinsic(name: str) -> str | None:
    """`Intrinsic::lookupIntrinsicID()`: the intrinsic `name` selects, or
    None. Like LLVM, narrow the sorted names to those that agree with
    `name` component by dotted component; the first of the last range left
    must be `name` or, for an overloaded intrinsic, a prefix ending before
    a dot (`llvm.cttz.i32` selects `llvm.cttz`)."""
    if not name.startswith("llvm."):
        return None
    low, high = 0, len(_NAMES)
    last_low = low
    end = len("llvm")
    while end < len(name) and high > low:
        start = end
        end = name.find(".", start + 1)
        if end < 0:
            end = len(name)
        component = name[start:end]
        last_low = low
        low = bisect_left(_NAMES, component, low, high, key=lambda n: n[start:end])
        high = bisect_right(_NAMES, component, low, high, key=lambda n: n[start:end])
    if high > low:
        last_low = low
    if last_low == len(_NAMES):
        return None
    found = _NAMES[last_low]
    if found != name and not (
        name.startswith(found) and name[len(found) : len(found) + 1] == "."
    ):
        return None
    overloaded, _ = INTRINSICS[found]
    return found if found == name or overloaded else None


@cache
def _attribute_set(index: int) -> tuple[Attribute, ...]:
    return tuple(starmap(Attribute, ATTRIBUTE_SETS[index]))


def intrinsic_attributes(name: str) -> tuple[Attribute, ...] | None:
    """The function attributes of the intrinsic `name` selects, or None."""
    intrinsic = lookup_intrinsic(name)
    if intrinsic is None:
        return None
    return _attribute_set(INTRINSICS[intrinsic][1])


def function_attributes(function: Function) -> tuple[Attribute, ...]:
    """A function's attributes as LLVM sees them: an intrinsic's by its
    name, otherwise the declaration's, inline and from attribute groups."""
    name = function.name
    if name is not None:
        attributes = intrinsic_attributes(name)
        if attributes is not None:
            return attributes
    return (
        *function.attributes,
        *(a for group in function.attribute_groups for a in group.attributes),
    )
