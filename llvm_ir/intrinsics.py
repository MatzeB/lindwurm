"""The function attributes LLVM gives an intrinsic by its identity.

LLVM replaces the attributes of every `llvm.*` declaration it reads with
those of the intrinsic its name selects (`Intrinsic::getAttributes()`,
applied by `UpgradeIntrinsicFunction()` when the module is read), so a
declaration written without them, as in hand-written tests, still calls a
`nounwind speculatable willreturn memory(none)` function.

`function_attributes()` gives the attributes readers that decide on a
callee should go by. A declaration with attributes of its own keeps them,
even wrong ones: what LLVM writes out is what it assigned, so clang's output
agrees with the table, and the table is not even loaded for it. Only an
intrinsic declared without any takes those of the intrinsic its name
selects, and its parsed declaration stays as written.

`assign_intrinsic_attributes()` does what LLVM does instead: it replaces
the function attributes of every intrinsic declaration the table knows, so
that the module, printed, says them. The parser does it on request
(`parse(llvm_intrinsic_attributes=True)`, `--llvm-intrinsic-attributes`).
Argument and return attributes are kept as declared.

The table, llvm_ir/gen/intrinsics.py, is generated from LLVM's
Intrinsics.td with the x86 tables (`make generated`,
x86/llvmtables/README). It lists the target-independent intrinsics and
those of x86, with their function attributes only. A name it does not
know, such as an intrinsic another release added or one LLVM upgrades on
reading, keeps the declaration's attributes. Unlike LLVM, the signature is
not checked first for attribute lookup. The reader upgrades the old x86
PDEP/PEXT declarations to their generic LLVM 23 names.
"""

from __future__ import annotations

from bisect import bisect_left, bisect_right
from dataclasses import dataclass
from functools import cache
from itertools import starmap

from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.module import Module
from llvm_ir.transform import replace_all_uses_with
from llvm_ir.types import FunctionType, IntegerType


@dataclass(slots=True, frozen=True)
class _Table:
    names: list[str]
    intrinsics: dict[str, tuple[bool, int]]
    attribute_sets: tuple[tuple[tuple[str, str | None], ...], ...]


@cache
def _table() -> _Table:
    """The generated table, imported on first use."""
    # Deferred: clang's declarations carry their attributes, so most
    # compilations never need the table.
    from llvm_ir.gen.intrinsics import ATTRIBUTE_SETS, INTRINSICS  # noqa: PLC0415

    return _Table(sorted(INTRINSICS), INTRINSICS, ATTRIBUTE_SETS)


@cache
def lookup_intrinsic(name: str) -> str | None:
    """`Intrinsic::lookupIntrinsicID()`: the intrinsic `name` selects, or
    None. Like LLVM, narrow the sorted names to those that agree with
    `name` component by dotted component; the first of the last range left
    must be `name` or, for an overloaded intrinsic, a prefix ending before
    a dot (`llvm.cttz.i32` selects `llvm.cttz`)."""
    if not name.startswith("llvm."):
        return None
    table = _table()
    names = table.names
    low, high = 0, len(names)
    last_low = low
    end = len("llvm")
    while end < len(name) and high > low:
        start = end
        end = name.find(".", start + 1)
        if end < 0:
            end = len(name)
        component = name[start:end]
        last_low = low
        low = bisect_left(names, component, low, high, key=lambda n: n[start:end])
        high = bisect_right(names, component, low, high, key=lambda n: n[start:end])
    if high > low:
        last_low = low
    if last_low == len(names):
        return None
    found = names[last_low]
    if found != name and not (
        name.startswith(found) and name[len(found) : len(found) + 1] == "."
    ):
        return None
    overloaded, _ = table.intrinsics[found]
    return found if found == name or overloaded else None


@cache
def _attribute_set(index: int) -> tuple[Attribute, ...]:
    return tuple(starmap(Attribute, _table().attribute_sets[index]))


def intrinsic_attributes(name: str) -> tuple[Attribute, ...] | None:
    """The function attributes of the intrinsic `name` selects, or None."""
    intrinsic = lookup_intrinsic(name)
    if intrinsic is None:
        return None
    return _attribute_set(_table().intrinsics[intrinsic][1])


def upgrade_deposit_extract_intrinsics(module: Module) -> None:
    """Use LLVM 23's generic PDEP/PEXT names for older x86 declarations."""
    for operation in ("pdep", "pext"):
        for bits in (32, 64):
            old_name = f"llvm.x86.bmi.{operation}.{bits}"
            declaration = module.symbols.get(old_name)
            if not isinstance(declaration, Function) or declaration.basic_blocks:
                continue
            word = IntegerType(bits)
            signature = FunctionType(word, (word, word), False)
            if declaration.value_type != signature:
                continue
            name = f"llvm.{operation}.i{bits}"
            canonical = module.symbols.get(name)
            if canonical is None:
                declaration.name = name
                module.symbols[name] = declaration
            elif (
                isinstance(canonical, Function)
                and canonical.value_type == signature
                and canonical.type == declaration.type
            ):
                replace_all_uses_with(declaration, canonical)
                module.functions.remove(declaration)
                module.globals.remove(declaration)
            else:
                continue
            del module.symbols[old_name]


def assign_intrinsic_attributes(module: Module) -> None:
    """Give every intrinsic declaration of `module` the table knows the
    function attributes LLVM gives it, in place of its own."""
    for function in module.functions:
        name = function.name
        if name is None or not function.isIntrinsic():
            continue
        attributes = intrinsic_attributes(name)
        if attributes is not None:
            function.attributes = attributes
            function.attribute_groups = []


def function_attributes(function: Function) -> tuple[Attribute, ...]:
    """A function's attributes, inline and from attribute groups; for an
    intrinsic declared without any but string attributes, those LLVM gives
    it by its name."""
    attributes = (
        *function.attributes,
        *(a for group in function.attribute_groups for a in group.attributes),
    )
    if function.isIntrinsic() and all(a.is_string for a in attributes):
        name = function.name
        assert name is not None
        return intrinsic_attributes(name) or attributes
    return attributes
