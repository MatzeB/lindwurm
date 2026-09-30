"""Partial scalar integer legalization driven by a target legality policy.

The carrier records both the source width and the target register width.
Memory access and comparison widths are separate choices. Local extension
proofs avoid creating obvious redundant SExt/ZExt operations; broader
simplification remains a later concern.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Operation, OperationName, OpResult, Value
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.constants import ConstantInt
from llvm_ir.instructions import ICmp, Load, Predicate, Store
from llvm_ir.types import IntegerType
from llvm_ir.values import Value as LLVMValue
from mir.mifunction import MIFunction

from . import generic_ops as ops
from .abi_extensions import ABIExtension, ExtensionKind
from .llvm2mir import GeneratedSource, LegalizedIntegerType, LLVMSource, LLVMValueType


def legalize_integer_types(
    function: MIFunction, policy: IntegerLegalizationPolicy
) -> bool:
    """Widen non-native scalar integer SSA types, retaining their source width."""
    changed = False
    values: list[Value] = [
        argument for block in function for argument in block.arguments
    ]
    values.extend(result for block in function for op in block for result in op.results)
    for value in values:
        typ = value.type
        if not isinstance(typ, LLVMValueType) or not isinstance(
            typ.llvm_type, IntegerType
        ):
            continue
        width = policy.carrier_bits(typ.llvm_type.bits)
        if width is None or width == typ.llvm_type.bits:
            continue
        value.type = LegalizedIntegerType(typ.llvm_type.bits, width)
        changed = True
    return changed


def _source(operation: Operation) -> tuple[LLVMValue, int] | None:
    source = operation.properties
    if isinstance(source, LLVMSource):
        return source.value, getattr(source.value, "flags", 0)
    if isinstance(source, GeneratedSource) and source.operation_bits is None:
        return source.origin, source.flags
    return None


def _logical_bits(value: Value) -> int | None:
    typ = value.type
    if isinstance(typ, LegalizedIntegerType):
        return typ.source_bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, IntegerType):
        return typ.llvm_type.bits
    return None


def _constant(value: Value) -> ConstantInt | None:
    if not isinstance(value, OpResult):
        return None
    owner = value.owner
    source = owner.properties
    if owner.name is ops.I_Constant and isinstance(source, LLVMSource):
        constant = source.value
        return constant if isinstance(constant, ConstantInt) else None
    return None


def known_extended(value: Value, kind: ExtensionKind, width: int) -> bool:
    bits = _logical_bits(value)
    if bits is None:
        return False
    if bits >= width:
        return True
    constant = _constant(value)
    if constant is not None:
        # Legalized integer constants materialize their parser-normalized
        # signed value in the carrier, not just the low source bits.
        if kind is ExtensionKind.ZERO:
            return 0 <= constant.value < 1 << bits
        return -(1 << (bits - 1)) <= constant.value < 1 << (bits - 1)
    if not isinstance(value, OpResult):
        return False
    owner = value.owner
    if kind is ExtensionKind.ZERO and owner.name is ops.I_And:
        return any(
            (mask := _constant(operand.value)) is not None
            and mask.value == (1 << bits) - 1
            for operand in owner.operands
        )
    if owner.name is ops.I_ABIImport:
        extension = getattr(owner.properties, "extension", None)
        return (
            isinstance(extension, ABIExtension)
            and extension.kind is kind
            and extension.source_bits == bits
            and extension.extent_bits >= width
        )
    return False


def _masked_value(
    anchor: Operation, value: Value, typ: LegalizedIntegerType, origin: LLVMValue
) -> Value:
    block = anchor.block
    index = block.operations.index(anchor)
    mask = Operation(
        ops.I_Constant,
        block,
        LLVMSource(
            ConstantInt(
                type=IntegerType(typ.carrier_bits),
                value=(1 << typ.source_bits) - 1,
            )
        ),
    )
    mask_result = mask.add_result(typ)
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
    origin: LLVMValue,
) -> Value:
    if known_extended(value, kind, width):
        return value
    block = anchor.block
    name = ops.I_SExt if kind is ExtensionKind.SIGN else ops.I_ZExt
    extension = Operation(name, block, GeneratedSource(origin, operation_bits=width))
    extension.add_operand(value)
    result = extension.add_result(LLVMValueType(IntegerType(width)))
    block.operations.insert(block.operations.index(anchor), extension)
    return result


def _legalize_binary(
    function: MIFunction, operation: Operation, policy: IntegerLegalizationPolicy
) -> bool:
    assert len(operation.results) == 1
    assert len(operation.operands) == 2
    result = operation.results[0]
    typ = result.type
    source = _source(operation)
    if (
        not isinstance(typ, LegalizedIntegerType)
        or source is None
        or source[1]
        or any(operand.value.type != typ for operand in operation.operands)
    ):
        return False
    width = policy.binary_bits(operation.name, typ.source_bits)
    if width is None or width != typ.carrier_bits:
        return False

    block = operation.block
    origin = source[0]
    index = block.operations.index(operation)
    wide = Operation(
        operation.name,
        block,
        GeneratedSource(origin, operation_bits=typ.carrier_bits),
    )
    for operand in operation.operands:
        wide.add_operand(operand.value)
    wide_result = wide.add_result(typ)

    block.operations.insert(index, wide)
    normalized = _masked_value(operation, wide_result, typ, origin)

    replace_uses_with(result, normalized)
    name = function.value_names.pop(id(result), None)
    if name is not None:
        function.value_names[id(normalized)] = name
    invalidate_operation(operation)
    return True


_SIGNED_PREDICATES = (
    Predicate.SLT,
    Predicate.SLE,
    Predicate.SGT,
    Predicate.SGE,
)


def _legalize_compare(
    _function: MIFunction, operation: Operation, policy: IntegerLegalizationPolicy
) -> bool:
    assert len(operation.operands) == 2
    assert len(operation.results) == 1
    source = operation.properties
    if isinstance(source, LLVMSource) and isinstance(source.value, ICmp):
        origin = source.value
        predicate = origin.pred
        flags = origin.flags
    elif (
        isinstance(source, GeneratedSource)
        and source.operation_bits is None
        and source.predicate is not None
    ):
        origin = source.origin
        predicate = source.predicate
        flags = source.flags
    else:
        return False
    if flags:
        return False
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
    operation.properties = GeneratedSource(
        origin, predicate=predicate, operation_bits=width
    )
    return True


def _legalize_load(
    _function: MIFunction, operation: Operation, policy: IntegerLegalizationPolicy
) -> bool:
    assert len(operation.operands) in (1, 2)
    assert len(operation.results) in (1, 2)
    source = operation.properties
    if not isinstance(source, LLVMSource):
        return False
    origin = source.value
    assert isinstance(origin, Load)
    typ = origin.type
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if origin.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    operation.properties = GeneratedSource(origin, memory_bits=width)
    return True


def _legalize_store(
    _function: MIFunction, operation: Operation, policy: IntegerLegalizationPolicy
) -> bool:
    assert len(operation.operands) in (2, 3)
    assert len(operation.results) in (0, 1)
    source = operation.properties
    if not isinstance(source, LLVMSource):
        return False
    origin = source.value
    assert isinstance(origin, Store)
    typ = origin.operands[Store.OP_value].type
    if not isinstance(typ, IntegerType):
        return False
    width = policy.memory_bits(typ.bits)
    if origin.ordering is not None and width != typ.bits:
        raise ValueError(f"Atomic i{typ.bits} memory access is not legalized")
    if width != typ.bits:
        value = operation.operands[Store.OP_value].value
        value_type = value.type
        if isinstance(value_type, LegalizedIntegerType) and not known_extended(
            value, ExtensionKind.ZERO, width
        ):
            operation.operands[Store.OP_value].set(
                _masked_value(operation, value, value_type, origin)
            )
    operation.properties = GeneratedSource(origin, memory_bits=width)
    return True


type Legalizer = Callable[[MIFunction, Operation, IntegerLegalizationPolicy], bool]


class IntegerLegalizationPolicy:
    """Target choices and overridable handlers for scalar integer operations."""

    __slots__ = ("legalizers",)

    def __init__(self) -> None:
        self.legalizers: dict[OperationName, Legalizer] = {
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

    def binary_bits(self, name: OperationName, source_bits: int) -> int | None:
        raise NotImplementedError

    def comparison_bits(self, source_bits: int) -> int | None:
        raise NotImplementedError

    def memory_bits(self, source_bits: int) -> int:
        raise NotImplementedError


def legalize_integer_operations(
    function: MIFunction, policy: IntegerLegalizationPolicy
) -> bool:
    """Apply supported scalar operation and memory width rules."""
    changed = False
    for block in function:
        for operation in tuple(block.operations):
            legalizer = policy.legalizers.get(operation.name)
            if legalizer is not None:
                changed |= legalizer(function, operation, policy)
    return changed
