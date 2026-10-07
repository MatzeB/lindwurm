"""load.md: folding loads from constant globals.

`simplify_load()` is LLVM 23's simplifyLoadInst: a constant pointer folds
with ConstantFoldLoadFromConstPtr, otherwise a load from a constant global
with a definitive initializer folds if the initializer is uniform or the
pointer is a constant offset from the global, also through the
invariant-group intrinsics. Folding reads the initializer at the offset:
an element of the loaded type exactly there, poison out of bounds, a
uniform initializer, or its bytes in the data layout's order
(FoldReinterpretLoadFromConst), undefined and zero bytes reading as zero.
The operands are the pointer and, mostly, a state.
"""

from __future__ import annotations

from collections.abc import Sequence

from llvm_ir.constant_bytes import (
    constant_global_address,
    has_definitive_constant_initializer,
)
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantByte,
    ConstantDataSequential,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.float_format import FORMATS
from llvm_ir.globals import GlobalVariable
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    VectorType,
)
from llvm_ir.types import Type as LLVMType

from .casts import fold_bitcast
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    constant_elements,
    property_attribute,
    scalar,
    signed,
)
from .value_tracking import strip_offsets, underlying_object

# What FoldReinterpretLoadFromConst reads at most.
_MAX_BYTES = 32


def _is_null(constant: Constant) -> bool:
    """Constant::isNullValue, also of aggregates of null values."""
    if isinstance(constant, ConstantAggregateZero | ConstantPointerNull):
        return True
    if isinstance(constant, ConstantInt | ConstantByte):
        return constant.value == 0
    if isinstance(constant, ConstantFP):
        return constant.bits == 0
    if isinstance(constant, ConstantDataSequential):
        return not any(constant.data_elements)
    if isinstance(constant, ConstantArray | ConstantStruct | ConstantVector):
        return all(
            isinstance(element, Constant) and _is_null(element)
            for element in constant.operands
        )
    return False


def _is_all_ones(constant: Constant) -> bool:
    """Constant::isAllOnesValue: integers, floats and vector splats."""
    typ = constant.type
    if isinstance(constant, ConstantInt):
        assert isinstance(typ, IntegerType)
        return constant.value & ((1 << typ.bits) - 1) == (1 << typ.bits) - 1
    if isinstance(constant, ConstantFP):
        fmt = FORMATS.get(typ)
        return fmt is not None and constant.bits == (1 << fmt.bits) - 1
    if isinstance(typ, VectorType):
        lanes = constant_elements(constant)
        return (
            lanes is not None
            and bool(lanes)
            and all(_is_all_ones(lane) for lane in lanes)
        )
    return False


def _null_of(typ: LLVMType) -> Constant | None:
    if isinstance(typ, VectorType | StructType | ArrayType):
        return ConstantAggregateZero(type=typ)
    if isinstance(typ, IntegerType):
        return ConstantInt(type=typ, value=0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(type=typ)
    if typ in FORMATS:
        return ConstantFP(type=typ, bits=0)
    return None


def _all_ones_of(typ: LLVMType) -> Constant | None:
    element = scalar(typ)
    if isinstance(element, IntegerType):
        return all_ones(typ)
    fmt = FORMATS.get(element)
    if fmt is None:
        return None
    lane = ConstantFP(type=element, bits=(1 << fmt.bits) - 1)
    if isinstance(typ, VectorType):
        return ConstantVector(typ, [lane] * typ.num_elements)
    return lane


def _uniform(
    layout: DataLayout, initializer: Constant, typ: LLVMType
) -> Constant | None:
    """LLVM's ConstantFoldLoadFromUniformValue."""
    if isinstance(initializer, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(initializer, UndefValue):
        return UndefValue(type=typ)
    try:
        if layout.size_in_bits(initializer.type) != 8 * layout.store_size(
            initializer.type
        ):
            return None
    except LayoutError:
        return None
    if _is_null(initializer):
        return _null_of(typ)
    element = scalar(typ)
    if _is_all_ones(initializer) and (
        isinstance(element, IntegerType) or element in FORMATS
    ):
        return _all_ones_of(typ)
    return None


def _element_at(layout: DataLayout, constant: Constant, offset: int) -> Constant | None:
    """LLVM's getConstantAtOffset: the element that starts exactly at the
    offset, descending through aggregates."""
    if offset == 0:
        return constant
    typ = constant.type
    try:
        if isinstance(typ, StructType) and isinstance(constant, ConstantStruct):
            struct = layout.struct_layout(typ)
            for field, field_offset in zip(
                constant.operands, struct.field_offsets, strict=True
            ):
                size = layout.alloc_size(field.type)
                if field_offset <= offset < field_offset + size:
                    assert isinstance(field, Constant)
                    return _element_at(layout, field, offset - field_offset)
            return None
        if isinstance(typ, ArrayType | VectorType) and isinstance(
            constant, ConstantArray | ConstantVector
        ):
            stride = layout.alloc_size(typ.element_type)
            index, remainder = divmod(offset, stride)
            if stride == 0 or not 0 <= index < len(constant.operands):
                return None
            element = constant.operands[index]
            assert isinstance(element, Constant)
            return _element_at(layout, element, remainder)
    except LayoutError:
        return None
    return None


class _Reader:
    """LLVM's ReadDataFromGlobal: the bytes of a constant, in memory
    order; None where it cannot read them."""

    def __init__(self, layout: DataLayout, data: bytearray, start: int) -> None:
        self.layout = layout
        self.data = data
        self.start = start

    def _integer(self, value: int, at: int, size: int) -> None:
        order = "little" if self.layout.little_endian else "big"
        encoded = (value & ((1 << (8 * size)) - 1)).to_bytes(size, order)
        for index in range(size):
            position = at + index - self.start
            if 0 <= position < len(self.data):
                self.data[position] = encoded[index]

    def read(self, constant: Constant, at: int) -> bool:
        layout = self.layout
        typ = constant.type
        size = layout.store_size(typ)
        if (
            at >= self.start + len(self.data)
            or at + layout.alloc_size(typ) <= self.start
        ):
            return True
        if isinstance(
            constant, UndefValue | ConstantAggregateZero | ConstantPointerNull
        ):
            return True
        if isinstance(constant, ConstantInt | ConstantByte):
            self._integer(constant.value, at, size)
            return True
        if isinstance(constant, ConstantFP):
            self._integer(constant.bits, at, size)
            return True
        if isinstance(constant, ConstantDataSequential):
            for index, byte in enumerate(constant.data_elements):
                position = at + index - self.start
                if 0 <= position < len(self.data):
                    self.data[position] = byte
            return True
        if isinstance(typ, ArrayType | VectorType) and isinstance(
            constant, ConstantArray | ConstantVector
        ):
            element = typ.element_type
            if isinstance(typ, VectorType) and layout.size_in_bits(element) % 8:
                return False
            stride = (
                layout.store_size(element)
                if isinstance(typ, VectorType)
                else layout.alloc_size(element)
            )
            return all(
                isinstance(lane, Constant) and self.read(lane, at + index * stride)
                for index, lane in enumerate(constant.operands)
            )
        if isinstance(typ, StructType) and isinstance(constant, ConstantStruct):
            struct = layout.struct_layout(typ)
            return all(
                isinstance(field, Constant) and self.read(field, at + offset)
                for field, offset in zip(
                    constant.operands, struct.field_offsets, strict=True
                )
            )
        return False


def _reinterpret(
    layout: DataLayout, initializer: Constant, typ: LLVMType, offset: int
) -> Constant | None:
    """LLVM's FoldReinterpretLoadFromConst."""
    if isinstance(typ, VectorType) and typ.scalable:
        return None
    if not isinstance(typ, IntegerType):
        if not (typ in FORMATS or isinstance(typ, PointerType | VectorType)):
            return None
        try:
            bits = layout.size_in_bits(typ)
        except LayoutError:
            return None
        loaded = _reinterpret(layout, initializer, IntegerType(bits), offset)
        if loaded is None or isinstance(loaded, UndefValue):
            return loaded if loaded is None else type(loaded)(type=typ)
        if _is_null(loaded):
            return _null_of(typ)
        if isinstance(scalar(typ), PointerType):
            if isinstance(typ, VectorType):
                return None
            return ConstantExpr(
                typ, operands=[loaded], opcode=ConstantExprOpcode.INTTOPTR
            )
        return fold_bitcast(layout, loaded, typ)
    count = (typ.bits + 7) // 8
    if count > _MAX_BYTES or count == 0:
        return None
    if offset <= -count:
        return PoisonValue(type=typ)
    try:
        size = layout.alloc_size(initializer.type)
    except LayoutError:
        return None
    if offset >= size:
        return PoisonValue(type=typ)
    data = bytearray(count)
    reader = _Reader(layout, data, offset)
    try:
        if not reader.read(initializer, 0):
            return None
    except LayoutError:
        return None
    order = "little" if layout.little_endian else "big"
    value = int.from_bytes(bytes(data), order) & ((1 << typ.bits) - 1)
    return ConstantInt(type=typ, value=signed(value, typ.bits))


def fold_from_global(
    layout: DataLayout, variable: GlobalVariable, typ: LLVMType, offset: int
) -> Constant | None:
    """LLVM's ConstantFoldLoadFromConst on a global's initializer."""
    initializer = variable.initializer
    if not isinstance(initializer, Constant):
        return None
    element = _element_at(layout, initializer, offset)
    if element is not None and element.type == typ:
        return element
    try:
        if offset >= layout.alloc_size(initializer.type):
            return PoisonValue(type=typ)
    except LayoutError:
        return None
    uniform = _uniform(layout, initializer, typ)
    if uniform is not None:
        return uniform
    return _reinterpret(layout, initializer, typ, offset)


def _constant_global(term: Term) -> GlobalVariable | None:
    constant = as_constant(term)
    return constant if isinstance(constant, GlobalVariable) else None


def simplify_load(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """load.constant, load.uniform and load.constant-offset."""
    if property_attribute(properties, "volatile", False):
        return None
    pointer = operands[0]
    layout = ctx.layout
    constant = as_constant(pointer)
    if constant is not None:
        address = constant_global_address(constant, layout)
        if address is None:
            return None
        variable, offset = address
        if not has_definitive_constant_initializer(variable):
            return None
        return fold_from_global(layout, variable, typ, offset)
    variable = _constant_global(underlying_object(pointer))
    if variable is None or not has_definitive_constant_initializer(variable):
        return None
    initializer = variable.initializer
    assert isinstance(initializer, Constant)
    uniform = _uniform(layout, initializer, typ)
    if uniform is not None:
        return uniform
    assert not isinstance(pointer, Constant)
    base, offset = strip_offsets(ctx, pointer, invariant_group=True)
    if _constant_global(base) is not variable:
        return None
    pointer_type = variable.type
    if isinstance(pointer_type, PointerType):
        bits = layout.index_size_bits(pointer_type.address_space_id)
        offset = signed(offset, bits) if bits > 1 else offset
    return fold_from_global(layout, variable, typ, offset)
