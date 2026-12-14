"""insert_extract_value.md: the rules of `insertvalue` and `extractvalue`.

`simplify_insertvalue()` and `simplify_extractvalue()` are LLVM 23's
simplifyInsertValueInst and simplifyExtractValueInst: constant folding of
aggregates (fields of zero, undef and poison aggregates are such values of
the field type; results take the form LLVM's uniquing gives them), poison
and undef insertions, inserting an extracted field back, extracting
through a chain of insertions, and the multiply-by-one overflow tuple. The
index path is in the properties (`indices`).
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation
from isel import generic_ops as ops
from isel.generic_ops import I_ExtractValue, I_InsertValue
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantDataSequential,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    PoisonValue,
    UndefValue,
)
from llvm_ir.types import ArrayType, IntegerType, StructType, VectorType
from llvm_ir.types import Type as LLVMType

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    constant_elements,
    intrinsic,
    is_poison,
    null_of,
    producer,
    splat,
    term_type,
    undef,
)
from .icmp import boolean, boolean_type
from .poison import guaranteed_not_poison


def _indices(properties: object) -> tuple[int, ...] | None:
    if isinstance(properties, Operation):
        return properties.props(ops.IndicesProperties).indices
    return None


def _field_types(typ: LLVMType) -> list[LLVMType] | None:
    if isinstance(typ, StructType):
        return list(typ.element_types)
    if isinstance(typ, ArrayType):
        return [typ.element_type] * typ.num_elements
    return None


def _fields(constant: Constant) -> list[Constant] | None:
    """The fields of a constant struct or array."""
    types = _field_types(constant.type)
    if types is None:
        return None
    if isinstance(constant, UndefValue):
        kind = PoisonValue if isinstance(constant, PoisonValue) else UndefValue
        return [kind(type=typ) for typ in types]
    if isinstance(constant, ConstantAggregateZero):
        nulls: list[Constant] = []
        for typ in types:
            null = null_of(typ)
            if null is None:
                return None
            nulls.append(null)
        return nulls
    if isinstance(constant, ConstantStruct | ConstantArray):
        fields: list[Constant] = []
        for field in constant.operands:
            if not isinstance(field, Constant):
                return None
            fields.append(field)
        return fields
    if isinstance(constant, ConstantDataSequential) and isinstance(
        constant.type, ArrayType
    ):
        element = constant.type.element_type
        if isinstance(element, IntegerType) and element.bits == 8:
            return [
                ConstantInt(type=element, value=byte - 256 if byte > 127 else byte)
                for byte in constant.data_elements
            ]
    return None


def _field(constant: Constant, index: int) -> Constant | None:
    """`_fields(constant)[index]`, without making the others."""
    typ = constant.type
    if isinstance(typ, StructType):
        count = len(typ.element_types)
    elif isinstance(typ, ArrayType):
        count = typ.num_elements
    else:
        return None
    if not 0 <= index < count:
        return None
    member = (
        typ.element_types[index] if isinstance(typ, StructType) else typ.element_type
    )
    if isinstance(constant, UndefValue):
        return (PoisonValue if isinstance(constant, PoisonValue) else UndefValue)(
            type=member
        )
    if isinstance(constant, ConstantAggregateZero):
        return null_of(member)
    if isinstance(constant, ConstantStruct | ConstantArray):
        field = constant.operands[index]
        return field if isinstance(field, Constant) else None
    if (
        isinstance(constant, ConstantDataSequential)
        and isinstance(member, IntegerType)
        and member.bits == 8
    ):
        byte = constant.data_elements[index]
        return ConstantInt(type=member, value=byte - 256 if byte > 127 else byte)
    return None


def _is_null(constant: Constant) -> bool:
    if isinstance(constant, ConstantAggregateZero | ConstantPointerNull):
        return True
    if isinstance(constant, ConstantInt):
        return constant.value == 0
    if isinstance(constant, ConstantFP):
        return constant.bits == 0
    return False


def aggregate_constant(fields: list[Constant], typ: LLVMType) -> Constant:
    """The struct or array constant of `fields`, as LLVM's uniquing would
    give it: whole poison, undef or zero where all fields are."""
    if fields and all(isinstance(f, PoisonValue) for f in fields):
        return PoisonValue(type=typ)
    if fields and all(isinstance(f, UndefValue) for f in fields):
        return UndefValue(type=typ)
    if all(_is_null(f) for f in fields):
        return ConstantAggregateZero(type=typ)
    if isinstance(typ, StructType):
        return ConstantStruct(typ, fields)
    return ConstantArray(typ, fields)


def extract_constant(constant: Constant, indices: Sequence[int]) -> Constant | None:
    """extractvalue.constant: LLVM's ConstantFoldExtractValueInstruction."""
    for index in indices:
        field = _field(constant, index)
        if field is None:
            return None
        constant = field
    return constant


def _insert(
    aggregate: Constant, value: Constant, indices: Sequence[int]
) -> Constant | None:
    """insertvalue.constant: LLVM's ConstantFoldInsertValueInstruction."""
    if not indices:
        return value
    fields = _fields(aggregate)
    index = indices[0]
    if fields is None or not 0 <= index < len(fields):
        return None
    inner = _insert(fields[index], value, indices[1:])
    if inner is None:
        return None
    fields[index] = inner
    return aggregate_constant(fields, aggregate.type)


def _recognized_undef(ctx: SimplifyContext, term: Term) -> bool:
    """The undef matcher: undef or poison, also an aggregate or vector of
    nothing else."""
    if undef(ctx, term):
        return True
    if not ctx.use_undef:
        return False
    constant = as_constant(term)
    if constant is None:
        return False
    parts = _fields(constant)
    if parts is None:
        # A scalar is its own lane: no parts to look into.
        if not isinstance(constant.type, VectorType):
            return False
        parts = constant_elements(constant)
    return bool(parts) and all(
        isinstance(part, UndefValue) or _recognized_undef(ctx, part) for part in parts
    )


def simplify_insertvalue(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    _typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """insertvalue.constant, insertvalue.holes and
    insertvalue.extract-roundtrip."""
    indices = _indices(properties)
    if indices is None:
        return None
    aggregate, value = operands[0], operands[1]
    aggregate_constant, value_constant = as_constant(aggregate), as_constant(value)
    if aggregate_constant is not None and value_constant is not None:
        return _insert(aggregate_constant, value_constant, indices)
    # insertvalue.holes
    if is_poison(value) or (
        _recognized_undef(ctx, value) and guaranteed_not_poison(aggregate)
    ):
        return aggregate
    # insertvalue.extract-roundtrip
    extract = producer(value, I_ExtractValue)
    if extract is not None and _indices(extract.properties) == indices:
        source = extract.operands[0].value
        if term_type(source) == term_type(aggregate):
            if is_poison(aggregate) or (
                _recognized_undef(ctx, aggregate) and guaranteed_not_poison(source)
            ):
                return source
            if source is aggregate:
                return aggregate
    return None


def simplify_extractvalue(
    _ctx: SimplifyContext,
    operands: Sequence[Term],
    _typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """extractvalue.constant, extractvalue.insert-chain and
    extractvalue.umul-overflow-one."""
    indices = _indices(properties)
    if indices is None:
        return None
    aggregate = operands[0]
    constant = as_constant(aggregate)
    if constant is not None:
        return extract_constant(constant, indices)
    # extractvalue.insert-chain: back through insertions of other fields
    current = aggregate
    seen: list[Term] = []
    while True:
        insertion = producer(current, I_InsertValue)
        if insertion is None or any(current is other for other in seen):
            break
        seen.append(current)
        inserted = _indices(insertion.properties)
        if inserted is None:
            break
        common = min(len(inserted), len(indices))
        if inserted[:common] == indices[:common]:
            if len(inserted) == len(indices):
                return insertion.operands[1].value
            break
        current = insertion.operands[0].value
    # extractvalue.umul-overflow-one
    found = intrinsic(aggregate)
    if (
        found is not None
        and found[0] == "llvm.umul.with.overflow"
        and len(indices) == 1
    ):
        x, y = found[1][0], found[1][1]
        other = x if splat(y) == 1 else y if splat(x) == 1 else None
        if other is not None:
            if indices[0] == 0:
                return other
            operand_type = term_type(other)
            if operand_type is not None:
                return boolean(boolean_type(operand_type), False)
    return None
