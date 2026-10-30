"""Recognize C library calls eligible for generic MIR rewrites.

The checks preserve builtin disabling, linkage, prototypes, strict floating
point, operand bundles and musttail restrictions. Targets choose the rewrites;
recognizing a library name alone never authorizes replacing an arbitrary call.
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import TailCallKind
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType
from mir.mifunction import operation_function

_LOCAL = (Linkage.PRIVATE, Linkage.INTERNAL)


def _names(attributes: tuple[Attribute, ...]) -> dict[str, object]:
    return {a.name: a.argument for a in attributes if not a.is_string}


def _callee_attributes(callee: Function) -> dict[str, object]:
    return _names(
        (
            *callee.attributes,
            *(a for group in callee.attribute_groups for a in group.attributes),
        )
    )


def _writes_no_memory(attributes: dict[str, object]) -> bool:
    return (
        "readnone" in attributes
        or "readonly" in attributes
        or attributes.get("memory") in ("none", "read")
    )


def builtin_disabled(attributes: Iterable[Attribute], name: str) -> bool:
    """Whether a function with `attributes` calls the C library's function
    `name` as an ordinary function: `"no-builtins"` (clang's -fno-builtin)
    says so for all of them, `"no-builtin-NAME"` (-fno-builtin-NAME) for
    one, as LLVM's TargetLibraryInfo reads them."""
    disabled = f"no-builtin-{name}"
    return any(a.name in ("no-builtins", disabled) for a in attributes)


def library_function(call: Operation, function_type: FunctionType) -> str | None:
    """The name of the C library function a call calls, if it calls one
    of `function_type` as LLVM's TargetLibraryInfo would recognize it: the
    callee has external linkage and that prototype, the call is not
    `nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and
    the calling function does not turn the builtin off."""
    if call.name is not ops.I_Call or g.attr(call, "bundles"):
        return None
    callee = g.payload(call.operands[0].value)
    if not isinstance(callee, Function) or callee.linkage in _LOCAL:
        return None
    if (
        g.attr(call, "function_type") != function_type
        or callee.value_type != function_type
    ):
        return None
    if g.attr(call, "tail_kind") is TailCallKind.MUSTTAIL:
        return None
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
    if "strictfp" in attributes:
        return None
    if "nobuiltin" in attributes or (
        "nobuiltin" in _callee_attributes(callee) and "builtin" not in attributes
    ):
        return None
    caller = operation_function(call)
    if caller is not None and builtin_disabled(caller.attributes, callee.name):
        return None
    return callee.name


def call_writes_memory(call: Operation) -> bool:
    callee = g.payload(call.operands[0].value)
    assert isinstance(callee, Function)
    attributes = _names(tuple(g.attr(call, "attributes") or ()))
    return not (
        _writes_no_memory(attributes) or _writes_no_memory(_callee_attributes(callee))
    )
