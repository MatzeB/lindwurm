"""Select `g.gather` as an AVX2 or AVX-512 gather (doc/x86_vectors.md, "Gathers").

The form follows from the lanes' and the index's width; the `Y` form where
the data or the index takes a YMM register. A form gathers a fixed number
of lanes, and a gather of fewer, `<2 x float>` with dword indices, has the
mask clear in the others, which the instruction then neither loads nor
faults on.

The destination is tied to the pass-through value and the mask to the
mask the instruction clears as lanes complete. The instruction faults
unless destination and index use different registers. On AVX2 the mask
also holds lanes in a vector register, and both results are early clobbers
(`WriteRegister.early_clobber` in the generated instructions). The allocator
keeps them out of the register of every
operand but the tied one. Where an input is the same generic value as the
index, it is copied first; where two of them become one value later, as
the zeros of an unused pass-through and of a broadcast address's index do,
the allocator copies the tied one.
"""

from __future__ import annotations

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import (
    GatherProperties,
    I_Gather,
    I_PtrAdd,
    I_Scatter,
    ScatterProperties,
)
from isel.isel import (
    isel_map_state,
    isel_map_value,
    isel_parent,
    isel_set_or_enqueue,
)
from isel.masked_memory import masked_kind
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
)
from llvm_ir.instructions import FLAG_NSW
from llvm_ir.types import (
    IntegerType,
    PointerType,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
)
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    RegisterClassOperand,
    add_mi_operand,
    new_mi_operation,
)

from .. import isel
from ..gen import instructions as ins
from ..gen.features import X86Feature
from ..gen.registers import CLS_GR64
from ..operands import (
    AddressProperties,
    ConstantAddress,
    RelocationType,
    add_reg_op,
    add_reg_res,
    add_state_res,
)
from ._isel_address import AddressMatch, match_address
from ._isel_vectors import compare_into_mask, constant_bits, mask_register
from .isel_context import X86ISel
from .scatter_intrinsics import scatter_intrinsic

# (lane bits, floating point, index bits, Y form) -> instruction.
_FORMS: dict[tuple[int, bool, int, bool], MIOperationName] = {
    (64, True, 32, False): ins.I_VGATHERDPDrm,
    (64, True, 32, True): ins.I_VGATHERDPDYrm,
    (64, True, 64, False): ins.I_VGATHERQPDrm,
    (64, True, 64, True): ins.I_VGATHERQPDYrm,
    (32, True, 32, False): ins.I_VGATHERDPSrm,
    (32, True, 32, True): ins.I_VGATHERDPSYrm,
    (32, True, 64, False): ins.I_VGATHERQPSrm,
    (32, True, 64, True): ins.I_VGATHERQPSYrm,
    (64, False, 32, False): ins.I_VPGATHERDQrm,
    (64, False, 32, True): ins.I_VPGATHERDQYrm,
    (64, False, 64, False): ins.I_VPGATHERQQrm,
    (64, False, 64, True): ins.I_VPGATHERQQYrm,
    (32, False, 32, False): ins.I_VPGATHERDDrm,
    (32, False, 32, True): ins.I_VPGATHERDDYrm,
    (32, False, 64, False): ins.I_VPGATHERQDrm,
    (32, False, 64, True): ins.I_VPGATHERQDYrm,
}


# ZMM data or indices: qword lanes can use either a YMM of dword indices or
# a ZMM of qword indices, which also gathers a YMM of dword lanes. The mask
# occupies its own register bank.
_ZMM_FORMS: dict[tuple[int, bool, int], MIOperationName] = {
    (64, True, 32): ins.I_VGATHERDPDZrm,
    (64, True, 64): ins.I_VGATHERQPDZrm,
    (32, True, 64): ins.I_VGATHERQPSZrm,
    (32, True, 32): ins.I_VGATHERDPSZrm,
    (64, False, 32): ins.I_VPGATHERDQZrm,
    (64, False, 64): ins.I_VPGATHERQQZrm,
    (32, False, 64): ins.I_VPGATHERQDZrm,
    (32, False, 32): ins.I_VPGATHERDDZrm,
}


def gather_zmm_legal(operation: Operation, features: X86Feature) -> bool:
    # KMOVQ copies/spills the mask; VPMOVD/Q2M can read an arbitrary mask,
    # the YMM one of dword lanes with VL.
    required = X86Feature.FeatureAVX512 | X86Feature.FeatureBWI | X86Feature.FeatureDQI
    if required not in features:
        return False
    typ = g.value_type(operation.results[0])
    index = g.value_type(g.data_inputs(operation)[1])
    assert isinstance(typ, VectorType) and isinstance(index, VectorType)
    assert isinstance(index.element_type, IntegerType)
    if index.element_type.bits == 32:
        return True
    return index.element_type.bits == 64 and (
        typ.element_type in (IntegerType(64), typ_double, PointerType(0))
        or X86Feature.FeatureVLX in features
    )


def gather_wide_index(operation: Operation) -> bool:
    """Whether only the indices of a gather fill a ZMM register: those of
    qwords for dword data, which two gathers of half of them serve too."""
    typ = g.value_type(operation.results[0])
    index = g.value_type(g.data_inputs(operation)[1])
    assert isinstance(typ, VectorType) and isinstance(index, VectorType)
    return index.element_type == IntegerType(64) and typ.element_type in (
        IntegerType(32),
        typ_float,
    )


def _lanes(lane_bits: int, index_bits: int, ymm: bool) -> int:
    """How many lanes a form gathers: as many as the wider of data and index
    lanes fit in the register that holds them."""
    return (256 if ymm else 128) // max(lane_bits, index_bits)


def _data_bits(lane_bits: int, index_bits: int, ymm: bool) -> int:
    """The register width of the data and the mask."""
    return _lanes(lane_bits, index_bits, ymm) * lane_bits if ymm else 128


def _qword_compare_half(value: Value) -> Operation | None:
    if not g.matches(value, ops.I_Trunc):
        return None
    extended = g.input_value(value, 0)
    if g.value_type(extended) != VectorType(IntegerType(64), 8) or not g.matches(
        extended, ops.I_SExt
    ):
        return None
    mask = g.input_value(extended, 0)
    if not g.matches(mask, ops.I_ICmp, ops.I_FCmp):
        return None
    compare = g.operation(mask)
    typ = g.value_type(g.input_value(mask, 0))
    if not isinstance(typ, VectorType) or typ.element_type not in (
        IntegerType(64),
        typ_double,
    ):
        return None
    return compare


def _joined_compare_mask(
    ctx: X86ISel, block: Block, gather: Operation, mask: Value
) -> Value | None:
    """Concatenate two eight-lane compare masks in the opmask registers."""
    if g.value_type(mask) != VectorType(IntegerType(32), 16) or not g.matches(
        mask, ops.I_ShuffleVector
    ):
        return None
    # The other memory reader already packs this mask. Share that result
    # and let allocation copy it for the gather's destructive operand.
    if any(
        isinstance(use, OpOperand)
        and use.owner is not gather
        and (
            use.owner.name in (I_Gather, I_Scatter)
            or masked_kind(use.owner) is not None
        )
        for use in mask.uses
    ):
        return None
    low, high, indices = g.data_inputs(g.operation(mask))
    if g.value_type(low) != VectorType(IntegerType(32), 8):
        return None
    order = g.payload(indices)
    if not isinstance(order, ConstantVector) or any(
        not isinstance(lane, ConstantInt) or lane.value != i
        for i, lane in enumerate(order.operands)
    ):
        return None
    low_compare = _qword_compare_half(low)
    high_compare = _qword_compare_half(high)
    if low_compare is None or high_compare is None:
        return None
    lo = compare_into_mask(ctx, low_compare)
    hi = compare_into_mask(ctx, high_compare)
    opcode = ins.I_KUNPCKBWkk
    joined = new_mi_operation(opcode, block)
    add_reg_op(joined, opcode.OP_src1, hi)
    add_reg_op(joined, opcode.OP_src2, lo)
    return add_reg_res(joined, opcode.RES_dst)


def _mask_lanes(mask: Value, lanes: int) -> list[bool] | None:
    """Which lanes a constant mask loads: true `i1` lanes, integer lanes
    with the sign bit set; None for a variable mask."""
    payload = g.payload(mask) if g.matches(mask, ops.I_Constant) else None
    if isinstance(payload, ConstantAggregateZero):
        return [False] * lanes
    if not isinstance(payload, ConstantVector):
        return None
    active = [
        isinstance(c, ConstantInt)
        and (c.value != 0 if c.type == typ_i1 else c.value < 0)
        for c in payload.operands
    ]
    assert len(active) == lanes
    return active


def _splat_addend(value: Value, lane_bits: int) -> tuple[Value, int] | None:
    """`(x, c)` where every lane of `value` is that of `x` plus c, so that c
    can move into the displacement: always for qword lanes, which wrap as
    addresses do, for dword lanes only where the add does not wrap, since
    the gather sign-extends the lane first."""
    if not g.matches(value, ops.I_Add):
        return None
    if (
        lane_bits == 32
        and not g.operation(value).props(ops.BinOpProperties).flags & FLAG_NSW
    ):
        return None
    left, right = g.data_inputs(g.operation(value))
    for x, c in ((left, right), (right, left)):
        payload = g.payload(c) if g.matches(c, ops.I_Constant) else None
        if not isinstance(payload, ConstantVector):
            continue
        lanes = {
            v.value if isinstance(v, ConstantInt) else None for v in payload.operands
        }
        constant = lanes.pop() if len(lanes) == 1 else None
        if constant is not None:
            return x, constant
    return None


def _base_match(ctx: X86ISel, base: Value) -> AddressMatch | None:
    """The base register and displacement of the gather's scalar base:
    None for a null base. VSIB has no index register to spare and no
    RIP-relative form, so a base that needs either is a register of its
    own. A constant added to the base goes into the displacement even
    where other gathers share the sum, as loop_unroll's gathers of a
    struct's fields do."""
    offset = 0
    while g.matches(base, I_PtrAdd):
        pointer, amount = g.data_inputs(g.operation(base))
        constant = g.int_constant(amount)
        if constant is None:
            break
        base, offset = pointer, offset + constant
    if g.int_constant(base) == 0 or (
        g.matches(base, ops.I_Constant)
        and isinstance(g.payload(base), ConstantPointerNull)
    ):
        if offset == 0:
            return None
        return AddressMatch(ConstantAddress(offset), None, None, 0)
    match = match_address(base, ctx.data_layout, protected=ctx.protected_addresses)
    address = match.address
    if (
        match.index is None
        and match.segment is None
        and match.base is not None
        and (
            address is None
            or (
                address.symbol_or_stackaddress is None
                and address.relocation is RelocationType.ABSOLUTE
            )
        )
    ):
        offset += address.offset if address is not None else 0
        return AddressMatch(ConstantAddress(offset), match.base, None, 0)
    return AddressMatch(ConstantAddress(offset), base, None, 0)


def select_gather(ctx: X86ISel, gather: Operation) -> tuple[Value, Value]:
    """The state and value of `gather`."""
    if X86Feature.FeatureAVX2 not in ctx.policy.features:
        raise ValueError("Gathers need AVX2")
    base, index, mask, passthru = g.data_inputs(gather)
    typ = g.value_type(gather.results[0])
    index_type = g.value_type(index)
    assert isinstance(typ, VectorType) and isinstance(index_type, VectorType)
    element = typ.element_type
    lane_bits = (
        64
        if isinstance(element, PointerType)
        else ctx.data_layout.size_in_bits(element)
    )
    floating = not isinstance(element, (IntegerType, PointerType))
    index_element = index_type.element_type
    assert isinstance(index_element, IntegerType)
    index_bits = index_element.bits
    lanes = typ.num_elements
    if ctx.zmm:
        assert gather_zmm_legal(gather, ctx.policy.features)
        op = _ZMM_FORMS[lane_bits, floating, index_bits]
        width = 512 // max(lane_bits, index_bits)
        assert lanes == width
        data_bits = width * lane_bits
    else:
        ymm = lanes > _lanes(lane_bits, index_bits, False)
        op = _FORMS[lane_bits, floating, index_bits, ymm]
        width = _lanes(lane_bits, index_bits, ymm)
        data_bits = _data_bits(lane_bits, index_bits, ymm)
    active = _mask_lanes(mask, lanes)

    scale = gather.props(GatherProperties).scale
    assert scale in (1, 2, 4, 8)
    displacement = 0
    while (peeled := _splat_addend(index, index_bits)) is not None:
        moved = displacement + peeled[1] * scale
        if not -(1 << 31) <= moved < 1 << 31:
            break
        index, displacement = peeled[0], moved

    block = isel_parent(ctx, gather)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, gather))
    # The destination starts as the pass-through value; where no lane keeps
    # it, a zeroing idiom, so that it does not wait for the register's last
    # writer.
    if (active is not None and all(active)) or g.is_undef_or_poison(passthru):
        add_reg_op(operation, op.OP_src1, constant_bits(ctx, 0, data_bits))
    elif passthru is index:
        add_reg_op(operation, op.OP_src1, _copy(ctx, block, passthru, data_bits))
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src1, passthru)
    if ctx.zmm:
        if active is None:
            register = _joined_compare_mask(ctx, block, gather, mask)
            if register is None:
                register = mask_register(ctx, block, mask)
        elif all(active):
            ones = new_mi_operation(ins.I_KSET1W, block)
            register = add_reg_res(ones, ins.I_KSET1W.RES_dst)
        else:
            bits = sum(1 << i for i, enabled in enumerate(active) if enabled)
            constant = isel._isel_int_constant(ctx, bits, 32)
            register = isel._register_move(ctx, block, ins.I_KMOVWkr, constant)
        add_reg_op(operation, op.OP_mask, register)
    elif active is not None:
        # The lanes of the register beyond those the form gathers (the
        # upper half of `vgatherqps`' XMM mask) are ignored: set, they let
        # a mask of all ones be the `pcmpeqd` idiom.
        mask_bits = 0
        for lane in range(data_bits // lane_bits):
            if lane >= width or (lane < lanes and active[lane]):
                mask_bits |= ((1 << lane_bits) - 1) << (lane * lane_bits)
        add_reg_op(operation, op.OP_mask, constant_bits(ctx, mask_bits, data_bits))
    elif lanes < width:
        # Two dword lanes of the four a dword-index form gathers: `vmovq`
        # clears the lanes the mask does not have.
        clear = new_mi_operation(ins.I_VMOVZPQILo2PQIrr, block)
        isel._isel_reg_op(ctx, clear, ins.I_VMOVZPQILo2PQIrr.OP_src, mask)
        cleared = add_reg_res(clear, ins.I_VMOVZPQILo2PQIrr.RES_dst)
        add_reg_op(operation, op.OP_mask, cleared)
    elif mask is index or mask is passthru:
        add_reg_op(operation, op.OP_mask, _copy(ctx, block, mask, data_bits))
    else:
        # The instruction clears the mask; register allocation copies it
        # first where it lives on.
        isel._isel_reg_op(ctx, operation, op.OP_mask, mask)

    _indexed_address(ctx, operation, op.OP_src2, base, index, scale, displacement)

    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, gather, state)
    value = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_mask_wb)
    isel_map_value(ctx, gather, value)
    return state, value


def _copy(ctx: X86ISel, block: object, value: Value, bits: int) -> Value:
    op = {128: ins.I_MOVAPSrr, 256: ins.I_VMOVAPSYrr, 512: ins.I_VMOVAPSZrr}[bits]
    operation = new_mi_operation(op, block)  # ty: ignore[invalid-argument-type]
    isel._isel_reg_op(ctx, operation, op.OP_src, value)
    return add_reg_res(operation, op.RES_dst)


def _indexed_address(
    ctx: X86ISel,
    operation: Operation,
    spec: MIOperandSpec,
    base: Value,
    index: Value,
    scale: int,
    displacement: int = 0,
) -> None:
    """The VSIB base, displacement and packed indices of an indexed access."""
    name = spec.name
    assert name is not None
    properties = getattr(operation.properties, name)
    assert isinstance(properties, AddressProperties)
    properties.scale = scale.bit_length() - 1
    match = _base_match(ctx, base)
    if match is not None:
        offset = match.address.offset if match.address is not None else 0
        if -(1 << 31) <= displacement + offset < 1 << 31:
            displacement += offset
        else:
            match = AddressMatch(None, base, None, 0)
    if match is not None and match.base is not None:
        constraint = RegisterClassOperand(CLS_GR64)
        operand = add_mi_operand(operation, constraint)
        properties.base = operand.number
        isel_set_or_enqueue(ctx, operand, match.base)
    if displacement:
        properties.address = ConstantAddress(offset=displacement)
    operand = add_mi_operand(operation, RegisterClassOperand(properties.index_class()))
    properties.index = operand.number
    isel_set_or_enqueue(ctx, operand, index)


_SCATTERS = {
    (2, 32): ins.I_VPSCATTERQDZ128mr,
    (4, 32): ins.I_VPSCATTERQDZ256mr,
    (8, 32): ins.I_VPSCATTERQDZmr,
    (2, 64): ins.I_VPSCATTERQQZ128mr,
    (4, 64): ins.I_VPSCATTERQQZ256mr,
    (8, 64): ins.I_VPSCATTERQQZmr,
}


def select_scatter(ctx: X86ISel, scatter: Operation) -> Value:
    base, index, source = g.data_inputs(scatter)
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    bits = ctx.data_layout.size_in_bits(typ.element_type)
    opcode = _SCATTERS[lanes, bits]
    block = isel_parent(ctx, scatter)
    props = scatter.props(ScatterProperties)
    if props.mask == (1 << lanes) - 1:
        ones = new_mi_operation(ins.I_KSET1W, block)
        mask = add_reg_res(ones, ins.I_KSET1W.RES_dst)
    else:
        constant = isel._isel_int_constant(ctx, props.mask, 32)
        mask = isel._register_move(ctx, block, ins.I_KMOVWkr, constant)
    operation = new_mi_operation(opcode, block)
    isel._isel_state_op(
        ctx, operation, opcode.OP_state, isel._state_input(ctx, scatter)
    )
    add_reg_op(operation, opcode.OP_mask, mask)
    isel._isel_reg_op(ctx, operation, opcode.OP_src, source)
    _indexed_address(ctx, operation, opcode.OP_dst, base, index, props.scale)
    state = add_state_res(operation, opcode.RES_state)
    add_reg_res(operation, opcode.RES_mask_wb)
    isel_map_state(ctx, scatter, state)
    return state


def select_scatter_intrinsic(ctx: X86ISel, call: Operation) -> Value:
    """`vscatter*` of the intrinsic `call` (x86/isel/scatter_intrinsics.py)
    under the mask register of its integer mask. The state after it."""
    shape = scatter_intrinsic(call)
    assert shape is not None
    base, mask, index, source, scale_value = g.call_arguments(call)
    scale = g.int_constant(scale_value)
    assert scale is not None
    block = isel_parent(ctx, call)
    op = shape.op
    register = mask_register(ctx, block, mask)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    add_reg_op(operation, op.OP_mask, register)
    isel._isel_reg_op(ctx, operation, op.OP_src, source)
    _indexed_address(ctx, operation, op.OP_dst, base, index, scale)
    state = add_state_res(operation, op.RES_state)
    add_reg_res(operation, op.RES_mask_wb)
    isel_map_state(ctx, call, state)
    return state
