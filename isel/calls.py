"""Classify callees and normalize calls constructed by MIR rewrite builders."""

from __future__ import annotations

from dataclasses import fields, replace
from typing import Any, cast

from ir.ir import Operation, OperationName
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_properties import (
    BuiltinCallProperties,
    CallProperties,
    InlineAsmCallProperties,
)
from llvm_ir.function import Function
from llvm_ir.instructions import InlineAsm
from mir.mioperation import MIOperationName, remap_mi_operands
from mir.mistate import StateType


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


def specialize_call(operation: Operation) -> None:
    """Finish a builder call, specializing legacy callee-first operands."""
    if operation.name not in ops.CALL_OPERATIONS:
        return
    old = operation.properties
    assert isinstance(old, CallProperties)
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
    properties = operation.properties
    assert isinstance(properties, CallProperties)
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
