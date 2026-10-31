"""Typed metadata for generic calls, independent of the opcode table.

Ordinary calls retain their SSA callee. Builtin and assembly calls identify
that callee directly in properties and start operands with their arguments.
Shared metadata is materialized in fields, with no dictionary or origin chain.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from llvm_ir.attributes import Attribute
from llvm_ir.instructions import OperandBundle, TailCallKind
from llvm_ir.types import FunctionType
from mir.mioperation import MIOperationProperties


@dataclass(slots=True)
class CallProperties(MIOperationProperties):
    function_type: FunctionType = field(kw_only=True)
    # Builders and parsing fill an omitted count once the operands exist.
    num_arguments: int = -1
    calling_convention: int = 0
    tail_kind: TailCallKind = TailCallKind.NONE
    flags: int = 0
    attributes: tuple[Attribute, ...] = ()
    argument_attributes: tuple[tuple[Attribute, ...], ...] = ()
    return_attributes: tuple[Attribute, ...] = ()
    callee_return_attributes: tuple[Attribute, ...] = ()
    callee_argument_attributes: tuple[tuple[Attribute, ...], ...] = ()
    bundles: tuple[OperandBundle, ...] = ()
    forwards_variadic_arguments: bool = False
    runtime_call: bool = False
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class BuiltinCallProperties(CallProperties):
    callee_name: str = field(kw_only=True)


@dataclass(slots=True)
class InlineAsmCallProperties(CallProperties):
    asm_string: bytes = field(kw_only=True)
    constraints: bytes = field(kw_only=True)
    side_effects: bool = False
    align_stack: bool = False
    intel_dialect: bool = False
    can_unwind: bool = False
