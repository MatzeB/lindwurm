"""Explicit callee properties for intrinsic and inline-assembly MIR calls.

Ordinary calls keep a callee SSA operand. Special calls carry only arguments,
bundle inputs and state in SSA; their identifying information is available
without reading a callee value or an LLVM instruction.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace

from ir.ir import Operation, OperationName
from ir.mutate import remove_operands
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import GenericAttributes
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import InlineAsm


@dataclass(slots=True)
class BuiltinCallProperties(GenericAttributes):
    callee_name: str = field(kw_only=True)
    callee_return_attributes: tuple[Attribute, ...] = field(default=(), kw_only=True)
    callee_argument_attributes: tuple[tuple[Attribute, ...], ...] = field(
        default=(), kw_only=True
    )


@dataclass(slots=True)
class InlineAsmCallProperties(GenericAttributes):
    asm_string: bytes = field(kw_only=True)
    constraints: bytes = field(kw_only=True)
    side_effects: bool = False
    align_stack: bool = False
    intel_dialect: bool = False
    can_unwind: bool = False


def call_kind(target: object, *, branching: bool = False) -> OperationName | None:
    """Classify special callees without introducing a callee SSA definition."""
    if isinstance(target, Function) and target.isIntrinsic():
        return ops.I_BuiltinCallBr if branching else ops.I_BuiltinCall
    if isinstance(target, InlineAsm):
        return ops.I_InlineAsmCallBr if branching else ops.I_InlineAsmCall
    return None


def callee_properties(
    target: Function | InlineAsm, old: GenericAttributes, kind: OperationName
) -> BuiltinCallProperties | InlineAsmCallProperties:
    """Copy call metadata, translating bundle indices past the removed callee."""
    attributes = dict(old.attributes)
    if attributes.get("bundles") and not isinstance(
        old, (BuiltinCallProperties, InlineAsmCallProperties)
    ):
        attributes["bundles"] = [
            replace(bundle, start=bundle.start - 1, end=bundle.end - 1)
            for bundle in attributes["bundles"]
        ]
    if isinstance(target, Function):
        attributes.pop("callee_return_attributes", None)
        attributes.pop("callee_argument_attributes", None)
        parameters = tuple(tuple(argument.attributes) for argument in target.arguments)
        properties = BuiltinCallProperties(
            attributes,
            old.source,
            kind,
            callee_name=target.name,
            callee_return_attributes=tuple(target.return_attributes),
            callee_argument_attributes=parameters if any(parameters) else (),
        )
    else:
        properties = InlineAsmCallProperties(
            attributes,
            old.source,
            kind,
            asm_string=target.asm_string,
            constraints=target.constraints,
            side_effects=target.side_effects,
            align_stack=target.align_stack,
            intel_dialect=target.intel_dialect,
            can_unwind=target.can_unwind,
        )
    properties.successor_probabilities = old.successor_probabilities
    return properties


def specialize_call(operation: Operation) -> None:
    """Normalize a builder's callee-first operands to the explicit call kind."""
    if isinstance(
        operation.properties, (BuiltinCallProperties, InlineAsmCallProperties)
    ) or operation.name not in (ops.I_Call, *ops.SPECIAL_CALLS):
        return
    target_value = operation.operands[0].value
    target = g.payload(target_value)
    kind = call_kind(target, branching=operation.name not in ops.NONTERMINATING_CALLS)
    if kind is None:
        return
    assert isinstance(target, (Function, InlineAsm))
    old = operation.properties
    assert isinstance(old, GenericAttributes)
    operation.name = kind
    operation.properties = callee_properties(target, old, kind)
    remove_operands(operation, 0, 1)


def builtin_name(properties: object) -> str:
    """Read the intrinsic name through any generic attribute overlays."""
    while isinstance(properties, GenericAttributes):
        if isinstance(properties, BuiltinCallProperties):
            return properties.callee_name
        properties = properties.source
    raise ValueError("builtin call requires BuiltinCallProperties")
