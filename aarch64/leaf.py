"""Check the register-only integer subset and assign AAPCS64 boundaries."""

from __future__ import annotations

from dataclasses import replace

from ir.ir import OperationName, Value
from isel import generic_ops as ops
from isel.calling_convention import CallingConvention
from isel.extensions import ExtensionKind
from isel.generic_print import type_text
from isel.legalize import (
    R_FORM_EXTENDING_LOAD,
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationPolicy,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistate import type_state
from mir.registers import Register
from passes.refusal import RefusedInputError

from .gen import registers as r


class IntegerCarriers(ScalarLegalizationPolicy):
    def carrier_bits(self, source_bits: int) -> int | None:
        if source_bits <= 32:
            return 32
        return 64 if source_bits <= 64 else None

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        return self.carrier_bits(source_bits)

    def comparison_bits(self, source_bits: int) -> None:
        return None

    def memory_bits(self, source_bits: int) -> int | None:
        return source_bits if source_bits in (8, 16, 32, 64) else None

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        return 64 if source_type.address_space_id == 0 else None


CARRIERS = IntegerCarriers(
    (*SCALAR_LEGALIZATION_RULES, R_FORM_EXTENDING_LOAD),
    extending_load_forms=frozenset(
        (kind, bits, width)
        for kind in (ExtensionKind.SIGN, ExtensionKind.ZERO)
        for bits in (8, 16, 32)
        for width in (32, 64)
        if bits < width
    ),
)


def _width(function: MIFunction, where: str, value: Value) -> int:
    typ = value.type
    if isinstance(typ, ops.LLVMValueType):
        typ = typ.llvm_type
    elif isinstance(typ, ops.LegalizedScalarType):
        typ = typ.source_type
    else:
        raise RefusedInputError(f"@{function.name}: expected a generic {where}")
    if isinstance(typ, PointerType) and typ.address_space_id == 0:
        return 64
    if isinstance(typ, IntegerType) and 1 <= typ.bits <= 64:
        return typ.bits
    raise RefusedInputError(
        f"@{function.name}: unsupported AArch64 {where} type {type_text(typ)}"
    )


def check_leaf_types(function: MIFunction) -> None:
    """Leave no vectors or wide values for the scalar stages."""
    for block in function.blocks:
        for arg in block.arguments:
            if arg.type is not type_state:
                _width(function, "block argument", arg)
        for op in block.operations:
            for value in op.results:
                if value.type is not type_state:
                    _width(function, op.name.name, value)


# ABI numbers are independent of TableGen's allocation order.
_ARGUMENTS = (r.R_X0, r.R_X1, r.R_X2, r.R_X3, r.R_X4, r.R_X5, r.R_X6, r.R_X7)
_SAVED = (
    r.R_X19,
    r.R_X20,
    r.R_X21,
    r.R_X22,
    r.R_X23,
    r.R_X24,
    r.R_X25,
    r.R_X26,
    r.R_X27,
    r.R_X28,
    r.R_FP,
    r.R_LR,
    r.R_SP,
)


def boundary(function: MIFunction, value: Value, reg: Register) -> FixedRegisterResult:
    sub = r.AArch64SubReg.sub_32 if _width(function, "ABI", value) <= 32 else None
    return FixedRegisterResult(reg, sub)


def leaf_convention(function: MIFunction) -> CallingConvention:
    """Also recoverable from the entry and exit of a standalone MIR file."""
    decl = function.declaration
    if decl is not None:
        typ = decl.value_type
        assert isinstance(typ, FunctionType)
        if decl.calling_convention or typ.variable_arguments:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 calling convention or varargs"
            )
        for t in (*typ.parameter_types, typ.return_type):
            if t is not typ_void and not isinstance(t, (IntegerType, PointerType)):
                raise RefusedInputError(
                    f"@{function.name}: unsupported ABI type {type_text(t)}"
                )
        for arg in decl.arguments:
            for attr in arg.attributes:
                if attr.name not in (
                    "noundef",
                    "signext",
                    "zeroext",
                    "range",
                    "noalias",
                    "nocapture",
                    "captures",
                    "nonnull",
                    "dereferenceable",
                    "dereferenceable_or_null",
                    "readonly",
                    "writeonly",
                    "readnone",
                    "align",
                    "nofree",
                ):
                    raise RefusedInputError(
                        f"@{function.name}: unsupported argument attribute {attr.name}"
                    )
    args = function.entry().arguments[1:]
    results = function.exit().arguments[1:]
    if len(args) > len(_ARGUMENTS) or len(results) > 1:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 stack arguments or multiple returns"
        )
    inputs = list(_ARGUMENTS[: len(args)])
    return CallingConvention(
        arguments=inputs,
        argument_locations=list(inputs),
        return_values=list(_ARGUMENTS[: len(results)]),
        callee_saves=list(_SAVED),
        clobbers=0,
    )


def plan_aarch64_abi(function: MIFunction) -> None:
    """Constrain the generic entry and exit without inserting copies."""
    cc = leaf_convention(function)
    for block, regs in (
        (function.entry(), cc.arguments),
        (function.exit(), cc.return_values),
    ):
        for value, reg in zip(block.arguments[1:], regs, strict=True):
            typ = value.type
            if not isinstance(typ, (ops.LLVMValueType, ops.LegalizedScalarType)):
                raise RefusedInputError(
                    f"@{function.name}: expected a generic ABI value"
                )
            value.type = replace(
                typ, register_constraint=boundary(function, value, reg)
            )
