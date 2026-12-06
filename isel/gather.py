"""Indexed memory a target keeps. Gathers: `llvm.masked.gather` as `g.gather`.

`form_gather()` replaces a call of `llvm.masked.gather` that the target's
legality hook keeps (`rewrite_masked_memory()`) with the generic operation

    %value, %state = g.gather [align=A, scale=S] %base, %index, %mask,
                                                 %passthru, %state

which loads lane `i` from `base + sext(index[i]) * S` where the mask is set
(a true `i1` lane, or an integer lane with its sign bit set) and takes the
pass-through operand's lane elsewhere, as LLVM's `MGATHER`
node does. `%base` is a scalar pointer, null for none, and `%index` a vector
of i32 or i64 lanes.

The pointer vector is taken apart through its chain of GEPs, as
SelectionDAGBuilder's `getUniformBase()` and CodeGenPrepare's splitting of
GEPs do, but for any number of indices. Constant-expression vector GEPs
are decomposed too: their scalar base and lane offsets are materialized,
so a table-row vector never needs a vector of absolute addresses:

- the scalar parts go into the base: the base pointer, scalar and splat
  indices, constant offsets;
- a single vector index with a stride of 1, 2, 4 or 8 becomes the index,
  its stride the scale; an index sign-extended from i32 lanes keeps those,
  whose gathers hold twice the lanes in a register. Zero extensions with
  nonnegative sources and values proven to fit signed i32 also narrow.
  Differences of two zero-extended integer lanes narrower than i32 also
  use i32 indices;
- other vector indices are summed as byte offsets of i64 lanes, scale 1;
- pointers that are no GEP of a scalar base become the index as integers,
  with no base.

`rewrite_masked_memory()` forms a gather under a constant mask at once,
with that `<N x i1>` constant. One under a variable mask waits for the mask
pass to give the mask the lane width of the data
(`lower_masked_memory_masks()`), and then reads it as integers whose sign
bits say which lanes load.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_analysis.known_bits import num_sign_bits
from isel.generic_build import (
    build_constant,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ext_ops import (
    GatherProperties,
    I_Gather,
    I_PtrAdd,
    I_Scatter,
    ScatterProperties,
)
from isel.generic_ops import BinOpProperties, CastProperties, GetElementPtrProperties
from llvm_ir.constants import (
    Constant,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    GetElementPtrConstantExpr,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.gep import signed_index
from llvm_ir.instructions import FLAG_NNEG
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
)
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, state_result, type_state

_SCALES = (1, 2, 4, 8)


class _Address:
    """The parts of a pointer vector: a scalar base, scalar and vector
    terms of index times byte stride, and a constant offset."""

    def __init__(self) -> None:
        self.base: Value | None = None
        self.scalars: list[tuple[Value, int]] = []
        self.vectors: list[tuple[Value, int]] = []
        self.constant = 0


def _splat_scalar(value: Value) -> Value | None:
    """The scalar every lane of `value` holds, where it is a splat of one:
    `shufflevector (insertelement poison, %s, 0), poison, zeroinitializer`."""
    if not g.matches(value, ops.I_ShuffleVector):
        return None
    mask = g.vector_mask(value)
    if mask is None or any(lane not in (0, None) for lane in mask):
        return None
    source = g.input_value(value, 0)
    if not g.matches(source, ops.I_InsertElement):
        return None
    if g.int_constant(g.input_value(source, 2)) != 0:
        return None
    return g.input_value(source, 1)


def splat_constant(value: Value) -> int | None:
    """The integer every lane of a constant vector holds."""
    constant = g.int_constant(value)
    if constant is not None:
        return constant
    payload = g.payload(value) if g.matches(value, ops.I_Constant) else None
    if isinstance(payload, ConstantVector):
        lanes = {
            c.value if isinstance(c, ConstantInt) else None for c in payload.operands
        }
        if len(lanes) == 1 and None not in lanes:
            return lanes.pop()
    return None


def _add_index(
    address: _Address, index: Value, stride: int, bits: int, *, vector: bool
) -> None:
    constant = splat_constant(index)
    if constant is not None:
        typ = g.value_type(index)
        element = typ.element_type if isinstance(typ, VectorType) else typ
        assert isinstance(element, IntegerType)
        address.constant += signed_index(constant, element.bits) * stride
        return
    if vector and (scalar := _splat_scalar(index)) is not None:
        index, vector = scalar, False
    (address.vectors if vector else address.scalars).append(
        (index, signed_index(stride, bits))
    )


def _add_gep(
    address: _Address,
    gep: Operation | GetElementPtrConstantExpr,
    layout: DataLayout,
    bits: int,
    builder: _Builder,
) -> Value:
    """Add an instruction or constant GEP's indices; return its pointer.

    Constant vector GEPs describe table rows just as instruction GEPs do.
    Materialize their operands, not the vector of absolute row addresses.
    """
    if isinstance(gep, GetElementPtrConstantExpr):
        inputs = []
        for operand in gep.operands:
            assert isinstance(operand, Constant)
            inputs.append(builder.constant(operand))
        pointer, *indices = inputs
        current = gep.source_element_type
    else:
        pointer, *indices = g.data_inputs(gep)
        current = gep.props(GetElementPtrProperties).source_element_type
    assert isinstance(current, Type)
    for position, index in enumerate(indices):
        vector = isinstance(g.value_type(index), VectorType)
        if position == 0:
            stride = layout.alloc_size(current)
        elif isinstance(current, StructType):
            field = splat_constant(index)
            assert field is not None
            address.constant += layout.struct_layout(current).field_offsets[field]
            current = current.element_types[field]
            continue
        elif isinstance(current, (ArrayType, VectorType)):
            container = current
            current = container.element_type
            stride = (
                layout.store_size(current)
                if isinstance(container, VectorType)
                else layout.alloc_size(current)
            )
        else:
            raise ValueError("GEP index descends into a non-aggregate type")
        if stride:
            _add_index(address, index, stride, bits, vector=vector)
    return pointer


def _decompose(
    pointers: Value, layout: DataLayout, bits: int, builder: _Builder
) -> _Address:
    address = _Address()
    value = pointers
    while True:
        if not isinstance(g.value_type(value), VectorType):
            address.base = value
            return address
        if (scalar := _splat_scalar(value)) is not None:
            address.base = scalar
            return address
        if g.matches(value, ops.I_GetElementPtr):
            value = _add_gep(address, g.operation(value), layout, bits, builder)
            continue
        constant = g.payload(value)
        if isinstance(constant, GetElementPtrConstantExpr):
            value = _add_gep(address, constant, layout, bits, builder)
            continue
        # Pointers of their own: their integer values are one more term.
        address.vectors.append((value, 1))
        return address


class _Builder:
    def __init__(self, call: Operation) -> None:
        self.call = call
        block = call.block
        self.block = block

    def build(
        self,
        name: MIOperationName,
        typ: Type,
        inputs: list[Value],
        properties: MIOperationProperties,
    ) -> Value:
        return build_value(self.block, name, typ, inputs, properties)

    def constant(self, constant: Constant) -> Value:
        return build_constant(function_of(self.block), constant)


def _extended(builder: _Builder, value: Value, bits: int) -> Value:
    """`value`'s integer lanes, or scalar, sign-extended or truncated to
    `bits`; pointers as integers."""
    typ = g.value_type(value)
    lanes = typ.num_elements if isinstance(typ, VectorType) else None
    element = typ.element_type if isinstance(typ, VectorType) else typ
    target: Type = IntegerType(bits)
    if lanes is not None:
        target = VectorType(target, lanes)
    if isinstance(element, PointerType):
        return builder.build(ops.I_PtrToInt, target, [value], CastProperties())
    assert isinstance(element, IntegerType)
    if element.bits == bits:
        return value
    name = ops.I_SExt if element.bits < bits else ops.I_Trunc
    return builder.build(name, target, [value], CastProperties())


def _scaled(builder: _Builder, value: Value, stride: int, bits: int) -> Value:
    if stride == 1:
        return value
    typ = g.value_type(value)
    if isinstance(typ, VectorType):
        factor: Constant = ConstantVector(
            typ, [ConstantInt(IntegerType(bits), stride)] * typ.num_elements
        )
    else:
        factor = ConstantInt(IntegerType(bits), stride)
    return builder.build(
        ops.I_Mul, typ, [value, builder.constant(factor)], BinOpProperties()
    )


def _base(builder: _Builder, address: _Address, bits: int) -> Value:
    """The scalar base: pointer, scalar terms and the constant offset."""
    if address.base is None:
        base = builder.constant(ConstantPointerNull(PointerType(0)))
    else:
        base = address.base
    typ = g.value_type(base)
    for value, stride in address.scalars:
        offset = _scaled(builder, _extended(builder, value, bits), stride, bits)
        base = builder.build(I_PtrAdd, typ, [base, offset], MIOperationProperties())
    if address.constant:
        offset = builder.constant(
            ConstantInt(IntegerType(bits), signed_index(address.constant, bits))
        )
        base = builder.build(I_PtrAdd, typ, [base, offset], MIOperationProperties())
    return base


def _index(
    builder: _Builder,
    address: _Address,
    lanes: int,
    bits: int,
    *,
    narrow_arithmetic: bool = False,
) -> tuple[Value, int]:
    """The index vector and its scale."""
    if len(address.vectors) == 1 and address.vectors[0][1] in _SCALES:
        value, stride = address.vectors[0]
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        element = typ.element_type
        if g.matches(value, ops.I_SExt):
            source = g.input_value(value, 0)
            source_type = g.value_type(source)
            assert isinstance(source_type, VectorType)
            if source_type.element_type == IntegerType(32):
                return source, stride
        if isinstance(element, IntegerType) and element.bits > 32:
            narrowed = _narrow_difference(builder, value)
            if narrowed is not None:
                return narrowed, stride
            fits = num_sign_bits(value) > element.bits - 32
            if g.matches(value, ops.I_ZExt):
                source = g.input_value(value, 0)
                source_type = g.value_type(source)
                assert isinstance(source_type, VectorType)
                if source_type.element_type == IntegerType(32) and (
                    fits or g.operation(value).props(CastProperties).flags & FLAG_NNEG
                ):
                    # A negative source is poison: sext and zext agree on
                    # every defined lane. Unrestricted unsigned i32 does not
                    # fit the gather's signed dword index.
                    return source, stride
            if fits:
                if narrow_arithmetic:
                    return _narrow_index_arithmetic(builder, value, typ), stride
                return _extended(builder, value, 32), stride
        if isinstance(element, IntegerType) and element.bits <= 32:
            return _extended(builder, value, 32), stride
        return _extended(builder, value, bits), stride
    index: Value | None = None
    for value, stride in address.vectors:
        term = _scaled(builder, _extended(builder, value, bits), stride, bits)
        index = (
            term
            if index is None
            else builder.build(
                ops.I_Add, g.value_type(term), [index, term], BinOpProperties()
            )
        )
    if index is None:
        zero = ConstantInt(IntegerType(32), 0)
        index = builder.constant(
            ConstantVector(VectorType(zero.type, lanes), [zero] * lanes)
        )
    return index, 1


def _narrow_index_arithmetic(builder: _Builder, value: Value, typ: VectorType) -> Value:
    """Do low-bit arithmetic in the dword gather index before it is split.

    The final qword index is already known to fit a signed dword. Pull its
    truncation through a one-use chain with constants; the wider recurrence
    may have other users, but its low dwords can feed every unrolled step.
    """
    steps: list[tuple[MIOperationName, Value]] = []
    while len(value.uses) == 1 and g.matches(value, ops.I_Add, ops.I_And):
        operation = g.operation(value)
        left, right = g.data_inputs(operation)
        if isinstance(g.payload(left), ConstantVector):
            left, right = right, left
        if not isinstance(g.payload(right), ConstantVector):
            break
        name = operation.name
        assert isinstance(name, MIOperationName)
        steps.append((name, right))
        value = left
    narrowed = _extended(builder, value, 32)
    dwords = VectorType(IntegerType(32), typ.num_elements)
    for name, constant in reversed(steps):
        narrowed = builder.build(
            name,
            dwords,
            [narrowed, _extended(builder, constant, 32)],
            BinOpProperties(),
        )
    return narrowed


def _narrow_difference(builder: _Builder, value: Value) -> Value | None:
    """Subtract zero-extended narrow lanes in i32, where the difference
    fits a signed gather index. Two unsigned values of at most 31 bits
    differ by at most 2**31 - 1, including negative differences."""
    if not g.matches(value, ops.I_Sub):
        return None
    sources = []
    for operand in g.data_inputs(g.operation(value)):
        if not g.matches(operand, ops.I_ZExt):
            return None
        source = g.input_value(operand, 0)
        typ = g.value_type(source)
        if (
            not isinstance(typ, VectorType)
            or not isinstance(typ.element_type, IntegerType)
            or typ.element_type.bits >= 32
        ):
            return None
        sources.append(source)
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    narrow_type = VectorType(IntegerType(32), typ.num_elements)
    inputs = [
        builder.build(ops.I_ZExt, narrow_type, [v], CastProperties()) for v in sources
    ]
    return builder.build(ops.I_Sub, narrow_type, inputs, BinOpProperties())


def _remove_unread(value: Value) -> None:
    """Remove the pure vector arithmetic a gather's pointers leave unread."""
    pending = [value]
    while pending:
        value = pending.pop()
        operation = value.owner
        if (
            not isinstance(operation, Operation)
            or value.uses
            or operation.name
            not in (
                ops.I_GetElementPtr,
                ops.I_Add,
                ops.I_And,
                ops.I_Sub,
                ops.I_Mul,
                ops.I_Shl,
                ops.I_SExt,
                ops.I_ZExt,
                ops.I_ShuffleVector,
                ops.I_InsertElement,
            )
            or any(r.uses for r in operation.results)
        ):
            continue
        inputs = g.data_inputs(operation)
        invalidate_operation(operation)
        pending.extend(inputs)


def form_gather(
    call: Operation,
    layout: DataLayout,
    pointers: Value,
    align: int,
    mask: Value,
    passthru: Value,
    typ: VectorType,
) -> None:
    """Replace the gather `call`, whose parts `_parts()` of masked memory
    gives, with `g.gather`."""
    pointer_type = g.value_type(pointers)
    assert isinstance(pointer_type, VectorType)
    element = pointer_type.element_type
    assert isinstance(element, PointerType)
    bits = layout.index_size_bits(element.address_space_id)
    builder = _Builder(call)
    address = _decompose(pointers, layout, bits, builder)
    base = _base(builder, address, bits)
    index, scale = _index(
        builder, address, typ.num_elements, bits, narrow_arithmetic=True
    )
    state = input_state(call)
    value, new_state = build_values(
        call.block,
        I_Gather,
        (typ, type_state),
        (base, index, mask, passthru, state),
        GatherProperties(scale=scale, align=align),
    )
    replace_uses_with(call.results[0], value)
    replace_uses_with(state_result(call), new_state)
    invalidate_operation(call)
    _remove_unread(pointers)


def form_scatter(
    call: Operation,
    layout: DataLayout,
    pointers: Value,
    align: int,
    active: list[bool],
    stored: Value,
) -> None:
    """Decompose a constant-mask scatter like a gather, with qword indices."""
    builder = _Builder(call)
    address = _decompose(pointers, layout, 64, builder)
    base = _base(builder, address, 64)
    index, scale = _index(builder, address, len(active), 64)
    index_type = g.value_type(index)
    assert isinstance(index_type, VectorType)
    if index_type.element_type != IntegerType(64):
        index = _extended(builder, index, 64)
    mask = sum(1 << lane for lane, bit in enumerate(active) if bit)
    (state,) = build_values(
        call.block,
        I_Scatter,
        (type_state,),
        (base, index, stored, input_state(call)),
        ScatterProperties(scale=scale, align=align, mask=mask),
    )
    replace_uses_with(state_result(call), state)
    invalidate_operation(call)
    _remove_unread(pointers)
