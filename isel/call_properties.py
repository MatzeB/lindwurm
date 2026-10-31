"""Explicit callee properties for intrinsic and inline-assembly MIR calls.

Ordinary calls keep a callee SSA operand. Special calls carry only arguments,
bundle inputs and state in SSA; their identifying information is available
without reading a callee value or an LLVM instruction.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from isel.generic_ops import GenericAttributes
from llvm_ir.attributes import Attribute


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
