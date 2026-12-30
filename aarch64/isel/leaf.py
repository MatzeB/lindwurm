"""Check the integer subset and assign AAPCS64 boundaries."""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation, OperationName, OpOperand, Value
from isel import matchers as g
from isel.call_signature import call_argument_attributes
from isel.calling_convention import CallingConvention, StackBlock
from isel.discarded_intrinsics import is_discarded_intrinsic
from isel.extensions import ExtensionKind
from isel.generic_ops import (
    BuiltinCallProperties,
    I_AtomicCmpXchg,
    I_BuiltinCall,
    I_Constant,
    I_ICmp,
    I_InlineAsmCall,
    I_InlineAsmCallBr,
    I_PoisonValue,
    I_SExt,
    I_UndefValue,
    LegalizedScalarType,
    LLVMValueType,
)
from isel.generic_print import type_text
from isel.legalize import (
    R_FORM_EXTENDING_LOAD,
    SCALAR_LEGALIZATION_RULES,
    ScalarLegalizationPolicy,
)
from isel.wide_integers import MAX_WIDE_BITS
from llvm_ir.attributes import Attribute
from llvm_ir.calling_convention import CALLING_CONVENTION_NAMES, CXX_FAST_TLS, FAST, C
from llvm_ir.data_layout import DataLayout
from llvm_ir.fact_attributes import FACT_PARAMETER_ATTRIBUTES
from llvm_ir.function import Function
from llvm_ir.target import is_darwin
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from llvm_ir.types import Type as LLVMType
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistate import type_state
from mir.registers import Register
from passes.refusal import RefusedInputError

from ..gen import registers as r
from ..policy import AArch64Policy
from ..thread_local import fast_tls
from .atomics import R_DECLARE_ACQUIRING_LOAD, R_DECLARE_ATOMIC_EXTENSION
from .boundary import GroupKind, abi_groups, abi_parts, returns_in_memory
from .lanes import shuffle_mask
from .masks import mask_compare
from .vector_legalize import VECTOR_BINARY, VECTOR_TRANSFERS
from .vectors import native_cast, pack_short_store, vector_builtin, vector_width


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
        bits = (source_bits + 7) // 8 * 8
        return bits if bits in (8, 16, 32, 64) else None

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        return 64 if source_type.address_space_id == 0 else None


CARRIERS = IntegerCarriers(
    (
        R_DECLARE_ACQUIRING_LOAD,
        *SCALAR_LEGALIZATION_RULES,
        R_FORM_EXTENDING_LOAD,
        R_DECLARE_ATOMIC_EXTENSION,
    ),
    extending_load_forms=frozenset(
        (kind, bits, width)
        for kind in (ExtensionKind.SIGN, ExtensionKind.ZERO)
        for bits in (8, 16, 32)
        for width in (32, 64)
        if bits < width
    ),
)


def _width(
    function: MIFunction, where: str, value: Value, *, wide: bool = False
) -> int:
    typ = value.type
    if isinstance(typ, LLVMValueType):
        typ = typ.llvm_type
    elif isinstance(typ, LegalizedScalarType):
        typ = typ.source_type
    else:
        raise RefusedInputError(f"@{function.name}: expected a generic {where}")
    if isinstance(typ, PointerType) and typ.address_space_id == 0:
        return 64
    if isinstance(typ, IntegerType) and 1 <= typ.bits <= (
        MAX_WIDE_BITS if wide else 64
    ):
        return typ.bits
    raise RefusedInputError(
        f"@{function.name}: unsupported AArch64 {where} type {type_text(typ)}"
    )


def check_leaf_types(function: MIFunction, *, wide: bool = False) -> bool:
    """Return whether selection needs the FP bank. Before wide
    integer lowering, allow its inputs."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    neon = policy.neon and not fast_tls(function)
    needs_fp = False
    for block in function.blocks:
        for arg in block.arguments:
            if (
                neon
                and vector_width(arg)
                and block not in (function.blocks[0], function.blocks[-1])
            ):
                needs_fp = True
            elif arg.type is not type_state:
                _width(function, "block argument", arg, wide=wide)
        for op in block.operations:
            if op.name in (I_InlineAsmCall, I_InlineAsmCallBr):
                # Each direct output has its own constraint.
                continue
            if wide and neon and op.name is I_Constant:
                pack_short_store(function, op)
            if neon and (
                mask_compare(op)
                or (op.name is I_Constant and shuffle_mask(op.results[0]))
                or (
                    (
                        op.name in VECTOR_TRANSFERS
                        or op.name in VECTOR_BINARY
                        or vector_builtin(op) is not None
                        or native_cast(op)
                        or (
                            op.name is I_SExt
                            and op.operands[0].value.owner.name is I_ICmp
                        )
                        or op.name in (I_Constant, I_UndefValue, I_PoisonValue)
                    )
                    and vector_width(op.results[0])
                )
            ):
                needs_fp = True
                continue
            if op.name is I_AtomicCmpXchg:
                # Its old value and success, which selection takes apart.
                _width(function, op.name.name, op.operands[1].value, wide=wide)
                continue
            for value in op.results:
                if value.type is not type_state and not only_without_code(value):
                    _width(function, op.name.name, value, wide=wide)
    return needs_fp


def only_without_code(value: Value) -> bool:
    """Whether only intrinsics that make no code read `value`, as the
    metadata of `llvm.experimental.noalias.scope.decl`. It is not
    selected."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is I_BuiltinCall
        and is_discarded_intrinsic(use.owner.props(BuiltinCallProperties).callee_name)
        for use in value.uses
    )


# ABI numbers are independent of TableGen's allocation order.
ARGUMENT_REGISTERS = (r.R_X0, r.R_X1, r.R_X2, r.R_X3, r.R_X4, r.R_X5, r.R_X6, r.R_X7)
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


# Facts, the extensions and pointer alignment the convention honors, and
# the indirect result.
_ARGUMENT_ATTRIBUTES = FACT_PARAMETER_ATTRIBUTES | {
    "signext",
    "zeroext",
    "align",
    "sret",
    "returned",
}


def _stack_slot(
    typ: LLVMType, offset: int, *, darwin: bool, unnamed: bool
) -> tuple[StackBlock, int]:
    # The slot spacing and the width actually accessed are separate.
    bits = typ.bits if isinstance(typ, IntegerType) else 64
    # LLVM preserves i1, i8 and i16 specifically. Other short integers
    # first legalize to a word, even on the packed ABI.
    size = 1 if bits in (1, 8) else 2 if bits == 16 else 4 if bits <= 32 else 8
    if darwin and unnamed and bits == 1:
        # Darwin passes a variadic boolean extended over the whole slot.
        size = 8
    align = size if darwin and not unnamed else 8
    offset = (offset + align - 1) & -align
    return StackBlock(offset, size, align), offset + align


def _locations(
    function: MIFunction,
    convention: int,
    types: tuple[LLVMType, ...],
    result: LLVMType,
    attributes: list[tuple[Attribute, ...]],
    fixed: int | None = None,
) -> list[Register | StackBlock]:
    """One location for each part of `types` (aarch64/isel/boundary.py)."""
    policy = function.policy
    # The driver restores the ABI plan before attaching the policy
    # when it reads a capture between ABI planning and selection.
    darwin = (
        policy.darwin
        if isinstance(policy, AArch64Policy)
        else (
            function.module is not None
            and is_darwin(function.module.target.triple.encode())
        )
    )
    if convention == CXX_FAST_TLS and darwin:
        if (
            types
            or fixed is not None
            or not (isinstance(result, PointerType) or result is typ_void)
        ):
            raise RefusedInputError(
                f"@{function.name}: unsupported cxx_fast_tlscc signature"
            )
        return []
    if convention not in (C, FAST):
        name = CALLING_CONVENTION_NAMES.get(convention, str(convention))
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 calling convention {name}"
        )
    # A result in memory takes its pointer in X8 in front of the arguments.
    regs: list[Register | StackBlock] = (
        [r.R_X8] if returns_in_memory(function.name, result) else []
    )
    offset = 0
    ordinary = 0
    for index, (typ, attrs) in enumerate(zip(types, attributes, strict=True)):
        for attr in attrs:
            if attr.name not in _ARGUMENT_ATTRIBUTES:
                raise RefusedInputError(
                    f"@{function.name}: unsupported argument attribute {attr.name}"
                )
        groups = abi_groups(function.name, typ)
        if any(attr.name == "sret" for attr in attrs):
            if (
                r.R_X8 in regs
                or not isinstance(typ, PointerType)
                or result is not typ_void
            ):
                raise RefusedInputError(f"@{function.name}: unsupported sret signature")
            regs.append(r.R_X8)
            continue
        unnamed = darwin and fixed is not None and index >= fixed
        for group in groups:
            count = len(group.parts)
            if group.kind is GroupKind.PAIR and not darwin:
                # Linux starts an i128 at an even register.
                ordinary += ordinary & 1
            if not unnamed and ordinary + count <= len(ARGUMENT_REGISTERS):
                regs.extend(ARGUMENT_REGISTERS[ordinary : ordinary + count])
                ordinary += count
                continue
            if group.kind is not GroupKind.SINGLE:
                # A pair or a block goes to the stack whole and leaves no
                # register to later arguments.
                ordinary = len(ARGUMENT_REGISTERS)
            if group.kind is not GroupKind.SINGLE:
                align = group.stack_align
                offset = (offset + align - 1) & -align
            for part in group.parts:
                slot, offset = _stack_slot(part, offset, darwin=darwin, unnamed=unnamed)
                regs.append(slot)
    return regs


def call_locations(
    function: MIFunction, call: Operation
) -> list[Register | StackBlock]:
    props = g.call_properties(call)
    if props.bundles:
        raise RefusedInputError(f"@{function.name}: unsupported call operand bundles")
    target = g.payload(call.operands[0].value)
    if isinstance(target, Function):
        if target.name.startswith("llvm."):
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 call @{target.name}"
            )
        if target.calling_convention and not props.calling_convention:
            name = CALLING_CONVENTION_NAMES.get(
                target.calling_convention, str(target.calling_convention)
            )
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 callee {name}"
            )
    types = _call_types(function, call)
    return _locations(
        function,
        props.calling_convention,
        types,
        props.function_type.return_type,
        [call_argument_attributes(call, k) for k in range(len(types))],
        len(tuple(props.function_type.parameter_types))
        if props.function_type.variable_arguments
        else None,
    )


def _hidden(function: MIFunction, call: Operation) -> int:
    """1 if `call` passes the pointer to its result in memory first."""
    result = g.call_properties(call).function_type.return_type
    return int(returns_in_memory(function.name, result))


def _call_types(function: MIFunction, call: Operation) -> tuple[LLVMType, ...]:
    """The types of a call's LLVM arguments: its parameters', whose parts
    are its first operands behind the pointer to a result in memory
    (aarch64/isel/boundary.py), then those of the operands a variadic call
    passes beyond them."""
    parameters = tuple(g.call_properties(call).function_type.parameter_types)
    passed = _hidden(function, call) + sum(
        len(abi_parts(function.name, t)) for t in parameters
    )
    extra = tuple(g.value_type(a) for a in g.call_arguments(call)[passed:])
    return parameters + extra


def call_part_arguments(function: MIFunction, call: Operation) -> list[int | None]:
    """For each argument operand of `call`, the LLVM argument it is a part
    of, whose attributes it has; None for the pointer to a result in
    memory."""
    hidden: list[int | None] = [None] * _hidden(function, call)
    return hidden + [
        index
        for index, typ in enumerate(_call_types(function, call))
        for _ in abi_parts(function.name, typ)
    ]


def leaf_convention(function: MIFunction) -> CallingConvention:
    """X8 carries an indirect result pointer outside the argument sequence."""
    decl = function.declaration
    args = function.entry().arguments[1:]
    results = function.exit().arguments[1:]
    if decl is not None:
        typ = decl.value_type
        assert isinstance(typ, FunctionType)
        inputs = _locations(
            function,
            decl.calling_convention,
            tuple(typ.parameter_types),
            typ.return_type,
            [a.attributes for a in decl.arguments],
            len(decl.arguments) if typ.variable_arguments else None,
        )
    else:
        inputs = _locations(
            function,
            0,
            tuple(g.value_type(arg) for arg in args),
            typ_void,
            [() for _ in args],
        )
    if len(args) != len(inputs) or len(results) > len(ARGUMENT_REGISTERS):
        raise RefusedInputError(
            f"@{function.name}: mismatched AArch64 ABI parameters or multiple returns"
        )
    return CallingConvention(
        arguments=[reg for reg in inputs if isinstance(reg, Register)],
        argument_locations=list(inputs),
        return_values=list(ARGUMENT_REGISTERS[: len(results)]),
        callee_saves=list(_SAVED),
        clobbers=0,
    )


def plan_aarch64_abi(function: MIFunction) -> None:
    """Constrain the generic entry and exit without inserting copies."""
    cc = leaf_convention(function)
    for block, regs in (
        (function.entry(), cc.argument_locations),
        (function.exit(), cc.return_values),
    ):
        for value, reg in zip(block.arguments[1:], regs, strict=True):
            if not isinstance(reg, Register):
                continue
            typ = value.type
            if not isinstance(typ, (LLVMValueType, LegalizedScalarType)):
                raise RefusedInputError(
                    f"@{function.name}: expected a generic ABI value"
                )
            value.type = replace(
                typ, register_constraint=boundary(function, value, reg)
            )
