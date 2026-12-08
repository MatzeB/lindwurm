"""Classify callees and normalize calls constructed by MIR rewrite builders.

`library_function()` and `call_writes_memory()` decide, as LLVM's
TargetLibraryInfo does, whether a call is one of the C library's functions
that a rewrite may treat as such.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import fields, replace
from typing import Any, cast

from ir.ir import Block, Operation, OperationName, Value
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ops import (
    BuiltinCallProperties,
    CallProperties,
    InlineAsmCallProperties,
    LegalizedScalarType,
    LLVMValueType,
)
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import InlineAsm, TailCallKind
from llvm_ir.intrinsics import function_attributes, intrinsic_attributes
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, Type, typ_void
from mir.mifunction import operation_function
from mir.mioperation import MIOperationName, remap_mi_operands
from mir.mistate import StateType


def call_returns_twice(call: Operation, properties: CallProperties) -> bool:
    """Whether the call site or its direct callee promises a nonlocal return."""
    attributes = properties.attributes
    if isinstance(properties, BuiltinCallProperties):
        attributes += intrinsic_attributes(properties.callee_name) or ()
    elif not isinstance(properties, InlineAsmCallProperties):
        target = g.payload(call.operands[0].value)
        if isinstance(target, Function):
            attributes += function_attributes(target)
    return any(
        attribute.name == "returns_twice" and not attribute.is_string
        for attribute in attributes
    )


def call_kind(target: object, *, branching: bool = False) -> OperationName | None:
    """Classify special callees without introducing a callee SSA definition."""
    if isinstance(target, Function) and target.isIntrinsic():
        return ops.I_BuiltinCallBr if branching else ops.I_BuiltinCall
    if isinstance(target, InlineAsm):
        return ops.I_InlineAsmCallBr if branching else ops.I_InlineAsmCall
    return None


def build_call_properties(
    kind: OperationName, attributes: dict[str, Any], source: object = None
) -> CallProperties:
    """Materialize builder or parser fields, rejecting unrecognized metadata.

    A builder's callee-first special call initially uses the shared class;
    specialize_call supplies its identity once the operands exist.
    """
    values = dict(attributes)
    for key in (
        "attributes",
        "return_attributes",
        "callee_return_attributes",
        "bundles",
        "range",
    ):
        if key in values and values[key] is not None:
            values[key] = tuple(values[key])
    for key in ("argument_attributes", "callee_argument_attributes"):
        if key in values:
            values[key] = tuple(tuple(group) for group in values[key])
    properties_type = cast(MIOperationName, kind).properties_type
    if properties_type is BuiltinCallProperties and "callee_name" in values:
        if (
            isinstance(source, BuiltinCallProperties)
            and source.callee_name == values["callee_name"]
        ):
            values.setdefault(
                "callee_return_attributes", source.callee_return_attributes
            )
            values.setdefault(
                "callee_argument_attributes", source.callee_argument_attributes
            )
    elif (properties_type is BuiltinCallProperties and "callee_name" not in values) or (
        properties_type is InlineAsmCallProperties and "asm_string" not in values
    ):
        properties_type = CallProperties
    return properties_type(**values)


def callee_properties(
    target: Function | InlineAsm, old: CallProperties
) -> BuiltinCallProperties | InlineAsmCallProperties:
    """Keep typed call metadata while changing a special callee's identity."""
    values = {
        item.name: getattr(old, item.name)
        for item in fields(CallProperties)
        if item.init
    }
    if old.bundles and not isinstance(
        old, (BuiltinCallProperties, InlineAsmCallProperties)
    ):
        values["bundles"] = tuple(
            replace(bundle, start=bundle.start - 1, end=bundle.end - 1)
            for bundle in old.bundles
        )
    if isinstance(target, Function):
        parameters = tuple(tuple(argument.attributes) for argument in target.arguments)
        values.update(
            callee_return_attributes=tuple(target.return_attributes),
            callee_argument_attributes=parameters if any(parameters) else (),
        )
        properties = BuiltinCallProperties(callee_name=target.name, **values)
    else:
        properties = InlineAsmCallProperties(
            asm_string=target.asm_string,
            constraints=target.constraints,
            side_effects=target.side_effects,
            align_stack=target.align_stack,
            intel_dialect=target.intel_dialect,
            can_unwind=target.can_unwind,
            **values,
        )
    properties.operand_constraints = list(old.operand_constraints)
    return properties


def build_call(
    block: Block,
    typ: Type | LegalizedScalarType,
    operands: Iterable[Value],
    properties: CallProperties,
) -> Operation:
    """Build a callee-first call and specialize builtin or inline asm targets."""
    operation = build(block, ops.I_Call, operands, properties)
    if typ is not typ_void:
        operation.add_result(
            typ if isinstance(typ, LegalizedScalarType) else LLVMValueType(typ)
        )
    specialize_call(operation)
    return operation


def specialize_call(operation: Operation) -> None:
    """Finish a builder call, specializing legacy callee-first operands."""
    old = operation.properties
    if not isinstance(old, CallProperties):
        return
    if operation.name is not ops.I_Invoke and not isinstance(
        old, (BuiltinCallProperties, InlineAsmCallProperties)
    ):
        target = g.payload(operation.operands[0].value)
        kind = call_kind(
            target, branching=operation.name not in ops.NONTERMINATING_CALLS
        )
        if kind is not None:
            assert isinstance(target, (Function, InlineAsm))
            operation.name = kind
            operation.properties = callee_properties(target, old)
            remove_operands(operation, 0, 1, remap_mi_operands)
    properties = operation.props(CallProperties)
    if properties.num_arguments < 0:
        properties.num_arguments = sum(
            not isinstance(operand.value.type, StateType)
            for operand in operation.operands
        ) - (0 if operation.name in ops.SPECIAL_CALLS else 1)


def builtin_name(properties: object) -> str:
    """Read the intrinsic identity directly from its typed properties."""
    if isinstance(properties, Operation):
        properties = properties.properties
    assert isinstance(properties, BuiltinCallProperties)
    return properties.callee_name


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


def direct_callee(operation: Operation) -> Function | None:
    """The function an ordinary direct call calls; None for any other
    operation, an indirect call among them."""
    if operation.name is not ops.I_Call:
        return None
    target = g.payload(operation.operands[0].value)
    return target if isinstance(target, Function) else None


def callee_name(operation: Operation) -> str:
    """The name of the intrinsic a builtin call calls, or of the function a
    direct call calls; empty for any other operation."""
    if operation.name in (ops.I_BuiltinCall, ops.I_BuiltinCallBr):
        return builtin_name(operation)
    callee = direct_callee(operation)
    return callee.name if callee is not None else ""


def library_function(call: Operation, function_type: FunctionType) -> str | None:
    """The name of the C library function a call calls, if it calls one
    of `function_type` as LLVM's TargetLibraryInfo would recognize it: the
    callee has external linkage and that prototype, the call is not
    `nobuiltin`, `strictfp` or `musttail` and has no operand bundles, and
    the calling function does not turn the builtin off."""
    callee = direct_callee(call)
    if callee is None or g.call_properties(call).bundles:
        return None
    if callee.linkage in _LOCAL:
        return None
    if (
        g.call_properties(call).function_type != function_type
        or callee.value_type != function_type
    ):
        return None
    if g.call_properties(call).tail_kind is TailCallKind.MUSTTAIL:
        return None
    attributes = _names(tuple(g.call_properties(call).attributes or ()))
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
    """Whether a direct call may write memory, by its attributes and its
    callee's."""
    callee = direct_callee(call)
    assert callee is not None
    attributes = _names(tuple(g.call_properties(call).attributes or ()))
    return not (
        _writes_no_memory(attributes) or _writes_no_memory(_callee_attributes(callee))
    )
