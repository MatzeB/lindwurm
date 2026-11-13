"""Scalar type and operation legalization driven by a target policy.

The carrier retains the logical integer/pointer type and target register width.
Integer consumers extend when high bits matter. Pointers retain their address
space, and the target chooses their carrier using the module's data layout.
Memory access and comparison widths are separate choices. Local extension
proofs avoid creating obvious redundant SExt/ZExt operations; broader
simplification remains a later concern.

The operation legalizers are `R_LEGALIZE_*` rewrite rules; a policy runs the
ones it is given, `SCALAR_LEGALIZATION_RULES` by default.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field, replace

from ir.ir import Operation, OperationName, Value
from llvm_ir.constants import ConstantPointerNull
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import FLAG_DISJOINT, Predicate, Store
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction

from . import generic_ops as ops
from . import matchers as g
from .abi_extensions import ExtensionKind
from .generic_ops import LegalizedScalarType, LLVMSourceProperties, LLVMValueType
from .rewrite import (
    RewriteContext,
    RewriteRule,
    apply_rewrites,
    rewrite_operation,
    rewrites_of,
)


def legalize_scalar_types(
    function: MIFunction, policy: ScalarLegalizationPolicy
) -> bool:
    """Assign integer/pointer carriers while preserving each logical source type."""
    layout = function.data_layout
    changed = False
    values: list[Value] = [
        argument for block in function for argument in block.arguments
    ]
    values.extend(result for block in function for op in block for result in op.results)
    for value in values:
        changed |= _legalize_scalar_type(value, policy, layout)
    return changed


def _legalize_scalar_type(
    value: Value, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> bool:
    typ = value.type
    if not isinstance(typ, LLVMValueType):
        return False
    legalized = legalize_type(typ.llvm_type, policy, layout)
    if not isinstance(legalized, LegalizedScalarType):
        return False
    value.type = replace(
        legalized,
        register_constraint=typ.register_constraint,
        abi_extension=typ.abi_extension,
    )
    return True


def legalize_type(
    source_type: LLVMType, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> LLVMValueType | LegalizedScalarType:
    """Choose a MIR type, also for members exposed by aggregate expansion."""
    if isinstance(source_type, IntegerType):
        width = policy.carrier_bits(source_type.bits)
    elif isinstance(source_type, PointerType):
        width = policy.pointer_carrier_bits(source_type, layout)
    else:
        return LLVMValueType(source_type)
    if width is None:
        return LLVMValueType(source_type)
    return LegalizedScalarType(source_type, width)


def _logical_bits(value: Value) -> int | None:
    typ = value.type
    if isinstance(typ, LegalizedScalarType) and isinstance(
        typ.source_type, IntegerType
    ):
        return typ.source_type.bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, IntegerType):
        return typ.llvm_type.bits
    return None


def _legalize_null_pointer(
    _ctx: ScalarLegalizationContext, operation: Operation
) -> bool:
    assert not operation.operands and len(operation.results) == 1
    source = operation.properties
    assert isinstance(source, LLVMSourceProperties)
    typ = operation.results[0].type
    if not isinstance(source.value, ConstantPointerNull) or not isinstance(
        typ, LegalizedScalarType
    ):
        return False
    assert isinstance(typ.source_type, PointerType)
    operation.name = ops.I_IConst
    operation.properties = ops.IConstProperties(0)
    return True


R_LEGALIZE_NULL_POINTER = RewriteRule(
    _legalize_null_pointer, operations=(ops.I_Constant,)
)


def _legalize_undefined(_ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    assert not operation.operands and len(operation.results) == 1
    if not isinstance(operation.results[0].type, LegalizedScalarType):
        return False
    operation.name = ARBITRARY
    operation.properties = ArbitraryProperties()
    return True


R_LEGALIZE_UNDEFINED = RewriteRule(
    _legalize_undefined, operations=(ops.I_UndefValue, ops.I_PoisonValue)
)


def known_extended(value: Value, kind: ExtensionKind, width: int) -> bool:
    bits = _logical_bits(value)
    if bits is None:
        return False
    if bits >= width:
        return True
    typ = value.type
    if isinstance(typ, (LLVMValueType, LegalizedScalarType)):
        extension = typ.abi_extension
        if (
            extension is not None
            and extension.kind is kind
            and extension.source_bits == bits
            and extension.extent_bits >= width
        ):
            return True
    constant = g.int_constant(value)
    if constant is not None:
        # Legalized integer constants materialize their parser-normalized
        # signed value in the carrier, not just the low source bits.
        if kind is ExtensionKind.ZERO:
            return 0 <= constant < 1 << bits
        return -(1 << (bits - 1)) <= constant < 1 << (bits - 1)
    owner = value.owner
    if kind is ExtensionKind.ZERO and owner.name is ops.I_And:
        assert isinstance(owner, Operation)
        return any(
            (mask := g.int_constant(operand.value)) is not None
            and mask == (1 << bits) - 1
            for operand in owner.operands
        )
    return False


def _masked_value(anchor: Operation, value: Value, typ: LegalizedScalarType) -> Value:
    assert isinstance(typ.source_type, IntegerType)
    block = anchor.block
    index = block.operations.index(anchor)
    constant = g.int_constant(value)
    if constant is not None:
        folded = Operation(
            ops.I_IConst,
            block,
            ops.IConstProperties(constant & ((1 << typ.source_type.bits) - 1)),
        )
        result = folded.add_result(typ)
        block.operations.insert(index, folded)
        return result
    mask = Operation(
        ops.I_IConst,
        block,
        ops.IConstProperties((1 << typ.source_type.bits) - 1),
    )
    mask_result = mask.add_result(
        LegalizedScalarType(IntegerType(typ.carrier_bits), typ.carrier_bits)
    )
    truncate = Operation(
        ops.I_And,
        block,
        ops.BinOpProperties(operation_bits=typ.carrier_bits),
    )
    truncate.add_operand(value)
    truncate.add_operand(mask_result)
    normalized = truncate.add_result(typ)
    block.operations[index:index] = (mask, truncate)
    return normalized


def extend_before(
    anchor: Operation, value: Value, kind: ExtensionKind, width: int
) -> Value:
    if known_extended(value, kind, width):
        return value
    block = anchor.block
    name = ops.I_SExt if kind is ExtensionKind.SIGN else ops.I_ZExt
    extension = Operation(
        name,
        block,
        ops.CastProperties(operation_bits=width),
    )
    extension.add_operand(value)
    # Legalization has run: the result is a carrier of its own width.
    result = extension.add_result(LegalizedScalarType(IntegerType(width), width))
    block.operations.insert(block.operations.index(anchor), extension)
    return result


def _legalize_binary(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.results) == 1
    assert len(operation.operands) == 2
    bits = _logical_bits(operation.results[0])
    properties = operation.props(ops.BinOpProperties)
    if bits is None or properties.operation_bits is not None:
        return False
    assert all(_logical_bits(operand.value) == bits for operand in operation.operands)
    width = policy.binary_bits(operation.name, bits)
    if width is None:
        return False
    # Wrapping arithmetic and bitwise operations depend only on low bits.
    # Dropping poison-producing nsw/nuw flags is a valid refinement; they
    # would not hold above the logical width. `disjoint` still does where it
    # counts: carries only move up, so adding gives the same low bits.
    operation.properties = replace(
        properties, flags=properties.flags & FLAG_DISJOINT, operation_bits=width
    )
    return True


R_LEGALIZE_BINARY = RewriteRule(
    _legalize_binary,
    operations=(ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor),
)

_SIGNED_PREDICATES = (
    Predicate.SLT,
    Predicate.SLE,
    Predicate.SGT,
    Predicate.SGE,
)


def _legalize_compare(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) == 2
    assert len(operation.results) == 1
    properties = operation.props(ops.CompareProperties)
    if properties.operation_bits is not None:
        return False
    predicate = properties.pred
    bits = _logical_bits(operation.operands[0].value)
    if bits is None or bits != _logical_bits(operation.operands[1].value):
        return False
    width = policy.comparison_bits(bits)
    if width is None:
        return False
    if width != bits:
        kind = (
            ExtensionKind.SIGN
            if predicate in _SIGNED_PREDICATES
            else ExtensionKind.ZERO
        )
        for operand in operation.operands:
            operand.set(extend_before(operation, operand.value, kind, width))
    operation.properties = replace(properties, operation_bits=width)
    return True


R_LEGALIZE_COMPARE = RewriteRule(_legalize_compare, operations=(ops.I_ICmp,))


def _legalize_load(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) in (1, 2)
    assert len(operation.results) in (1, 2)
    properties = operation.props(ops.MemoryAccessProperties)
    if properties.memory_bits is not None:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if properties.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    operation.properties = replace(properties, memory_bits=width)
    return True


R_LEGALIZE_LOAD = RewriteRule(_legalize_load, operations=(ops.I_Load,))


def _legalize_store(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    policy = ctx.policy
    assert len(operation.operands) in (2, 3)
    assert len(operation.results) in (0, 1)
    properties = operation.props(ops.MemoryAccessProperties)
    if properties.memory_bits is not None:
        return False
    typ = g.value_type(operation.operands[Store.OP_value].value)
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if properties.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    if width != typ.bits:
        value = operation.operands[Store.OP_value].value
        value_type = value.type
        if isinstance(value_type, LegalizedScalarType) and not known_extended(
            value, ExtensionKind.ZERO, width
        ):
            operation.operands[Store.OP_value].set(
                _masked_value(operation, value, value_type)
            )
    operation.properties = replace(properties, memory_bits=width)
    return True


R_LEGALIZE_STORE = RewriteRule(_legalize_store, operations=(ops.I_Store,))

# The generic constant, undef/poison, binary, comparison, load and store rules.
SCALAR_LEGALIZATION_RULES = (
    R_LEGALIZE_NULL_POINTER,
    R_LEGALIZE_UNDEFINED,
    R_LEGALIZE_BINARY,
    R_LEGALIZE_COMPARE,
    R_LEGALIZE_LOAD,
    R_LEGALIZE_STORE,
)


@dataclass(slots=True)
class ScalarLegalizationContext(RewriteContext):
    policy: ScalarLegalizationPolicy = field(repr=False)


class ScalarLegalizationPolicy:
    """Target scalar carrier choices and the operation rules, by default
    `SCALAR_LEGALIZATION_RULES`; a target passes its own selection."""

    __slots__ = ("rewrites",)

    def __init__(
        self,
        rules: Iterable[
            RewriteRule[ScalarLegalizationContext]
        ] = SCALAR_LEGALIZATION_RULES,
    ) -> None:
        self.rewrites = rewrites_of(*rules)

    def carrier_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def pointer_carrier_bits(
        self, source_type: PointerType, layout: DataLayout
    ) -> int | None:
        """Leave unsupported pointer representations for a later phase."""
        return None

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        raise NotImplementedError

    def comparison_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def memory_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError


def legalize_operation(
    function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    """Legalize one operation as `legalize_scalar_operations()` would."""
    return rewrite_operation(
        policy.rewrites, ScalarLegalizationContext(function, policy), operation
    )


def legalize_scalar_operations(
    function: MIFunction, policy: ScalarLegalizationPolicy
) -> bool:
    """Apply target scalar operation, constant and memory rules, to the
    operations in their definition order: what the rules make follows the
    order in which they are visited."""
    sort_into_definition_order(function.blocks)
    return apply_rewrites(policy.rewrites, ScalarLegalizationContext(function, policy))
