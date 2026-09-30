"""Semantic value types and source attributes for generic MIR."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import Value as LLVMValue
from mir.mioperation import MIOperationProperties, RegisterValueType

from .abi_extensions import ABIExtension


@dataclass(slots=True, frozen=True)
class LLVMValueType(RegisterValueType):
    """A logical type, optionally constrained to an ABI register."""

    llvm_type: LLVMType
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True, frozen=True)
class LegalizedScalarType(RegisterValueType):
    """An integer register carrier retaining its logical integer/pointer type.

    Integer carriers define the low source-width bits; other bits may be
    unspecified. Pointer address spaces remain part of source_type, with
    pointer and index widths determined independently by the data layout.
    """

    source_type: IntegerType | PointerType
    carrier_bits: int
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True)
class LLVMSource:
    """Information not represented by MIR's SSA operands and CFG edges."""

    value: LLVMValue = field(repr=False)


@dataclass(slots=True)
class GeneratedSource:
    """A generic rewrite result with the original LLVM location and flags."""

    origin: LLVMValue = field(repr=False)
    flags: int = 0
    predicate: Predicate | None = None
    operation_bits: int | None = None
    memory_bits: int | None = None


@dataclass(slots=True)
class GenericAttributes(MIOperationProperties):
    attributes: dict[str, Any] = field(default_factory=dict)
    source: object = field(default=None, repr=False)


DEFAULT_ATTRIBUTES = {
    "flags": 0,
    "metadata": (),
    "attributes": (),
    "attribute_groups": (),
    "align": None,
    "volatile": False,
    "ordering": None,
}
