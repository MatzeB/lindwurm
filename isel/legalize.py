"""Scalar type and operation legalization driven by a target policy.

The carrier retains the logical integer/pointer type and target register width.
Integer consumers extend when high bits matter. Pointers retain their address
space, and the target chooses their carrier using the module's data layout.
Memory access and comparison widths are separate choices. Local extension
proofs avoid creating obvious redundant SExt/ZExt operations; broader
simplification remains a later concern.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace

from ir.ir import Operation, OperationName, Value
from isel.generic_ops import GenericAttributes
from llvm_ir.constants import ConstantFP, ConstantInt, ConstantPointerNull
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import FLAG_DISJOINT, Predicate, Store
from llvm_ir.types import IntegerType, PointerType, typ_double, typ_float
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import Value as LLVMValue
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction

from . import generic_ops as ops
from . import matchers as g
from .abi_extensions import ExtensionKind
from .generic_ops import GeneratedSource, LegalizedScalarType, LLVMSource, LLVMValueType


def legalize_scalar_types(
    function: MIFunction, policy: ScalarLegalizationPolicy, layout: DataLayout
) -> bool:
    """Assign integer/pointer carriers while preserving each logical source type."""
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


def _properties(operation: Operation) -> object:
    source = operation.properties
    while isinstance(source, GenericAttributes):
        source = source.source
    return source


def _set_source(operation: Operation, source: GeneratedSource) -> None:
    properties = operation.properties
    if isinstance(properties, GenericAttributes):
        properties.source = source
    else:
        operation.properties = source


def _source(operation: Operation) -> tuple[LLVMValue | None, int] | None:
    source = _properties(operation)
    if (
        source is None
        and isinstance(operation.properties, GenericAttributes)
        and g.attr(operation, "operation_bits") is None
    ):
        return None, g.attr(operation, "flags", 0)
    if isinstance(source, LLVMSource):
        return source.value, getattr(source.value, "flags", 0)
    if isinstance(source, GeneratedSource) and source.operation_bits is None:
        return source.origin, source.flags
    return None


def _logical_bits(value: Value) -> int | None:
    typ = value.type
    if isinstance(typ, LegalizedScalarType) and isinstance(
        typ.source_type, IntegerType
    ):
        return typ.source_type.bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, IntegerType):
        return typ.llvm_type.bits
    return None


def _legalize_constant(
    _function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    assert not operation.operands and len(operation.results) == 1
    source = operation.properties
    assert isinstance(source, LLVMSource)
    constant = source.value
    if isinstance(constant, ConstantFP) and constant.type in (typ_float, typ_double):
        operation.name = ops.I_FConst
        operation.properties = ops.FloatConstant(constant.bits)
        return True
    if isinstance(constant, ConstantInt):
        assert isinstance(constant.type, IntegerType)
        if policy.carrier_bits(constant.type.bits) is None:
            return False
        value = constant.value
    elif isinstance(constant, ConstantPointerNull):
        typ = operation.results[0].type
        if not isinstance(typ, LegalizedScalarType):
            return False
        assert isinstance(typ.source_type, PointerType)
        value = 0
    else:
        return False
    operation.name = ops.I_IConst
    operation.properties = ops.IntConstant(value)
    return True


def _legalize_undefined(
    _function: MIFunction, operation: Operation, _policy: ScalarLegalizationPolicy
) -> bool:
    assert not operation.operands and len(operation.results) == 1
    assert operation.properties is None
    if not isinstance(operation.results[0].type, LegalizedScalarType):
        return False
    operation.name = ARBITRARY
    operation.properties = ArbitraryProperties()
    return True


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


def _masked_value(
    anchor: Operation, value: Value, typ: LegalizedScalarType, origin: LLVMValue | None
) -> Value:
    assert isinstance(typ.source_type, IntegerType)
    block = anchor.block
    index = block.operations.index(anchor)
    constant = g.int_constant(value)
    if constant is not None:
        folded = Operation(
            ops.I_IConst,
            block,
            ops.IntConstant(constant & ((1 << typ.source_type.bits) - 1)),
        )
        result = folded.add_result(typ)
        block.operations.insert(index, folded)
        return result
    mask = Operation(
        ops.I_IConst,
        block,
        ops.IntConstant((1 << typ.source_type.bits) - 1),
    )
    mask_result = mask.add_result(
        LegalizedScalarType(IntegerType(typ.carrier_bits), typ.carrier_bits)
    )
    truncate = Operation(
        ops.I_And,
        block,
        GeneratedSource(origin, operation_bits=typ.carrier_bits),
    )
    truncate.add_operand(value)
    truncate.add_operand(mask_result)
    normalized = truncate.add_result(typ)
    block.operations[index:index] = (mask, truncate)
    return normalized


def extend_before(
    anchor: Operation,
    value: Value,
    kind: ExtensionKind,
    width: int,
    origin: LLVMValue | None,
) -> Value:
    if known_extended(value, kind, width):
        return value
    block = anchor.block
    name = ops.I_SExt if kind is ExtensionKind.SIGN else ops.I_ZExt
    extension = Operation(name, block, GeneratedSource(origin, operation_bits=width))
    extension.add_operand(value)
    # Legalization has run: the result is a carrier of its own width.
    result = extension.add_result(LegalizedScalarType(IntegerType(width), width))
    block.operations.insert(block.operations.index(anchor), extension)
    return result


def _legalize_binary(
    _function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    assert len(operation.results) == 1
    assert len(operation.operands) == 2
    bits = _logical_bits(operation.results[0])
    source = _source(operation)
    if bits is None or source is None:
        return False
    assert all(_logical_bits(operand.value) == bits for operand in operation.operands)
    width = policy.binary_bits(operation.name, bits)
    if width is None:
        return False
    # Wrapping arithmetic and bitwise operations depend only on low bits.
    # Dropping poison-producing nsw/nuw flags is a valid refinement; they
    # would not hold above the logical width. `disjoint` still does where it
    # counts: carries only move up, so adding gives the same low bits.
    flags = source[1] & FLAG_DISJOINT
    _set_source(operation, GeneratedSource(source[0], flags, operation_bits=width))
    return True


_SIGNED_PREDICATES = (
    Predicate.SLT,
    Predicate.SLE,
    Predicate.SGT,
    Predicate.SGE,
)


def _legalize_compare(
    _function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    assert len(operation.operands) == 2
    assert len(operation.results) == 1
    source = _source(operation)
    predicate = g.attr(operation, "pred")
    if source is None or not isinstance(predicate, Predicate):
        return False
    origin = source[0]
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
            operand.set(extend_before(operation, operand.value, kind, width, origin))
    _set_source(
        operation, GeneratedSource(origin, predicate=predicate, operation_bits=width)
    )
    return True


def _legalize_load(
    _function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    assert len(operation.operands) in (1, 2)
    assert len(operation.results) in (1, 2)
    source = _source(operation)
    if source is None or g.attr(operation, "memory_bits") is not None:
        return False
    origin = source[0]
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if g.attr(operation, "ordering") is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    _set_source(operation, GeneratedSource(origin, memory_bits=width))
    return True


def _legalize_store(
    _function: MIFunction, operation: Operation, policy: ScalarLegalizationPolicy
) -> bool:
    assert len(operation.operands) in (2, 3)
    assert len(operation.results) in (0, 1)
    source = _source(operation)
    if source is None or g.attr(operation, "memory_bits") is not None:
        return False
    origin = source[0]
    typ = g.value_type(operation.operands[Store.OP_value].value)
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if width is None:
        return False
    if g.attr(operation, "ordering") is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    if width != typ.bits:
        value = operation.operands[Store.OP_value].value
        value_type = value.type
        if isinstance(value_type, LegalizedScalarType) and not known_extended(
            value, ExtensionKind.ZERO, width
        ):
            operation.operands[Store.OP_value].set(
                _masked_value(operation, value, value_type, origin)
            )
    _set_source(operation, GeneratedSource(origin, memory_bits=width))
    return True


type Legalizer = Callable[[MIFunction, Operation, ScalarLegalizationPolicy], bool]


class ScalarLegalizationPolicy:
    """Target scalar carrier choices and overridable scalar operation handlers."""

    __slots__ = ("legalizers",)

    def __init__(self) -> None:
        self.legalizers: dict[OperationName, Legalizer] = {
            ops.I_Constant: _legalize_constant,
            ops.I_UndefValue: _legalize_undefined,
            ops.I_PoisonValue: _legalize_undefined,
            ops.I_Add: _legalize_binary,
            ops.I_Sub: _legalize_binary,
            ops.I_Mul: _legalize_binary,
            ops.I_And: _legalize_binary,
            ops.I_Or: _legalize_binary,
            ops.I_Xor: _legalize_binary,
            ops.I_ICmp: _legalize_compare,
            ops.I_Load: _legalize_load,
            ops.I_Store: _legalize_store,
        }

    def set_legalizer(self, name: OperationName, legalizer: Legalizer) -> None:
        """Replace a default rule or register a target-specific operation."""
        self.legalizers[name] = legalizer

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
    """Redispatch when a rewrite changes opcode, e.g. Constant -> FloatConstant."""
    changed = False
    seen: set[OperationName] = set()
    while (rule := policy.legalizers.get(operation.name)) is not None:
        name = operation.name
        assert name not in seen, "Cycle in scalar legalization rules"
        seen.add(name)
        changed |= rule(function, operation, policy)
        if operation.name is name:
            break
    return changed


def legalize_scalar_operations(
    function: MIFunction, policy: ScalarLegalizationPolicy
) -> bool:
    """Apply target scalar operation, constant and memory rules."""
    changed = False
    for block in function:
        for operation in tuple(block.operations):
            changed |= legalize_operation(function, operation, policy)
    return changed
