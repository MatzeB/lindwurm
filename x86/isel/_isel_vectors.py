"""SSE2 selection for fixed vectors of 32, 64, or 128 bits.

The low bits of an XMM value hold the LLVM lanes in memory order. Unused high
bits are unspecified. Memory accesses use exactly the LLVM size, even when the
register is larger. Lane indices must be constants; general shuffles have a
shift/mask fallback, with single-instruction paths for common 32/64-bit cases.
R_SHARED_YMM_INTERLEAVES exposes paired YMM producer sharing before selection;
these emitters still select ordinary independently recognizable shuffles.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field
from functools import partial
from typing import NamedTuple

from ir.ir import Block, Operation, OperationName, OpOperand, Value, value_block
from isel import generic_ops
from isel import matchers as g
from isel.generic_analysis.known_bits import known_bits, num_sign_bits
from isel.generic_ext_ops import I_SExtInReg, I_ZExtInReg
from isel.generic_ops import (
    BuiltinCallProperties,
    CompareProperties,
    LLVMValueType,
    MemoryAccessProperties,
)
from isel.half_bits import HALF_TYPES
from isel.isel import Forward, isel_map_state, isel_map_value, isel_parent
from isel.magic_division import is_power_of_two, signed_division, unsigned_division
from isel.masked_memory import masked_parts
from isel.pool_entries import vector_pool_entry
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.instructions import FLAG_NNEG, FLAG_NUW, FLAG_SAMESIGN
from llvm_ir.instructions import Predicate as LLVMPredicate
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_i1,
)
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    RegisterClassOperand,
    new_mi_operation,
    operand_constraints,
)
from mir.mistate import type_state
from mir.symbol import SymbolName
from x86 import isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.gen.registers import (
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
    CLS_VR512_0_15,
    X86SubReg,
)
from x86.isel.compress_expand import CompressExpand, compress_expand_legal
from x86.isel.isel_context import X86ISel
from x86.isel.vector import (
    AES_INSTRUCTIONS,
    CARRYLESS_MULTIPLY,
    MASK_BITS,
    MASK_LANES,
    TARGET_INSTRUCTIONS,
    TERNARY_LOGIC,
    TRUNCATING_STORES,
    ZMM_JOIN,
    element_bits,
    lane_index,
    narrowing_permute,
    vector_bits,
    zero_lane_insert,
    zmm_lane_splat,
    zmm_shuffle_plan,
    zmm_subvector,
    zmm_truncation,
    zmm_unit_broadcast,
    zmm_zero_upper,
)

from ..instruction_lists import PACKED_MEMORY_FORMS, ROUNDING_IMMEDIATES
from ..operands import (
    ConstantAddress,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from ._isel_address import AddressMatch, match_address
from .fp_minmax import minmax_operands
from .integer_minmax import (
    MINMAX_KINDS,
    abs_opcode,
    clamp_bounds,
    minmax_opcode,
    unsigned_bound,
)
from .integer_multiply import PMADD_INTRINSICS, qword_product_opcode
from .integer_saturation import saturation_opcode
from .mask_groups import (
    cast_lanes,
    cast_of,
    compare_of,
    complemented,
    constant_mask_bits,
    in_mask_register,
    is_mask,
    is_zero_vector,
    sign_bits_clear,
)
from .shuffle_plan import (
    Halves,
    Permute,
    Plan,
    Source,
    Splat,
    Step,
    Table,
    dword_permutation,
    lane_splat,
    operands,
    plan_shuffle,
)
from .simd_intrinsics import SIMD_INTRINSICS, SimdKind
from .vector_shifts import (
    counts_a_shift,
    funnel_shift_form,
    immediate_shifts,
    scalar_splat,
    uniform_shift_opcode,
    variable_shift_opcode,
    word_shift_multiply,
)


def _widest_vector(operation: Operation) -> int:
    """The bits of the widest vector of data `operation` defines or reads."""
    operands = [operand.value for operand in operation.operands]
    if operation.name is generic_ops.I_ShuffleVector:
        operands = operands[:2]  # The lane indices are no vector data.
    widest = 0
    for value in (*operation.results, *operands):
        if value.type is type_state:
            continue
        typ = value.type
        if (
            isinstance(typ, LLVMValueType)
            and isinstance(typ.llvm_type, VectorType)
            and typ.llvm_type.element_type != IntegerType(1)
        ):
            widest = max(
                widest, element_bits(typ.llvm_type) * typ.llvm_type.num_elements
            )
    return widest


def is_ymm_operation(operation: Operation) -> bool:
    """Whether `operation` works on 256-bit vectors, which only graphs that
    vector legalization gave YMM pieces have (`X86VectorLegalization`), and
    none of 512 bits."""
    return _widest_vector(operation) == 256


def is_zmm_operation(operation: Operation) -> bool:
    """Whether `operation` works on 512-bit vectors, which only graphs that
    vector legalization gave ZMM pieces have (`X86VectorLegalization`)."""
    return _widest_vector(operation) == 512


def ymm_form(op: MIOperationName) -> MIOperationName:
    """The AVX/AVX2 256-bit form of a 128-bit vector instruction: VEX `V` in
    front, `Y` before the operand kinds. Most of them work on each 128-bit
    half as the 128-bit form does on the whole register, so a sequence
    whose data stays in its half of the register means the same."""
    wide = ins.YMM_FORMS.get(op)
    if wide is None:
        raise ValueError(f"No 256-bit form of {op.name}")
    return wide


def zmm_form(op: MIOperationName) -> MIOperationName:
    """The AVX-512 form of a 128-bit vector instruction on ZMM registers:
    `V` in front and `Z` before the operand kinds, or `Z` for `Z128` in an
    EVEX name. Unlike the 256-bit forms of AVX2, those of AVX-512 that
    selection takes here work on the whole register, lane by lane:
    vector legalization gives ZMM pieces only to lane-wise operations
    (`_zmm_operation()` in x86/isel/vector_legalize.py)."""
    wide = ins.ZMM_FORMS.get(op)
    if wide is None:
        raise ValueError(f"No 512-bit form of {op.name}")
    return wide


# Floating-point names for bitwise logic require DQ at ZMM width. Their
# integer spellings compute the same bits with only AVX-512F.
_FOUNDATION_LOGIC = {
    ins.I_ANDPSrr: ins.I_PANDrr,
    ins.I_ANDPSrm: ins.I_PANDrm,
    ins.I_ANDNPSrr: ins.I_PANDNrr,
    ins.I_ANDNPSrm: ins.I_PANDNrm,
    ins.I_ORPSrr: ins.I_PORrr,
    ins.I_ORPSrm: ins.I_PORrm,
    ins.I_XORPSrr: ins.I_PXORrr,
    ins.I_XORPSrm: ins.I_PXORrm,
}


def vector_form(ctx: X86ISel, op: MIOperationName) -> MIOperationName:
    """The form of the 128-bit `op` for the registers of what is being
    selected: ZMM (`zmm_form()`), YMM (`ymm_form()`) or `op` itself."""
    if ctx.zmm:
        if X86Feature.FeatureDQI not in ctx.policy.features:
            op = _FOUNDATION_LOGIC.get(op, op)
        return zmm_form(op)
    return ymm_form(op) if ctx.ymm else op


def _unary(
    ctx: X86ISel,
    block: Block,
    op: MIOperationName,
    value: Value,
    immediate: int | None = None,
) -> Value:
    op = vector_form(ctx, op)
    properties = None if immediate is None else op.properties_type(src2=immediate)
    operation = new_mi_operation(op, block, properties)
    spec = op.OP_src if hasattr(op, "OP_src") else op.OP_src1
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, spec, value)
    else:
        isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _binary(
    ctx: X86ISel,
    block: Block,
    op: MIOperationName,
    a: Value,
    b: Value,
    immediate: int | None = None,
) -> Value:
    op = vector_form(ctx, op)
    properties = None if immediate is None else op.properties_type(src3=immediate)
    operation = new_mi_operation(op, block, properties)
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _register_bits(ctx: X86ISel) -> int:
    """The width of the vector registers of the operation being selected."""
    return 512 if ctx.zmm else 256 if ctx.ymm else 128


def _bits(ctx: X86ISel, bits: int) -> Value:
    """128 bits, in every 128-bit part of a YMM or ZMM register when
    selecting for 256- or 512-bit vectors (`ctx.ymm`, `ctx.zmm`)."""
    bits &= (1 << 128) - 1
    size = _register_bits(ctx)
    return constant_bits(ctx, sum(bits << shift for shift in range(0, size, 128)), size)


def _lane_bits(ctx: X86ISel, bits: int) -> Value:
    """The lanes of a whole vector register, 128, 256 or 512 bits as
    `ctx.ymm` and `ctx.zmm` say, where `_bits()` repeats 128 bits."""
    return constant_bits(ctx, bits, _register_bits(ctx))


def constant_bits(ctx: X86ISel, bits: int, size: int) -> Value:
    """`size` bits (128, 256 or 512): zero and all ones by their idioms
    (`xorps`, `pcmpeqd` of a register with itself, `vpternlogd` for ZMM),
    others loaded from the function's constant pool."""
    bits &= (1 << size) - 1
    if bits in (0, (1 << size) - 1):
        op = ins.I_V_SET0 if bits == 0 else ins.I_V_SETALLONES
        if size == 256:
            op = ymm_form(op)
        elif size == 512:
            op = zmm_form(op)
        return add_reg_res(new_mi_operation(op, ctx.entry), op.RES_dst)
    entry = vector_pool_entry(ctx.source, bits, size)
    op = {128: ins.I_MOVUPSrm, 256: ins.I_VMOVUPSYrm, 512: ins.I_VMOVUPSZrm}[size]
    operation = new_mi_operation(op, ctx.entry)
    # ARBITRARY: the pool never changes, so placement may move the load.
    add_state_op(operation, op.OP_state, isel.isel_arbitrary_state(ctx))
    add_address_op(
        operation,
        op.OP_src,
        ConstantAddress(
            offset=0,
            relocation=RelocationType.RIPREL,
            symbol_or_stackaddress=SymbolName(entry.name),
        ),
        None,
        None,
        0,
    )
    add_state_res(operation, op.RES_state)
    return add_reg_res(operation, op.RES_dst)


def select_constant(ctx: X86ISel, value: Constant) -> Value | None:
    """Select opaque vector payloads at the constant-expansion boundary."""
    typ = value.type
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    if isinstance(value, (ConstantAggregateZero, UndefValue)):
        return constant_bits(ctx, 0, max(vector_bits(typ), 128))
    if not isinstance(value, ConstantVector):
        return None
    if isinstance(typ.element_type, PointerType):
        raise ValueError("Pointer vector constants must be expanded before selection")
    width = element_bits(typ)
    bits = 0
    for lane, element in enumerate(value.operands):
        if isinstance(element, ConstantFP):
            raw = element.bits
        elif isinstance(element, ConstantInt):
            raw = element.value
        elif isinstance(element, UndefValue):
            raw = 0
        else:
            raise ValueError("Unsupported vector constant element")
        bits |= (raw & ((1 << width) - 1)) << (lane * width)
    return constant_bits(ctx, bits, max(vector_bits(typ), 128))


def _index(instruction: Operation) -> int | None:
    index = instruction.operands[-1].value
    if g.int_constant(index) is None:
        raise ValueError("X86 vector lane indices must be constant")
    typ = g.value_type(instruction.operands[0].value)
    assert isinstance(typ, VectorType)
    number = g.operation(index).props(generic_ops.IConstProperties).value & (
        (1 << g.integer_bits(index)) - 1
    )
    return number if number < typ.num_elements else None


def _shift(
    ctx: X86ISel,
    block: Block,
    value: Value,
    count: int,
    *,
    left: bool = False,
) -> Value:
    if not count:
        return value
    return _unary(ctx, block, ins.I_PSLLDQri if left else ins.I_PSRLDQri, value, count)


def _reg_op(
    ctx: X86ISel, operation: Operation, spec: MIOperandSpec, value: Value
) -> None:
    """Read `value`, selected already or not, as operand `spec`."""
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, spec, value)
    else:
        isel._isel_reg_op(ctx, operation, spec, value)


def _half(typ: VectorType) -> VectorType:
    return VectorType(typ.element_type, typ.num_elements // 2)


def _extract(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    source = instruction.operands[0].value
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    index = _index(instruction)
    bits = _read_as_bits(instruction.results[0])
    block = isel_parent(ctx, instruction)
    if vector_bits(typ) == 512:
        # From the 128 bits that hold the lane (vextracti32x4).
        lanes = typ.num_elements // 4
        part = 0 if index is None else index // lanes
        quarter = _extract_quarter(ctx, block, source, part)
        outer = ctx.ymm, ctx.zmm
        ctx.ymm = ctx.zmm = False
        try:
            return _extract_lane(
                ctx,
                block,
                quarter,
                VectorType(typ.element_type, lanes),
                None if index is None else index % lanes,
                bits=bits,
            )
        finally:
            ctx.ymm, ctx.zmm = outer
    if vector_bits(typ) == 256:
        # From the 128-bit half that holds the lane (vextracti128).
        lanes = typ.num_elements // 2
        upper = index is not None and index >= lanes
        half = _extract_half(ctx, block, source, upper)
        outer = ctx.ymm
        ctx.ymm = False
        try:
            return _extract_lane(
                ctx,
                block,
                half,
                _half(typ),
                None if index is None else index % lanes,
                bits=bits,
            )
        finally:
            ctx.ymm = outer
    return _extract_lane(ctx, block, source, typ, index, bits=bits)


def _extract_lane(
    ctx: X86ISel,
    block: Block,
    source: Value,
    typ: VectorType,
    index: int | None,
    *,
    bits: bool = False,
) -> Value | Forward:
    """Lane `index`; `bits` if its readers are integer operations."""
    width = element_bits(typ)
    floating = typ.element_type in (*HALF_TYPES, typ_float, typ_double)
    if index and not floating:
        # pextrw (SSE2) and pextrb/d/q (SSE4.1) take the lane directly.
        extract = {16: ins.I_PEXTRWrri}
        if X86Feature.FeatureSSE41 in ctx.policy.features:
            extract |= {8: ins.I_PEXTRBrri, 32: ins.I_PEXTRDrri, 64: ins.I_PEXTRQrri}
        if width in extract:
            op = extract[width]
            operation = new_mi_operation(op, block, op.properties_type(src2=index))
            _reg_op(ctx, operation, op.OP_src1, source)
            return add_reg_res(operation, op.RES_dst)
        if width == 8:
            return _extract_byte_of_word(ctx, block, source, index)
    if (
        typ.element_type is typ_float
        and index == 1
        and X86Feature.FeatureSSE3 in ctx.policy.features
    ):
        # Only the scalar low lane is demanded. MOVSHDUP copies lane 1
        # there without an integer-domain shift or a tied destination.
        return _unary(ctx, block, ins.I_MOVSHDUPrr, source)
    value = (
        _bits(ctx, 0)
        if index is None
        else _shift_down(
            ctx, block, source, index * width // 8, floating=floating and not bits
        )
    )
    if floating:
        return value if g.is_selected(value, ctx.function) else Forward(value)
    op = ins.I_MOVPQIto64rr if width == 64 else ins.I_MOVPDI2DIrr
    return isel._register_move(ctx, block, op, value)


def _extract_byte_of_word(
    ctx: X86ISel, block: Block, source: Value, index: int
) -> Value:
    """Byte `index` without SSE4.1's `pextrb`: `pextrw` of the word that
    holds it, shifted down by a byte for an odd one, as LLVM's
    LowerEXTRACT_VECTOR_ELT does; the bits above the byte are the reader's
    to ignore."""
    word = new_mi_operation(
        ins.I_PEXTRWrri, block, ins.I_PEXTRWrri.properties_type(src2=index // 2)
    )
    _reg_op(ctx, word, ins.I_PEXTRWrri.OP_src1, source)
    value = add_reg_res(word, ins.I_PEXTRWrri.RES_dst)
    if index % 2 == 0:
        return value
    shift = new_mi_operation(
        ins.I_SHR32ri, block, ins.I_SHR32ri.properties_type(src2=8)
    )
    add_reg_op(shift, ins.I_SHR32ri.OP_src1, value)
    result = add_reg_res(shift, ins.I_SHR32ri.RES_dst)
    add_reg_res(shift, ins.I_SHR32ri.RES_EFLAGS)
    return result


def low_word(bits: Value) -> Value | None:
    """The value in an XMM register whose low 16 bits are the i16 `bits`: a
    `half` they are the bits of, or a vector they are lane 0 of."""
    if g.matches(bits, generic_ops.I_BitCast):
        half = g.input_value(bits, 0)
        return half if g.value_type(half) in HALF_TYPES else None
    if not g.matches(bits, generic_ops.I_ExtractElement):
        return None
    vector, index = g.data_inputs(g.operation(bits))
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    if (
        typ.element_type == IntegerType(16)
        and vector_bits(typ) <= 128
        and g.int_constant(index) == 0
    ):
        return vector
    return None


def _insert(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    source, scalar, _ = g.data_inputs(instruction)
    typ = g.value_type(instruction.results[0])
    assert isinstance(typ, VectorType)
    index = _index(instruction)
    block = isel_parent(ctx, instruction)
    if vector_bits(typ) == 512:
        if index is None:
            return constant_bits(ctx, 0, 512)
        if zero_lane_insert(instruction) and element_bits(typ) in (32, 64):
            return _zero_lane_zmm(ctx, block, scalar, typ)
        return _insert_zmm(ctx, block, instruction, typ)
    if vector_bits(typ) == 256:
        if index is None:
            return constant_bits(ctx, 0, 256)
        return _insert_ymm(ctx, block, instruction, typ)
    if index is None:
        return _bits(ctx, 0)
    if (
        index == 0
        and typ.element_type == IntegerType(16)
        and g.is_undef_or_poison(source)
        and (word := low_word(scalar)) is not None
    ):
        return Forward(word)
    if (
        typ.element_type == IntegerType(8)
        and X86Feature.FeatureSSE41 not in ctx.policy.features
    ):
        paired = _insert_byte_pairs(ctx, block, instruction, typ)
        if paired is not None:
            return paired
    return _insert_lane(ctx, block, source, scalar, typ, index)


def _insert_byte_pairs(
    ctx: X86ISel, block: Block, instruction: Operation, typ: VectorType
) -> Value | Forward | None:
    """Build adjacent byte lanes as words for SSE2's PINSRW.

    Only absorb inserts whose sole reader is the next insert in this block.
    Preserve untouched bytes, and take the last write to each lane. Missing
    partners retain the ordinary byte insert; no widened loads are introduced.
    """
    scalars: dict[int, Value] = {}
    operation = instruction
    source = instruction.results[0]
    while True:
        index = _index(operation)
        if index is None:
            break
        source, scalar, _ = g.data_inputs(operation)
        scalars.setdefault(index, scalar)
        if not (
            g.matches(source, generic_ops.I_InsertElement)
            and g.int_constant(g.operation(source).operands[-1].value) is not None
            and len(g.data_uses(source)) == 1
            and isel_parent(ctx, g.operation(source)) is block
        ):
            break
        operation = g.operation(source)
    pairs = [i for i in sorted(scalars) if i % 2 == 0 and i + 1 in scalars]
    if not pairs:
        return None
    result: Value | Forward = source
    word_type = VectorType(IntegerType(16), typ.num_elements // 2)
    for index in pairs:
        # The low byte must be clean: narrow arithmetic may leave arbitrary
        # upper bits. The high byte need not be extended, since PINSRW reads
        # only the low word after the shift.
        low = isel._isel_zero_extended_to(ctx, block, scalars.pop(index), 8, 32)
        high = scalars.pop(index + 1)
        shift = ins.I_SHL32ri
        shifted = new_mi_operation(shift, block, shift.properties_type(src2=8))
        _reg_op(ctx, shifted, shift.OP_src1, high)
        high_word = add_reg_res(shifted, shift.RES_dst)
        add_reg_res(shifted, shift.RES_EFLAGS)
        merge = ins.I_OR32rr
        merged = new_mi_operation(merge, block)
        add_reg_op(merged, merge.OP_src1, low)
        add_reg_op(merged, merge.OP_src2, high_word)
        word = add_reg_res(merged, merge.RES_dst)
        add_reg_res(merged, merge.RES_EFLAGS)
        result = _insert_lane(
            ctx,
            block,
            result.source_value if isinstance(result, Forward) else result,
            word,
            word_type,
            index // 2,
        )
    for index, scalar in sorted(scalars.items()):
        result = _insert_lane(
            ctx,
            block,
            result.source_value if isinstance(result, Forward) else result,
            scalar,
            typ,
            index,
        )
    return result


def _insert_ymm(
    ctx: X86ISel, block: Block, instruction: Operation, typ: VectorType
) -> Value:
    """A chain of inserts into a 256-bit vector, inserts that only the next
    one reads: each 128-bit half with lanes to set is built in an XMM
    register as for 128 bits, from the half of the chain's first vector
    (`vextracti128`) or from nothing, and put into that vector or a zeroed
    register (`vinserti128`)."""
    lanes = typ.num_elements // 2
    scalars: dict[int, Value] = {}
    current = instruction.results[0]
    while True:
        operation = g.operation(current)
        index = g.int_constant(operation.operands[-1].value)
        assert index is not None
        source, scalar, _ = g.data_inputs(operation)
        # The last insert of a lane wins.
        scalars.setdefault(index, scalar)
        if not (
            g.matches(source, generic_ops.I_InsertElement)
            and g.int_constant(g.operation(source).operands[-1].value) is not None
            and len(g.data_uses(source)) == 1
            and isel_parent(ctx, g.operation(source)) is block
        ):
            break
        current = source
    undefined = g.is_undef_or_poison(source)
    widened = None if undefined else _widened(source)
    if widened is not None and any(i >= lanes for i in scalars):
        return _insert_widened(ctx, block, widened, scalars, typ)
    result = constant_bits(ctx, 0, 256) if undefined else None
    for upper in (False, True):
        indices = [i for i in scalars if (i >= lanes) == upper]
        if not indices:
            continue
        if indices == [0] and result is None and _blends_lane_zero(typ, source):
            result = _blend_lane_zero(ctx, block, source, scalars[0], typ)
            continue
        outer = ctx.ymm
        ctx.ymm = False
        try:
            half: Value | Forward = (
                source if undefined else _extract_half(ctx, block, source, upper)
            )
            for i in sorted(indices):
                half = _insert_lane(
                    ctx,
                    block,
                    half.source_value if isinstance(half, Forward) else half,
                    scalars[i],
                    _half(typ),
                    i % lanes,
                )
        finally:
            ctx.ymm = outer
        put = _insert_half(ctx)
        operation = new_mi_operation(put, block, put.properties_type(src3=int(upper)))
        if result is None:
            _reg_op(ctx, operation, put.OP_src1, source)
        else:
            add_reg_op(operation, put.OP_src1, result)
        _reg_op(
            ctx,
            operation,
            put.OP_src2,
            half.source_value if isinstance(half, Forward) else half,
        )
        result = add_reg_res(operation, put.RES_dst)
    assert result is not None
    return result


def _insert_zmm(
    ctx: X86ISel, block: Block, instruction: Operation, typ: VectorType
) -> Value:
    """A chain of inserts into a 512-bit vector, inserts that only the next
    one reads, as `_insert_ymm()` builds one of 256 bits: each 128-bit part
    with lanes to set in an XMM register, from that part of the chain's
    first vector (`vextracti32x4`) or from nothing, put into that vector or
    a zeroed register (`vinserti32x4`)."""
    lanes = typ.num_elements // 4
    scalars: dict[int, Value] = {}
    current = instruction.results[0]
    while True:
        operation = g.operation(current)
        index = g.int_constant(operation.operands[-1].value)
        assert index is not None
        source, scalar, _ = g.data_inputs(operation)
        scalars.setdefault(index, scalar)
        if not (
            g.matches(source, generic_ops.I_InsertElement)
            and g.int_constant(g.operation(source).operands[-1].value) is not None
            and len(g.data_uses(source)) == 1
            and isel_parent(ctx, g.operation(source)) is block
        ):
            break
        current = source
    undefined = g.is_undef_or_poison(source)
    result = constant_bits(ctx, 0, 512) if undefined else None
    part_type = VectorType(typ.element_type, lanes)
    for part in range(4):
        indices = [i for i in scalars if i // lanes == part]
        if not indices:
            continue
        outer = ctx.ymm, ctx.zmm
        ctx.ymm = ctx.zmm = False
        try:
            if undefined:
                quarter: Value | Forward = constant_bits(ctx, 0, 128)
            else:
                extract = ins.I_VEXTRACTI32X4Zrri
                taken = new_mi_operation(
                    extract, block, extract.properties_type(idx=part)
                )
                _reg_op(ctx, taken, extract.OP_src1, source)
                quarter = add_reg_res(taken, extract.RES_dst)
            for i in sorted(indices):
                quarter = _insert_lane(
                    ctx,
                    block,
                    quarter.source_value if isinstance(quarter, Forward) else quarter,
                    scalars[i],
                    part_type,
                    i % lanes,
                )
        finally:
            ctx.ymm, ctx.zmm = outer
        put = ins.I_VINSERTI32X4Zrri
        operation = new_mi_operation(put, block, put.properties_type(src3=part))
        if result is None:
            _reg_op(ctx, operation, put.OP_src1, source)
        else:
            add_reg_op(operation, put.OP_src1, result)
        _reg_op(
            ctx,
            operation,
            put.OP_src2,
            quarter.source_value if isinstance(quarter, Forward) else quarter,
        )
        result = add_reg_res(operation, put.RES_dst)
    assert result is not None
    return result


def _widened(value: Value) -> tuple[Value, Value] | None:
    """For a shuffle that widens a 128-bit vector to 256 bits, its lanes in
    place and the upper half undefined, that vector and the undefined one
    the upper half reads: what a split of a wider vector makes of a 128-bit
    piece (`shufflevector %x, poison, <0, 1, 2, 3>` of `<2 x i64>`)."""
    if not g.matches(value, generic_ops.I_ShuffleVector):
        return None
    source, other = (operand.value for operand in g.operation(value).operands[:2])
    typ = g.value_type(source)
    if (
        not isinstance(typ, VectorType)
        or vector_bits(typ) != 128
        or vector_bits(g.value_type(value)) != 256
    ):
        return None
    undefined = _undefined(other)
    if undefined is None:
        return None
    mask = g.vector_mask(value)
    lanes = typ.num_elements
    if mask is None or any(
        lane is not None and lane != i and lane < lanes for i, lane in enumerate(mask)
    ):
        return None
    if any(lane is not None and lane < lanes for lane in mask[lanes:]):
        return None
    return source, undefined


def _undefined(value: Value, depth: int = 4) -> Value | None:
    """An undef or poison vector that `value` is, or a shuffle of only such
    vectors is, as splitting leaves of an undefined piece; None where some
    lane may be defined."""
    if g.is_undef_or_poison(value):
        return value
    if depth == 0 or not g.matches(value, generic_ops.I_ShuffleVector):
        return None
    mask = g.vector_mask(value)
    operands = g.operation(value).operands
    typ = g.value_type(operands[0].value)
    if mask is None or not isinstance(typ, VectorType):
        return None
    leaf: Value | None = None
    for lane in mask:
        if lane is None:
            continue
        leaf = _undefined(operands[lane // typ.num_elements].value, depth - 1)
        if leaf is None:
            return None
    return leaf if leaf is not None else _undefined(operands[0].value, depth - 1)


def _insert_widened(
    ctx: X86ISel,
    block: Block,
    widened: tuple[Value, Value],
    scalars: dict[int, Value],
    typ: VectorType,
) -> Value:
    """Inserts into a widened 128-bit vector (`_widened()`) with lanes to set
    in the upper half: the upper half built from nothing, `vmovq` for its
    lane 0, and put above the lower one, read as the YMM register around it
    (`vinserti128 $1`). Neither the widening nor its undefined upper half
    needs an instruction, as LLVM's INSERT_SUBREG into an undefined
    register."""
    lanes = typ.num_elements // 2
    halves: list[Value | Forward] = list(widened)
    outer = ctx.ymm
    ctx.ymm = False
    try:
        for i in sorted(scalars):
            upper = int(i >= lanes)
            half = halves[upper]
            halves[upper] = _insert_lane(
                ctx,
                block,
                half.source_value if isinstance(half, Forward) else half,
                scalars[i],
                _half(typ),
                i % lanes,
            )
    finally:
        ctx.ymm = outer
    low, high = (
        half.source_value if isinstance(half, Forward) else half for half in halves
    )
    put = _insert_half(ctx)
    operation = new_mi_operation(put, block, put.properties_type(src3=1))
    _reg_op(ctx, operation, put.OP_src1, low)
    _read_around(operation)
    _reg_op(ctx, operation, put.OP_src2, high)
    return add_reg_res(operation, put.RES_dst)


def _zero_other_lanes(source: Value) -> bool:
    """All constant lanes above lane zero are zero or unspecified."""
    constant = g.payload(source)
    if isinstance(constant, ConstantAggregateZero):
        return True
    return isinstance(constant, ConstantVector) and all(
        isinstance(lane, UndefValue)
        or (isinstance(lane, ConstantInt) and lane.value == 0)
        for lane in constant.operands[1:]
    )


_BLENDS = {typ_double: ins.I_VBLENDPDYrri, typ_float: ins.I_VBLENDPSYrri}


def _read_around(operation: Operation) -> None:
    """Let the last operand of `operation`, of class `x.vr256`, read an XMM
    value as the YMM register around it (`x.vr128<in x.vr256>`), where the
    instruction never reads the upper half."""
    constraint = operand_constraints(operation)[-1]
    assert isinstance(constraint, RegisterClassOperand)
    constraint.register_class = CLS_VR128
    constraint.outer_class = CLS_VR256


def _blends_lane_zero(typ: VectorType, source: Value) -> bool:
    """Whether `_blend_lane_zero()` inserts lane 0 of `typ` into `source`.
    An integer goes into a constant as `vpinsrd`/`vpinsrq` of its low half,
    which a constant with a zero upper half takes as it is, the
    `vinserti128` gone again (`_combine_low_half()` in x86/combine.py)."""
    return typ.element_type in _BLENDS or (
        isinstance(typ.element_type, (IntegerType, PointerType))
        and element_bits(typ) in (32, 64)
        and not g.matches(source, generic_ops.I_Constant)
    )


def _blend_lane_zero(
    ctx: X86ISel, block: Block, source: Value, scalar: Value, typ: VectorType
) -> Value:
    """Lane 0 of the scalar's register, read as the YMM register around it,
    over `source` (`vblendpd $1`), as LLVM's INSERT_SUBREG into an undefined
    register: the other lanes of that register are never read. An integer
    goes into an XMM register first (`vmovd`/`vmovq`, from memory where it
    is a load only this reads), and `vpblendd` takes its dwords."""
    moved: Value | None = None
    if typ.element_type in _BLENDS:
        op, immediate = _BLENDS[typ.element_type], 1
    else:
        width = element_bits(typ)
        op, immediate = ins.I_VPBLENDDYrri, 1 if width == 32 else 3
        outer = ctx.ymm
        ctx.ymm = False
        try:
            moved = _insert_memory_lane(
                ctx, block, source, scalar, typ, 0, undefined=True
            ) or isel._register_move(
                ctx,
                block,
                ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr,
                scalar,
            )
        finally:
            ctx.ymm = outer
    operation = new_mi_operation(op, block, op.properties_type(src3=immediate))
    _reg_op(ctx, operation, op.OP_src1, source)
    if moved is None:
        _reg_op(ctx, operation, op.OP_src2, scalar)
    else:
        add_reg_op(operation, op.OP_src2, moved)
    _read_around(operation)
    return add_reg_res(operation, op.RES_dst)


def _insert_lane(
    ctx: X86ISel,
    block: Block,
    source: Value,
    scalar: Value,
    typ: VectorType,
    index: int,
) -> Value | Forward:
    folded = _insert_memory_lane(ctx, block, source, scalar, typ, index)
    if folded is not None:
        return folded
    width = element_bits(typ)
    integer = isinstance(typ.element_type, (IntegerType, PointerType))
    sse41 = X86Feature.FeatureSSE41 in ctx.policy.features
    if (
        index == 0
        and integer
        and (width >= 32 or not (width == 16 or sse41))
        and _zero_other_lanes(source)
    ):
        # MOVD/MOVQ clear the remaining lanes without retaining a zero vector.
        # A narrow byte needs clearing first where PINSRB is unavailable.
        # Retain one-instruction PINSRB/W rather than add a GPR extension.
        value = (
            isel._isel_zero_extended_to(ctx, block, scalar, width, 32)
            if width < 32
            else scalar
        )
        move = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
        return isel._register_move(ctx, block, move, value)
    if not g.is_undef_or_poison(source) and integer and (width == 16 or sse41):
        # pinsrw (SSE2) and pinsrb/d/q (SSE4.1) put a register in a lane.
        op = {
            8: ins.I_PINSRBrri,
            16: ins.I_PINSRWrri,
            32: ins.I_PINSRDrri,
            64: ins.I_PINSRQrri,
        }[width]
        operation = new_mi_operation(op, block, op.properties_type(src3=index))
        _reg_op(ctx, operation, op.OP_src1, source)
        _reg_op(ctx, operation, op.OP_src2, scalar)
        return add_reg_res(operation, op.RES_dst)
    if not g.is_undef_or_poison(source) and typ.element_type is typ_float and sse41:
        # insertps: lane 0 of the scalar's register into lane `index`.
        op = ins.I_INSERTPSrri
        operation = new_mi_operation(op, block, op.properties_type(src3=index << 4))
        _reg_op(ctx, operation, op.OP_src1, source)
        _reg_op(ctx, operation, op.OP_src2, scalar)
        return add_reg_res(operation, op.RES_dst)
    value: Value = scalar
    if integer:
        op = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
        value = isel._register_move(ctx, block, op, scalar)
    if g.is_undef_or_poison(source):
        # Every other lane is undefined, so the scalar's register serves as it
        # is, moved up to its lane: no zeros or mask to blend in.
        if index == 0:
            return value if g.is_selected(value, ctx.function) else Forward(value)
        if width == 64:
            return _binary(ctx, block, ins.I_SHUFPDrri, value, value, 0)
        moved = _shift(ctx, block, value, index * width // 8, left=True)
        assert isinstance(moved, Value)
        return moved
    if width == 64:
        # Each source contributes one qword; the other scalar bits do not matter.
        return _binary(
            ctx,
            block,
            ins.I_SHUFPDrri,
            value if index == 0 else source,
            source if index == 0 else value,
            2 if index == 0 else 0,
        )
    mask = (1 << width) - 1
    low = _binary(ctx, block, ins.I_ANDPSrr, value, _bits(ctx, mask))
    inserted = _shift(ctx, block, low, index * width // 8, left=True)
    kept = _binary(
        ctx,
        block,
        ins.I_ANDPSrr,
        source,
        _bits(ctx, ((1 << 128) - 1) ^ (mask << (index * width))),
    )
    return _binary(ctx, block, ins.I_ORPSrr, kept, inserted)


def _insert_memory_lane(
    ctx: X86ISel,
    block: Block,
    source: Value,
    scalar: Value,
    typ: VectorType,
    index: int,
    *,
    undefined: bool = False,
) -> Value | None:
    """Read exactly one scalar lane into an XMM vector without a GPR copy;
    with `undefined`, into one whose other lanes nothing reads."""
    width = element_bits(typ)
    integer = isinstance(typ.element_type, (IntegerType, PointerType))
    undefined = (
        undefined
        or g.is_undef_or_poison(source)
        or (index == 0 and integer and width in (32, 64) and _zero_other_lanes(source))
    )
    sse41 = X86Feature.FeatureSSE41 in ctx.policy.features
    immediate = None
    if not undefined and width == 64:
        op = ins.I_MOVHPDrm if index else ins.I_MOVLPDrm
    elif not undefined and integer and (width == 16 or sse41):
        op = {
            8: ins.I_PINSRBrmi,
            16: ins.I_PINSRWrmi,
            32: ins.I_PINSRDrmi,
            64: ins.I_PINSRQrmi,
        }[width]
        immediate = index
    elif not undefined and typ.element_type is typ_float and sse41:
        op, immediate = ins.I_INSERTPSrmi, index << 4
    elif undefined and integer and width in (32, 64):
        op = ins.I_MOVDI2PDIrm if width == 32 else ins.I_MOV64toPQIrm
    else:
        return None
    match = isel._match_load_address_operand(ctx, scalar)
    if match is None:
        return None
    load, address = match
    properties = None if immediate is None else op.properties_type(src3=immediate)
    operation = new_mi_operation(op, block, properties)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    if not undefined:
        _reg_op(ctx, operation, op.OP_src1, source)
    memory = op.OP_src if undefined else op.OP_src2
    isel._isel_address_op(ctx, operation, memory, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    result = add_reg_res(operation, op.RES_dst)
    if not undefined or index == 0:
        return result
    if width == 64:
        return _binary(ctx, block, ins.I_SHUFPDrri, result, result, 0)
    return _shift(ctx, block, result, index * width // 8, left=True)


def _splat_load(shuffle: Operation) -> Operation | None:
    """A scalar load inserted into lane zero and repeated by this shuffle."""
    if shuffle.name is not generic_ops.I_ShuffleVector:
        return None
    insert = shuffle.operands[0].value
    if not g.matches(insert, generic_ops.I_InsertElement):
        return None
    vector, scalar, position = g.data_inputs(g.operation(insert))
    mask = g.vector_mask(shuffle.results[0])
    if (
        not g.is_undef_or_poison(vector)
        or g.int_constant(position) != 0
        or mask is None
        or not any(lane == 0 for lane in mask)
        or any(lane not in (0, None) for lane in mask)
        or not g.matches(scalar, generic_ops.I_Load)
    ):
        return None
    return g.operation(scalar)


def _load_splats(ctx: X86ISel, load: Operation) -> list[Operation]:
    """Supported splats of one ordinary scalar read.

    Select them together at the load, before its state consumers can force
    a scalar materialization. Broadcasting changes neither access width nor
    state dependencies; scalar floating-point users still read the original
    low lane. An integer's scalar users need a general register, so an
    integer load broadcasts only where splats are all that read it and no
    shift takes its count from the scalar behind one.
    The read dominates its users, including splats in successor blocks.
    Widen to YMM only for a same-block demand: a wide splat in a different
    path must not force low-half extracts on the original narrow paths.
    """
    typ = g.value_type(load.results[0])
    integer = isinstance(typ, IntegerType)
    if (
        not (typ in (typ_float, typ_double) or _integer_splat_width(typ))
        or load.props(MemoryAccessProperties).volatile
        or load.props(MemoryAccessProperties).ordering is not None
    ):
        return []
    splats = []
    for use in g.data_uses(load):
        if (
            not isinstance(use, OpOperand)
            or use.owner.name is not generic_ops.I_InsertElement
        ):
            if integer:
                return []
            continue
        for reader in g.data_uses(use.owner):
            if not isinstance(reader, OpOperand):
                if integer:
                    return []
                continue
            shuffle = reader.owner
            if _splat_load(shuffle) is not load or not shuffle.results[0].uses:
                if integer:
                    return []
                continue
            if integer and counts_a_shift(shuffle):
                return []
            result_type = g.value_type(shuffle.results[0])
            assert isinstance(result_type, VectorType)
            bits = vector_bits(result_type)
            if (
                bits <= element_bits(result_type)
                or bits not in (64, 128, 256)
                or _splat_feature(typ, bits) not in ctx.policy.features
            ):
                if integer:
                    return []
                continue
            if shuffle not in splats:
                splats.append(shuffle)
    if not any(
        shuffle.block is load.block
        and vector_bits(g.value_type(shuffle.results[0])) == 256
        for shuffle in splats
    ):
        narrow = [
            shuffle
            for shuffle in splats
            if vector_bits(g.value_type(shuffle.results[0])) <= 128
        ]
        if integer and len(narrow) < len(splats):
            return []
        splats = narrow
    return splats


def _integer_splat_width(typ: object) -> bool:
    return isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64)


def _splat_feature(typ: object, bits: int) -> X86Feature:
    """What a broadcast of a `typ` read into `bits` bits needs: `movddup`
    for a double up to 128 bits, `vmovddup`, `vbroadcastss` and
    `vbroadcastsd` for other 32- and 64-bit lanes, `vpbroadcastb` and
    `vpbroadcastw` for bytes and words."""
    if typ is typ_double and bits <= 128:
        return X86Feature.FeatureSSE3
    if isinstance(typ, IntegerType) and typ.bits < 32:
        return X86Feature.FeatureAVX2
    return X86Feature.FeatureAVX


# Broadcasts of an integer from memory by lane width, into an XMM and a YMM
# register, with AVX2 and with AVX alone, which has only the floating-point
# forms of 32 and 64 bits.
_INTEGER_SPLAT_LOADS = {
    8: ((ins.I_VPBROADCASTBrm, ins.I_VPBROADCASTBYrm), None),
    16: ((ins.I_VPBROADCASTWrm, ins.I_VPBROADCASTWYrm), None),
    32: (
        (ins.I_VPBROADCASTDrm, ins.I_VPBROADCASTDYrm),
        (ins.I_VBROADCASTSSrm, ins.I_VBROADCASTSSYrm),
    ),
    64: (
        (ins.I_VPBROADCASTQrm, ins.I_VPBROADCASTQYrm),
        (ins.I_MOVDDUPrm, ins.I_VBROADCASTSDYrm),
    ),
}


def select_splat_load(
    ctx: X86ISel, load: Operation, address: AddressMatch
) -> tuple[Value, Value] | None:
    """Select the widest demanded splat at the scalar load's state position."""
    splats = _load_splats(ctx, load)
    if not splats:
        return None
    wide = any(vector_bits(g.value_type(s.results[0])) == 256 for s in splats)
    typ = g.value_type(load.results[0])
    if isinstance(typ, IntegerType):
        avx2, avx = _INTEGER_SPLAT_LOADS[typ.bits]
        forms = avx2 if X86Feature.FeatureAVX2 in ctx.policy.features else avx
        assert forms is not None
        op = forms[wide]
    elif wide:
        op = ins.I_VBROADCASTSDYrm if typ is typ_double else ins.I_VBROADCASTSSYrm
    else:
        op = ins.I_MOVDDUPrm if typ is typ_double else ins.I_VBROADCASTSSrm
    block = isel_parent(ctx, load)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    isel._isel_address_op(ctx, operation, op.OP_src, address)
    state = add_state_res(operation, op.RES_state)
    value = add_reg_res(operation, op.RES_dst)
    # Scalar users of a float and narrow splats read the low half; an
    # integer read has no scalar users (`_load_splats()`).
    only_wide = isinstance(typ, IntegerType) and all(
        vector_bits(g.value_type(s.results[0])) == 256 for s in splats
    )
    low = _extract_half(ctx, block, value, False) if wide and not only_wide else value
    isel_map_state(ctx, load, state)
    isel_map_value(ctx, load, low)
    for shuffle in splats:
        bits = vector_bits(g.value_type(shuffle.results[0]))
        isel_map_value(ctx, shuffle, value if bits == 256 else low)
    return state, low


def _shuffle(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    if (load := _splat_load(instruction)) is not None and instruction in _load_splats(
        ctx, load
    ):
        if load.results[0] not in ctx.value_map:
            isel._isel_load(ctx, load)
        selected = ctx.value_map.get(instruction.results[0])
        if isinstance(selected, Value):
            return selected
    a, b = g.data_inputs(instruction)[:2]
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    width = element_bits(typ)
    mask = g.vector_mask(instruction.results[0])
    assert mask is not None
    block = isel_parent(ctx, instruction)
    if ctx.zmm:
        return _zmm_shuffle(ctx, block, instruction, a, b, mask)
    if ctx.ymm:
        return _ymm_shuffle(ctx, block, instruction, a, b, mask)
    choices = [
        (a if i < typ.num_elements else b, i % typ.num_elements)
        for i in (0 if lane is None else lane for lane in mask)
    ]
    defined = [(i, choice) for i, choice in enumerate(choices) if mask[i] is not None]
    result_bits = width * len(mask)
    # Contiguous lanes of one source: shift them down. Lanes above the
    # result's width are unspecified, so nothing needs clearing.
    if defined and all(
        source is defined[0][1][0] and lane - i == defined[0][1][1] - defined[0][0]
        for i, (source, lane) in defined
    ):
        source, first = defined[0][1][0], defined[0][1][1] - defined[0][0]
        # A piece widened to its neighbor's lanes stays in its register:
        # only its defined lanes need to lie within it. Lanes that move
        # take `pshufd` and the like where they do not reach the top,
        # which keep their source.
        if first >= 0 and (
            first + len(mask) <= typ.num_elements
            or (first == 0 and defined[-1][0] < typ.num_elements)
        ):
            moved = _shift_down(
                ctx,
                block,
                source,
                first * width // 8,
                floating=typ.element_type in (typ_float, typ_double)
                and not _read_as_bits(instruction.results[0]),
            )
            return moved if g.is_selected(moved, ctx.function) else Forward(moved)
    half = len(mask) // 2
    if (
        result_bits == 128
        and len(mask) == 2 * half
        and all(mask[i] is None or choices[i] == (a, i) for i in range(half))
        and all(
            mask[half + i] is None or choices[half + i] == (b, i) for i in range(half)
        )
    ):
        # Two packed truncations of XMM registers, one pack of both.
        left, right = _packed_truncation(a), _packed_truncation(b)
        if (
            left is not None
            and right is not None
            and left[1] is right[1]
            and vector_bits(g.value_type(left[0])) == 128
            and vector_bits(g.value_type(right[0])) == 128
        ):
            return _binary(ctx, block, left[1], left[0], right[0])
    if width == 16 and len(defined) > 0 and len(mask) <= 8:
        source = defined[0][1][0]
        if g.matches(source, generic_ops.I_InsertElement) and all(
            value is source for _, (value, _) in defined
        ):
            built = _scalar_word_shuffle(ctx, block, source, mask, choices)
            if built is not None:
                return built
    if result_bits <= 128:
        plan = plan_shuffle(
            _register_mask(mask, (a, b), typ), width, ctx.policy.features
        )
        if plan is not None:
            return _emit_shuffle(ctx, block, instruction, plan, (a, b))
    lanes = len(mask)
    if lanes == typ.num_elements and all(
        lane is None or lane % lanes == i for i, lane in enumerate(mask)
    ):
        return _in_place_logic(ctx, block, width, mask, a, b)
    # Byte shifts and masks cover the remaining fixed permutations on SSE2.
    result = _bits(ctx, 0)
    mask_value = _bits(ctx, (1 << width) - 1)
    for i, (source, lane) in enumerate(choices):
        if mask[i] is None:
            continue
        low = _shift(ctx, block, source, lane * width // 8)
        low = _binary(ctx, block, ins.I_ANDPSrr, low, mask_value)
        placed = _shift(ctx, block, low, i * width // 8, left=True)
        result = _binary(ctx, block, ins.I_ORPSrr, result, placed)
    return result


def _register_mask(
    mask: Sequence[int | None], inputs: tuple[Value, Value], typ: VectorType
) -> tuple[int | None, ...]:
    """`mask` of vectors of type `typ`, of at most 128 bits, as one of whole
    XMM registers, the lanes above the vectors and those of an undefined
    input undefined."""
    count = typ.num_elements
    lanes = 128 // element_bits(typ)
    widened = [
        None
        if lane is None or g.is_undef_or_poison(inputs[lane // count])
        else lane // count * lanes + lane % count
        for lane in mask
    ]
    return (*widened, *([None] * (lanes - len(mask))))


def _in_place_logic(
    ctx: X86ISel,
    block: Block,
    width: int,
    mask: Sequence[int | None],
    a: Value,
    b: Value,
) -> Value:
    """A shuffle that keeps every lane in place, on SSE2: the lanes of `b`
    under a mask and those of `a` outside it, or-ed together."""
    select = sum(
        ((1 << width) - 1) << (i * width)
        for i, lane in enumerate(mask)
        if lane is not None and lane >= len(mask)
    )
    kept = _binary(ctx, block, ins.I_ANDNPSrr, _bits(ctx, select), a)
    moved = _binary(ctx, block, ins.I_ANDPSrr, b, _bits(ctx, select))
    return _binary(ctx, block, ins.I_ORPSrr, kept, moved)


def _scalar_word_shuffle(
    ctx: X86ISel,
    block: Block,
    source: Value,
    mask: tuple[int | None, ...],
    choices: list[tuple[Value, int]],
) -> Value | None:
    """Shuffle a scalar word and zero lanes directly from MOVD.

    MOVD can leave garbage in word 1 of a narrow scalar's dword, but clears
    words 2 and above. Select word 2 whenever the original shuffle needs a
    zero, avoiding the zero extension otherwise needed by the insertion.
    """
    insertion = g.operation(source)
    seed, scalar, index = g.data_inputs(insertion)
    if (
        g.int_constant(index) != 0
        or not _zero_other_lanes(seed)
        or len(g.data_uses(source)) != 1
        or any(
            i >= 4 and choices[i][1] == 0
            for i, lane in enumerate(mask)
            if lane is not None
        )
    ):
        return None
    value = isel._register_move(ctx, block, ins.I_MOVDI2PDIrr, scalar)
    immediate = sum(
        (0 if i < len(mask) and mask[i] is not None and choices[i][1] == 0 else 2)
        << (2 * i)
        for i in range(4)
    )
    return _unary(ctx, block, ins.I_PSHUFLWri, value, immediate)


def _ymm_shuffle(
    ctx: X86ISel,
    block: Block,
    instruction: Operation,
    a: Value,
    b: Value,
    mask: tuple[int | None, ...],
) -> Value | Forward:
    """The shuffles of 256-bit vectors that vector legalization lets
    through: broadcasts of a scalar, those of two 256-bit vectors that
    `plan_shuffle()` has a plan for, the halves that piece mode takes apart
    and puts together around conversions between 128 and 256 bits, and the
    quarters and eighths it takes out for wider extensions. Any other goes
    byte by byte (`_shuffle_by_bytes()`)."""
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    lanes = typ.num_elements
    defined = [(i, lane) for i, lane in enumerate(mask) if lane is not None]
    if (
        all(lane == 0 for _, lane in defined)
        and g.matches(a, generic_ops.I_InsertElement)
        and g.int_constant(g.input_value(a, 2)) == 0
    ):
        return _broadcast(ctx, block, a, typ)
    source_bits = vector_bits(typ)
    result_bits = element_bits(typ) * len(mask)
    if (
        result_bits == 256
        and (lane := lane_splat(mask, element_bits(typ), lanes)) is not None
    ):
        return _lane_splat(ctx, block, a, lane, typ)
    widened = _widened(a) if b is a or _undefined(b) is not None else None
    if result_bits == 256 and widened is not None:
        # A lane of the lower half of a widened vector in all lanes, as
        # a splat of that 128-bit vector.
        narrow = g.value_type(widened[0])
        assert isinstance(narrow, VectorType)
        reads = [
            None if lane is None or (lane >= lanes and b is not a) else lane % lanes
            for lane in mask
        ]
        if (
            lane := lane_splat(reads, element_bits(typ), narrow.num_elements)
        ) is not None:
            return _lane_splat(ctx, block, widened[0], lane, narrow)
    if source_bits == 256 and result_bits == 256:
        # Lanes of an undefined input are undefined.
        mask = tuple(
            None
            if lane is None or g.is_undef_or_poison((a, b)[lane // lanes])
            else lane
            for lane in mask
        )
        plan = plan_shuffle(mask, element_bits(typ), ctx.policy.features)
        if plan is not None:
            return _emit_shuffle(ctx, block, instruction, plan, (a, b))
    if (
        source_bits == 256
        and result_bits == 128
        and defined
        and (start := defined[0][1] - defined[0][0]) in (0, lanes // 2)
        and all(lane == start + i for i, lane in defined)
    ):
        # vextracti128: the upper half, or a copy of the lower one.
        return _extract_half(ctx, block, a, start != 0)
    if (
        source_bits == 256
        and result_bits <= 128
        and narrowing_permute(
            g.value_type(instruction.results[0]), typ, ctx.policy.features
        )
    ):
        # A permute of the YMM registers whose low half is the result,
        # which x86_combine reads in place (`vextracti128 $0`).
        padded = tuple(
            None
            if lane is None or g.is_undef_or_poison((a, b)[lane // lanes])
            else lane
            for lane in (*mask, *[None] * (lanes - len(mask)))
        )
        plan = plan_shuffle(padded, element_bits(typ), ctx.policy.features)
        if plan is not None:
            wide = _emit_shuffle(ctx, block, instruction, plan, (a, b))
            if isinstance(wide, Forward):
                wide = wide.source_value
            return _extract_half(ctx, block, wide, False)
    if (
        source_bits == 256
        and result_bits in (32, 64)
        and defined
        and (start := defined[0][1] - defined[0][0]) >= 0
        and all(lane == start + i for i, lane in defined)
        and start // (lanes // 2) == (start + len(mask) - 1) // (lanes // 2)
    ):
        return _quarter(ctx, block, a, start * element_bits(typ) // 8)
    if (
        source_bits == 128
        and result_bits == 256
        and all(lane == i for i, lane in defined)
    ):
        # Two narrowed YMM vectors concatenate as one two-input pack,
        # instead of separately packing/permuting each into an XMM half.
        left, right = _packed_truncation(a), _packed_truncation(b)
        if (
            left is not None
            and right is not None
            and left[1] is right[1]
            and X86Feature.FeatureAVX2 in ctx.policy.features
            and vector_bits(g.value_type(left[0])) == 256
            and vector_bits(g.value_type(right[0])) == 256
        ):
            packed = _binary(ctx, block, left[1], left[0], right[0])
            return _pack_lane_order(block, packed)
        # The upper half put into the YMM register around the lower one,
        # whose upper bits it replaces (LLVM: INSERT_SUBREG into an
        # undefined register, then vinserti128).
        return _join_halves(ctx, block, a, b)
    return _shuffle_by_bytes(ctx, block, a, b, mask)


def _join_halves(ctx: X86ISel, block: Block, low: Value, high: Value) -> Value:
    """Two XMM values as the halves of a YMM one."""
    insert = _insert_half(ctx)
    both = new_mi_operation(insert, block, insert.properties_type(src3=1))
    _reg_op(ctx, both, insert.OP_src1, low)
    _read_around(both)
    _reg_op(ctx, both, insert.OP_src2, high)
    return add_reg_res(both, insert.RES_dst)


def _join_zmm_halves(ctx: X86ISel, block: Block, low: Value, high: Value) -> Value:
    """Two YMM values as the halves of a ZMM one."""
    op = ins.I_VINSERTI64X4Zrri
    operation = new_mi_operation(op, block, op.properties_type(src3=1))
    _reg_op(ctx, operation, op.OP_src1, low)
    _reg_op(ctx, operation, op.OP_src2, high)
    # The lower half is the YMM register inside the result's ZMM one.
    constraint = operand_constraints(operation)[0]
    assert isinstance(constraint, RegisterClassOperand)
    constraint.register_class = CLS_VR256X
    constraint.outer_class = CLS_VR512
    return add_reg_res(operation, op.RES_dst)


def _shuffle_by_bytes(
    ctx: X86ISel,
    block: Block,
    a: Value,
    b: Value,
    mask: Sequence[int | None],
) -> Value:
    """Any shuffle of `a` and `b`, of YMM or ZMM registers or to one, for
    those that have no better form: each 128 bits of the result from the 128
    bits of the inputs that hold its lanes, the bytes of each moved to their
    places with zeros around them (`vpshufb`) and or-ed together.

        <8 x i16> (13, 12, 9, 8, 5, 4, 1, 0) of a YMM register %a:
          vextracti128 $1, %a  ->  %high
          vpshufb {10,11,8,9,2,3,0,1,-,...}, %high
          vpshufb {-,...,10,11,8,9,2,3,0,1}, %a
          vpor

    Legalization prefers shuffles of halves where there is no plan for the
    whole (`narrow_lanes()` in x86/isel/vector_legalize.py), so this only
    has to work, for whatever shape gets here."""
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    size = element_bits(typ) // 8
    count, per_part = typ.num_elements, 16 // size
    outer = ctx.ymm, ctx.zmm
    ctx.ymm = ctx.zmm = False
    try:
        taken: dict[tuple[int, int], Value] = {}
        results: list[Value] = []
        for start in range(0, len(mask), per_part):
            controls: dict[tuple[int, int], list[int]] = {}
            for place, lane in enumerate(mask[start : start + per_part]):
                if lane is None or g.is_undef_or_poison((a, b)[lane // count]):
                    continue
                source = lane // count, lane % count // per_part
                control = controls.setdefault(source, [0x80] * 16)
                first = lane % count % per_part * size
                for byte in range(size):
                    control[place * size + byte] = first + byte
            result: Value | None = None
            for source, control in controls.items():
                if source not in taken:
                    value = (a, b)[source[0]]
                    taken[source] = _part(
                        ctx, block, value, vector_bits(typ), source[1]
                    )
                moved = _binary(
                    ctx,
                    block,
                    ins.I_PSHUFBrr,
                    taken[source],
                    _bits(ctx, int.from_bytes(bytes(control), "little")),
                )
                result = (
                    moved
                    if result is None
                    else _binary(ctx, block, ins.I_PORrr, result, moved)
                )
            results.append(_bits(ctx, 0) if result is None else result)
        if len(results) == 1:
            return results[0]
        halves = [
            _join_halves(ctx, block, *results[n : n + 2])
            for n in range(0, len(results), 2)
        ]
        return halves[0] if len(halves) == 1 else _join_zmm_halves(ctx, block, *halves)
    finally:
        ctx.ymm, ctx.zmm = outer


def _part(ctx: X86ISel, block: Block, value: Value, bits: int, part: int) -> Value:
    """128 bits of `value`, a register of `bits` bits."""
    if bits == 512:
        return _extract_quarter(ctx, block, value, part)
    if bits == 256:
        return _extract_half(ctx, block, value, part != 0)
    return value


def _read_as_bits(value: Value) -> bool:
    """Whether every reader of a float or a vector of floats takes its bits
    as integers."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is generic_ops.I_BitCast
        and _integer_lanes(use.owner.results[0])
        for use in value.uses
    )


def _integer_lanes(value: Value) -> bool:
    typ = g.value_type(value)
    return isinstance(
        typ.element_type if isinstance(typ, VectorType) else typ, IntegerType
    )


def _shift_down(
    ctx: X86ISel, block: Block, value: Value, count: int, *, floating: bool
) -> Value:
    """`value` moved down by `count` bytes, with unspecified bits above.
    Floating-point readers get the upper half from `unpckhpd`, in their own
    domain and a byte shorter than the shift; a value only read as integers
    (`_read_as_bits()`) stays with the shift."""
    if floating and count == 8:
        return _binary(ctx, block, ins.I_UNPCKHPDrr, value, value)
    return _shift(ctx, block, value, count)


def _quarter(ctx: X86ISel, block: Block, value: Value, offset: int) -> Value:
    """The bytes of the 256-bit `value` from `offset` on, within one half, at
    the bottom of an XMM register, as piece mode takes a quarter or an
    eighth of a YMM register apart for the extensions that widen it four
    or eight times (LLVM: `vextracti128`, then `vpshufd`). The lower half
    is shifted in place."""
    if offset == 0:
        return _extract_half(ctx, block, value, False)
    upper = offset >= 16
    if upper:
        value = _extract_half(ctx, block, value, True)
        offset -= 16
        if offset == 0:
            return value
    # The VEX form, untied, as reading part of a YMM register needs: piece
    # mode keeps 256-bit vectors to AVX2.
    op = ins.I_VPSRLDQri
    shift = new_mi_operation(op, block, op.properties_type(src2=offset))
    _reg_op(ctx, shift, op.OP_src1, value)
    if not upper:
        _low_half(shift, 0)
    return add_reg_res(shift, op.RES_dst)


class _StepForm(NamedTuple):
    """The 128-bit instructions of a step of x86/isel/shuffle_plan.py: its
    register and memory form (`vector_form()` gives the wider ones), and
    those of the floating-point domain where it has them."""

    register: MIOperationName
    memory: MIOperationName
    floating: tuple[MIOperationName, MIOperationName] | None = None


# The steps that are one instruction of two registers, in their order.
_STEP_FORMS = {
    "punpcklbw": _StepForm(ins.I_PUNPCKLBWrr, ins.I_PUNPCKLBWrm),
    "punpckhbw": _StepForm(ins.I_PUNPCKHBWrr, ins.I_PUNPCKHBWrm),
    "punpcklwd": _StepForm(ins.I_PUNPCKLWDrr, ins.I_PUNPCKLWDrm),
    "punpckhwd": _StepForm(ins.I_PUNPCKHWDrr, ins.I_PUNPCKHWDrm),
    "punpckldq": _StepForm(
        ins.I_PUNPCKLDQrr, ins.I_PUNPCKLDQrm, (ins.I_UNPCKLPSrr, ins.I_UNPCKLPSrm)
    ),
    "punpckhdq": _StepForm(
        ins.I_PUNPCKHDQrr, ins.I_PUNPCKHDQrm, (ins.I_UNPCKHPSrr, ins.I_UNPCKHPSrm)
    ),
    "punpcklqdq": _StepForm(
        ins.I_PUNPCKLQDQrr, ins.I_PUNPCKLQDQrm, (ins.I_UNPCKLPDrr, ins.I_UNPCKLPDrm)
    ),
    "punpckhqdq": _StepForm(
        ins.I_PUNPCKHQDQrr, ins.I_PUNPCKHQDQrm, (ins.I_UNPCKHPDrr, ins.I_UNPCKHPDrm)
    ),
}

# Those with an immediate after them.
_IMMEDIATE_STEP_FORMS = {
    "shufps": _StepForm(ins.I_SHUFPSrri, ins.I_SHUFPSrmi),
    "shufpd": _StepForm(ins.I_SHUFPDrri, ins.I_SHUFPDrmi),
    "palignr": _StepForm(ins.I_PALIGNRrri, ins.I_PALIGNRrmi),
    "pblendw": _StepForm(ins.I_PBLENDWrri, ins.I_PBLENDWrmi),
    "blend": _StepForm(
        ins.I_VPBLENDDrri, ins.I_VPBLENDDrmi, (ins.I_BLENDPSrri, ins.I_BLENDPSrmi)
    ),
}

# Those of one register and an immediate.
_UNARY_STEP_FORMS = {
    "pshufd": _StepForm(
        ins.I_PSHUFDri, ins.I_PSHUFDmi, (ins.I_VPERMILPSri, ins.I_VPERMILPSmi)
    ),
    "pshuflw": _StepForm(ins.I_PSHUFLWri, ins.I_PSHUFLWmi),
    "pshufhw": _StepForm(ins.I_PSHUFHWri, ins.I_PSHUFHWmi),
}

# Splats by the lane's width: integer and floating, register and memory.
_SPLATS = {
    8: ("VPBROADCASTB", "VPBROADCASTB"),
    16: ("VPBROADCASTW", "VPBROADCASTW"),
    32: ("VPBROADCASTD", "VBROADCASTSS"),
    64: ("VPBROADCASTQ", "VBROADCASTSD"),
}


def _emit_shuffle(
    ctx: X86ISel,
    block: Block,
    instruction: Operation,
    plan: Plan,
    inputs: tuple[Value, Value],
) -> Value | Forward:
    """The instructions of `plan` for the shuffle `instruction` of `inputs`."""
    typ = g.value_type(inputs[0])
    assert isinstance(typ, VectorType)
    reads = [0, 0]
    pending, seen = [plan], {plan}
    while pending:
        step = pending.pop()
        sources = operands(step)
        if isinstance(step, Step) and dword_permutation(step) is not None:
            sources = sources[:1]
        for operand in sources:
            if isinstance(operand, Source):
                reads[operand.index] += 1
            elif operand not in seen:
                seen.add(operand)
                pending.append(operand)
    whole = vector_bits(typ) == _register_bits(ctx)
    emitter = _PlanEmitter(
        ctx,
        block,
        instruction,
        inputs,
        typ.element_type in (typ_float, typ_double),
        tuple(whole and count == 1 for count in reads),
    )
    result = emitter.emit(plan)
    return result if g.is_selected(result, ctx.function) else Forward(result)


@dataclass(slots=True)
class _PlanEmitter:
    """The instructions of a shuffle plan (x86/isel/shuffle_plan.py) of
    `inputs`, each step once (`done`), in the registers `ctx` is selecting
    for. `floating` picks the forms of the floating-point domain. An input
    that one instruction of the plan reads as its last operand (`foldable`)
    and that is a load comes from memory."""

    ctx: X86ISel
    block: Block
    instruction: Operation
    inputs: tuple[Value, Value]
    floating: bool
    foldable: tuple[bool, ...]
    done: dict[Plan, Value] = field(default_factory=dict)

    def emit(self, plan: Plan) -> Value:
        if isinstance(plan, Source):
            return self.inputs[plan.index]
        known = self.done.get(plan)
        if known is None:
            known = self.done[plan] = self._emit(plan)
        return known

    def _emit(self, plan: Plan) -> Value:
        ctx = self.ctx
        if isinstance(plan, Halves):
            # Bit 3 of each selector zeroes its half.
            low, high = (8 if half is None else half for half in plan.halves)
            forms = (
                (ins.I_VPERM2F128rri, ins.I_VPERM2F128rmi)
                if self.floating
                else (ins.I_VPERM2I128rri, ins.I_VPERM2I128rmi)
            )
            first, second = plan.first, plan.second
            if self._loads(first) and not self._loads(second):
                first, second = second, first
                low, high = (half if half == 8 else half ^ 2 for half in (low, high))
            return self.instruction_of(forms, [first, second], low | high << 4)
        if isinstance(plan, Permute):
            lanes = [k if lane is None else lane for k, lane in enumerate(plan.lanes)]
            if plan.width == 64:
                letter = "PD" if self.floating else "Q"
                kind = "Z" if ctx.zmm else "Y"
                immediate = sum(
                    (lane & 3) << (2 * k) for k, lane in enumerate(lanes[:4])
                )
                return self.instruction_of(
                    _form_pair(f"VPERM{letter}{kind}", "ri", "mi"),
                    [plan.source],
                    immediate,
                )
            indices = _lane_bits(
                ctx, sum((lane & 7) << (32 * k) for k, lane in enumerate(lanes))
            )
            return self.instruction_of(
                _form_pair("VPERMPSY" if self.floating else "VPERMDY", "rr", "rm"),
                [indices, plan.source],
            )
        if isinstance(plan, Table):
            return self._table(plan)
        if isinstance(plan, Splat):
            return self._splat(plan)
        assert isinstance(plan, Step)
        return self._step(plan)

    def _table(self, plan: Table) -> Value:
        """The lanes `plan` names, undefined ones in place, by the vector of
        their indices: `vpermb`, `vpermw`, `vpermd` or `vpermq` of one
        register, `vpermt2b`, ..., `vpermt2q` of two, the `ps` and `pd`
        forms for floating-point lanes."""
        ctx = self.ctx
        count = len(plan.lanes)
        first, second = plan.first, plan.second
        swap = 0
        if second is not None and not self._loads(second) and self._loads(first):
            first, second, swap = second, first, count
        span = count if second is None else 2 * count
        indices = _lane_bits(
            ctx,
            sum(
                ((k if lane is None else lane ^ swap) % span) << (plan.width * k)
                for k, lane in enumerate(plan.lanes)
            ),
        )
        letter = {8: "B", 16: "W", 32: "D", 64: "Q"}[plan.width]
        if self.floating:
            letter = "PS" if plan.width == 32 else "PD"
        kind = "Z" if ctx.zmm else "Z256" if ctx.ymm else "Z128"
        if second is None:
            forms = _form_pair(f"VPERM{letter}{kind}", "rr", "rm")
            return self.instruction_of(forms, [indices, first])
        forms = _form_pair(f"VPERMT2{letter}{kind}", "rr", "rm")
        return self.instruction_of(forms, [first, indices, second])

    def _splat(self, plan: Splat) -> Value:
        ctx = self.ctx
        if plan.width == 64 and not (ctx.ymm or ctx.zmm):
            return self.instruction_of(
                (ins.I_MOVDDUPrr, ins.I_MOVDDUPrm), [plan.source]
            )
        kind = "Z" if ctx.zmm else "Y" if ctx.ymm else ""
        name = _SPLATS[plan.width][self.floating] + kind
        result = self.instruction_of(_form_pair(name, "rr", "rm"), [plan.source])
        operation = result.owner
        assert isinstance(operation, Operation)
        if operation.name is getattr(ins, f"I_{name}rr") and kind:
            # The XMM register at the bottom of the source.
            constraint = operand_constraints(operation)[0]
            assert isinstance(constraint, RegisterClassOperand)
            constraint.register_class = CLS_VR512 if ctx.zmm else CLS_VR256
            constraint.subregister_index = X86SubReg.sub_xmm
        return result

    def _step(self, plan: Step) -> Value:
        ctx = self.ctx
        op, first, second = plan.op, plan.first, plan.second
        immediate = plan.immediate
        size = _register_bits(ctx)
        if (
            op == "punpcklqdq"
            and first == second
            and self.floating
            and size == 128
            and X86Feature.FeatureSSE3 in ctx.policy.features
        ):
            # Its operand is not tied, unlike that of `unpcklpd`.
            return self.instruction_of((ins.I_MOVDDUPrr, ins.I_MOVDDUPrm), [first])
        dwords = dword_permutation(plan)
        if dwords is not None and (
            self._loads(first)
            # Without VEX the step ties its first operand.
            or (not self.floating and X86Feature.FeatureAVX not in ctx.policy.features)
        ):
            return self._form(_UNARY_STEP_FORMS["pshufd"], [first], dwords)
        form = _STEP_FORMS.get(op)
        if form is not None:
            return self._form(form, [first, second])
        if (
            op == "pshufd"
            and self.floating
            and X86Feature.FeatureAVX in ctx.policy.features
            and not self._loads(first)
        ):
            # Shorter than `vpermilps`, whose memory form has one operand.
            form = _IMMEDIATE_STEP_FORMS["shufps"]
            return self._form(form, [first, first], immediate)
        form = _UNARY_STEP_FORMS.get(op)
        if form is not None:
            return self._form(form, [first], immediate)
        if (
            op in ("blend", "pblendw")
            and self._loads(first)
            and not self._loads(second)
        ):
            first, second = second, first
            immediate ^= (1 << (size // 32)) - 1 if op == "blend" else 0xFF
        if op == "pblendw" and self.floating:
            # Whole dwords; the immediate of `blendps` does not repeat.
            dwords = sum((immediate >> (2 * k) & 1) << k for k in range(4))
            immediate = sum(dwords << shift for shift in range(0, size // 32, 4))
            forms = (ins.I_BLENDPSrri, ins.I_BLENDPSrmi)
            return self._vector_op(forms, [first, second], immediate)
        form = _IMMEDIATE_STEP_FORMS.get(op)
        if form is not None:
            return self._form(form, [first, second], immediate)
        if op == "insertps":
            # From memory it reads one dword, not a lane of 16 bytes.
            into, lane = self.emit(first), self.emit(second)
            return _binary(ctx, self.block, ins.I_INSERTPSrri, into, lane, immediate)
        if op == "align":
            kind = "Z" if ctx.zmm else "Z256"
            name = "VALIGND"
            if not immediate % 2:
                name, immediate = "VALIGNQ", immediate // 2
            forms = _form_pair(f"{name}{kind}", "rri", "rmi")
            return self.instruction_of(forms, [first, second], immediate)
        if op == "shuf128":
            letter = "F" if self.floating else "I"
            forms = _form_pair(f"VSHUF{letter}64X2Z", "rri", "rmi")
            return self.instruction_of(forms, [first, second], immediate)
        if op == "permilps":
            control = _lane_bits(ctx, plan.control)
            return _binary(
                ctx, self.block, ins.I_VPERMILPSrr, self.emit(first), control
            )
        if op == "select":
            return self._select(first, second, plan.control)
        assert op in ("pshufb", "pshufb_or"), op
        control = _lane_bits(ctx, plan.control)
        result = _binary(ctx, self.block, ins.I_PSHUFBrr, self.emit(first), control)
        if op == "pshufb_or":
            control = _lane_bits(ctx, immediate)
            other = _binary(ctx, self.block, ins.I_PSHUFBrr, self.emit(second), control)
            result = _binary(ctx, self.block, ins.I_PORrr, result, other)
        return result

    def _select(self, first: Plan, second: Plan, control: int) -> Value:
        """The bits of `second` where `control` has them set, else those of
        `first`: `vpternlogq`, or `vpblendvb` without AVX-512VL."""
        ctx = self.ctx
        size = _register_bits(ctx)
        if not ctx.zmm and X86Feature.FeatureVLX not in ctx.policy.features:
            op = ins.I_VPBLENDVBYrrr if ctx.ymm else ins.I_VPBLENDVBrrr
            return self.instruction_of(
                (op, None), [first, second, _lane_bits(ctx, control)]
            )
        if self._loads(first) and not self._loads(second):
            first, second = second, first
            control ^= (1 << size) - 1
        kind = "Z" if ctx.zmm else "Z256" if ctx.ymm else "Z128"
        return self.instruction_of(
            _form_pair(f"VPTERNLOGQ{kind}", "rri", "rmi"),
            [first, _lane_bits(ctx, control), second],
            0xB8,
        )

    def _form(
        self, form: _StepForm, plans: list[Plan | Value], immediate: int | None = None
    ) -> Value:
        forms = (form.register, form.memory)
        if self.floating and form.floating is not None:
            avx = X86Feature.FeatureAVX in self.ctx.policy.features
            if avx or form.floating[0] is not ins.I_VPERMILPSri:
                forms = form.floating
        return self._vector_op(forms, plans, immediate)

    def _vector_op(
        self,
        forms: tuple[MIOperationName, MIOperationName],
        plans: list[Plan | Value],
        immediate: int | None = None,
    ) -> Value:
        register, memory = (vector_form(self.ctx, op) for op in forms)
        return self.instruction_of((register, memory), plans, immediate)

    def _loads(self, plan: Plan) -> bool:
        return self._load(plan) is not None

    def _load(self, plan: Plan) -> tuple[Operation, AddressMatch] | None:
        """The load that the last operand `plan` of an instruction can be."""
        if not isinstance(plan, Source) or not self.foldable[plan.index]:
            return None
        return _foldable_load(
            self.ctx, self.inputs[plan.index], hoist_consumer=self.instruction
        )

    def instruction_of(
        self,
        forms: tuple[MIOperationName, MIOperationName | None],
        plans: Sequence[Plan | Value],
        immediate: int | None = None,
    ) -> Value:
        """The register form of `forms` with the values of `plans` and then
        `immediate`, or the memory form where the last one is a load that
        folds."""
        ctx = self.ctx
        *others, last = plans
        registers = [p if isinstance(p, Value) else self.emit(p) for p in others]
        op, memory = forms
        match = None if memory is None or isinstance(last, Value) else self._load(last)
        if match is None:
            registers.append(last if isinstance(last, Value) else self.emit(last))
        else:
            assert memory is not None
            op = memory
        properties = (
            None
            if immediate is None
            else op.properties_type(**{f"src{len(plans) + 1}": immediate})
        )
        operation = new_mi_operation(op, self.block, properties)
        if match is not None:
            load, address = match
            state = isel._state_input(ctx, load)
            isel._isel_state_op(ctx, operation, op.OP_state, state)
        unnumbered = hasattr(op, "OP_src")
        for number, value in enumerate(registers, 1):
            spec = op.OP_src if unnumbered else getattr(op, f"OP_src{number}")
            _reg_op(ctx, operation, spec, value)
        if match is not None:
            spec = op.OP_src if unnumbered else getattr(op, f"OP_src{len(plans)}")
            isel._isel_address_op(ctx, operation, spec, address)
            isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)


def _form_pair(
    name: str, register: str, memory: str
) -> tuple[MIOperationName, MIOperationName]:
    return getattr(ins, f"I_{name}{register}"), getattr(ins, f"I_{name}{memory}")


def select_lane_store(ctx: X86ISel, store: Operation) -> Value | None:
    """A store of a vector lane only the store reads, straight from the
    128-bit half that holds it (`vextracti128` first for the upper half of
    a YMM register, `vextracti32x4` for a quarter of a ZMM one), as llc
    does. The first lane of the half, an integer, is a `movlps` or `movd`
    to memory, without a general register between. Another lane is a
    `movhps` as a qword, and with SSE4.1 `extractps $k` as a float and
    `pextrb`/`pextrw`/`pextrd $k` as an integer: no shift down before a
    `movss` or `movd` (TSVC `s128`). Returns the store's state, or `None`
    for other stores."""
    value, pointer = (operand.value for operand in store.operands[:2])
    if len(value.uses) != 1 or not g.matches(value, generic_ops.I_ExtractElement):
        return None
    extract = g.operation(value)
    source = extract.operands[0].value
    typ = g.value_type(source)
    index = _index(extract)
    if (
        not isinstance(typ, VectorType)
        or vector_bits(typ) not in (128, 256, 512)
        or index is None
    ):
        return None
    width = element_bits(typ)
    lanes = 128 // width
    lane = index % lanes
    floating = typ.element_type in (typ_float, typ_double)
    op: MIOperationName | None = None
    if lane == 0:
        # A floating-point lane is its register's scalar already.
        if not floating:
            op = {32: ins.I_MOVPDI2DImr, 64: ins.I_MOVLPSmr}.get(width)
    elif width == 64:
        op = ins.I_MOVHPSmr
    elif X86Feature.FeatureSSE41 in ctx.policy.features:
        if width == 32:
            op = ins.I_EXTRACTPSmri if floating else ins.I_PEXTRDmri
        elif not floating:
            op = {8: ins.I_PEXTRBmri, 16: ins.I_PEXTRWmri}.get(width)
    if op is None:
        return None
    block = isel_parent(ctx, store)
    half = source
    if vector_bits(typ) == 256:
        half = _extract_half(ctx, block, source, index >= lanes)
    elif vector_bits(typ) == 512:
        half = _extract_quarter(ctx, block, source, index // lanes)
    whole = not hasattr(op, "OP_src1")
    properties = op.properties_type() if whole else op.properties_type(src2=lane)
    operation = new_mi_operation(op, block, properties)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, store))
    _reg_op(ctx, operation, op.OP_src if whole else op.OP_src1, half)
    address = match_address(pointer, ctx.data_layout, protected=ctx.protected_addresses)
    isel._isel_address_op(ctx, operation, op.OP_dst, address)
    return add_state_res(operation, op.RES_state)


def _insert_half(ctx: X86ISel) -> MIOperationName:
    """The instruction that replaces one half of a YMM register; AVX alone
    has the floating-point one."""
    if X86Feature.FeatureAVX2 in ctx.policy.features:
        return ins.I_VINSERTI128rri
    return ins.I_VINSERTF128rri


def _extract_half(ctx: X86ISel, block: Block, value: Value, upper: bool) -> Value:
    extract = (
        ins.I_VEXTRACTI128rri
        if X86Feature.FeatureAVX2 in ctx.policy.features
        else ins.I_VEXTRACTF128rri
    )
    operation = new_mi_operation(
        extract, block, extract.properties_type(src2=int(upper))
    )
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, extract.OP_src1, value)
    else:
        isel._isel_reg_op(ctx, operation, extract.OP_src1, value)
    return add_reg_res(operation, extract.RES_dst)


def _extract_quarter(ctx: X86ISel, block: Block, value: Value, part: int) -> Value:
    """128 bits of the 512-bit `value`, `vextracti32x4 $part`."""
    extract = ins.I_VEXTRACTI32X4Zrri
    operation = new_mi_operation(extract, block, extract.properties_type(idx=part))
    _reg_op(ctx, operation, extract.OP_src1, value)
    return add_reg_res(operation, extract.RES_dst)


def _zmm_shuffle(
    ctx: X86ISel,
    block: Block,
    instruction: Operation,
    a: Value,
    b: Value,
    mask: tuple[int | None, ...],
) -> Value | Forward:
    """The shuffles of 512-bit vectors that vector legalization lets
    through (`_zmm_operation()` in x86/isel/vector_legalize.py): broadcasts
    of a scalar, two 256-bit vectors joined (`vinserti64x4 $1`, the lower
    one read as the ZMM register around it), a 256-bit half taken out
    (`vextracti64x4`), the low 128 or 256 bits kept with zeros above
    (`zmm_zero_upper()`), every second, fourth or eighth lane kept by a
    truncation of wider lanes (`zmm_truncation()`), the start of a narrow
    vector repeated (`zmm_unit_broadcast()`), another lane of one repeated
    (`zmm_lane_splat()`) and the lanes of one or two vectors that
    `zmm_shuffle_plan()` has a plan for. Any other goes byte by byte
    (`_shuffle_by_bytes()`)."""
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    if (
        all(lane in (None, 0) for lane in mask)
        and g.matches(a, generic_ops.I_InsertElement)
        and g.int_constant(g.input_value(a, 2)) == 0
    ):
        # A lane-zero insert can feed splats of several result widths.
        # The insert selects this path, but does not set the result class.
        bits = element_bits(typ) * len(mask)
        if bits == 256:
            return _broadcast(ctx, block, a, typ)
        wide = _broadcast_zmm(ctx, block, a, typ)
        if bits == 512:
            return wide
        op = ins.I_VEXTRACTI32X4Zrri
        extract = new_mi_operation(op, block, op.properties_type(idx=0))
        add_reg_op(extract, op.OP_src1, wide)
        return add_reg_res(extract, op.RES_dst)
    unit = zmm_unit_broadcast(instruction, ctx.policy.features)
    if unit is not None:
        return _unit_broadcast_zmm(ctx, block, instruction, a, typ, unit)
    lane = zmm_lane_splat(instruction, ctx.policy.features)
    if lane is not None:
        return _lane_splat(ctx, block, a, lane, typ)
    kept = zmm_zero_upper(instruction)
    if kept is not None:
        return _zero_upper_zmm(ctx, block, a, kept)
    wide = zmm_truncation(instruction, ctx.policy.features)
    if wide is not None:
        letter = {8: "B", 16: "W", 32: "D", 64: "Q"}
        narrow = letter[element_bits(typ)]
        return _unary(ctx, block, getattr(ins, f"I_VPMOV{letter[wide]}{narrow}Zrr"), a)
    first = zmm_subvector(instruction)
    if first is None and (plan := zmm_shuffle_plan(instruction, ctx.policy.features)):
        return _emit_shuffle(ctx, block, instruction, plan, (a, b))
    if first == ZMM_JOIN:
        return _join_zmm_halves(ctx, block, a, b)
    if first is None:
        return _shuffle_by_bytes(ctx, block, a, b, mask)
    width = element_bits(typ)
    if width * len(mask) == 256:
        return _extract_zmm_half(ctx, block, a, first != 0)
    part = 128 // width
    quarter = _extract_quarter(ctx, block, a, first // part)
    if not first % part:
        return quarter
    outer = ctx.ymm, ctx.zmm
    ctx.ymm = ctx.zmm = False
    try:
        return _shift(ctx, block, quarter, first % part * width // 8)
    finally:
        ctx.ymm, ctx.zmm = outer


def _zero_upper_zmm(ctx: X86ISel, block: Block, value: Value, kept: int) -> Value:
    """The low `kept` bits (128 or 256) of the 512-bit `value`, zeros above:
    `vmovdqa` of its XMM or YMM register, a VEX move that zeroes the ZMM
    register above it, put into a zeroed ZMM register (`vinserti32x4 $0`,
    which x86_combine removes, or `vinserti64x4 $0`)."""
    move = ins.I_VMOVDQArr if kept == 128 else ins.I_VMOVDQAYrr
    operation = new_mi_operation(move, block)
    _reg_op(ctx, operation, move.OP_src, value)
    # A VEX instruction reads the low part of one of zmm0 to zmm15.
    constraint = operand_constraints(operation)[0]
    assert isinstance(constraint, RegisterClassOperand)
    constraint.register_class = CLS_VR512_0_15
    constraint.subregister_index = (
        X86SubReg.sub_xmm if kept == 128 else X86SubReg.sub_ymm
    )
    low = add_reg_res(operation, move.RES_dst)
    op = ins.I_VINSERTI32X4Zrri if kept == 128 else ins.I_VINSERTI64X4Zrri
    insert = new_mi_operation(op, block, op.properties_type(src3=0))
    add_reg_op(insert, op.OP_src1, constant_bits(ctx, 0, 512))
    add_reg_op(insert, op.OP_src2, low)
    return add_reg_res(insert, op.RES_dst)


def _extract_zmm_half(ctx: X86ISel, block: Block, value: Value, upper: bool) -> Value:
    """The lower or upper 256 bits of the 512-bit `value`, `vextracti64x4`."""
    extract = ins.I_VEXTRACTI64X4Zrri
    operation = new_mi_operation(
        extract, block, extract.properties_type(idx=int(upper))
    )
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, extract.OP_src1, value)
    else:
        isel._isel_reg_op(ctx, operation, extract.OP_src1, value)
    return add_reg_res(operation, extract.RES_dst)


def _broadcast_zmm(ctx: X86ISel, block: Block, insert: Value, typ: VectorType) -> Value:
    """The scalar that `insert` puts into lane 0, in every lane of a ZMM
    register: from memory where it is loaded, from its XMM register for
    floating point, from its general register for integers, as LLVM's
    `vpbroadcastd %ebp, %zmm0`."""
    scalar = g.input_value(insert, 1)
    width = element_bits(typ)
    floating = typ.element_type in (typ_float, typ_double)
    match = isel._match_load_address_operand(ctx, scalar)
    if match is not None:
        load, address = match
        op = {
            8: ins.I_VPBROADCASTBZrm,
            16: ins.I_VPBROADCASTWZrm,
            32: ins.I_VBROADCASTSSZrm if floating else ins.I_VPBROADCASTDZrm,
            64: ins.I_VBROADCASTSDZrm if floating else ins.I_VPBROADCASTQZrm,
        }[width]
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    if floating:
        op = ins.I_VBROADCASTSSZrr if width == 32 else ins.I_VBROADCASTSDZrr
        return isel._register_move(ctx, block, op, scalar)
    op = {
        8: ins.I_VPBROADCASTBrZrr,
        16: ins.I_VPBROADCASTWrZrr,
        32: ins.I_VPBROADCASTDrZrr,
        64: ins.I_VPBROADCASTQrZrr,
    }[width]
    return isel._register_move(ctx, block, op, scalar)


def _unit_broadcast_zmm(
    ctx: X86ISel,
    block: Block,
    instruction: Operation,
    value: Value,
    typ: VectorType,
    unit: int,
) -> Value:
    """The first `unit` bits of the vector `value` of at most 128 bits in
    every `unit` bits of a ZMM register (`zmm_unit_broadcast()`): from
    memory where a load of just those bits that only the shuffle reads
    gives it (`vpbroadcastd (%rdi), %zmm0`, `vbroadcasti32x4`), else from
    its XMM register (`vpbroadcastd`, `vshufi64x2 $0` of the ZMM register
    around it for 128 bits). Lanes of floats take `vbroadcastss` and
    `vbroadcastsd` where the unit is one lane."""
    floating = typ.element_type in (typ_float, typ_double) and unit == element_bits(typ)
    match = (
        isel._match_load_address_operand(ctx, value, hoist_consumer=instruction)
        if vector_bits(typ) == unit
        else None
    )
    if match is not None:
        load, address = match
        op = {
            8: ins.I_VPBROADCASTBZrm,
            16: ins.I_VPBROADCASTWZrm,
            32: ins.I_VBROADCASTSSZrm if floating else ins.I_VPBROADCASTDZrm,
            64: ins.I_VBROADCASTSDZrm if floating else ins.I_VPBROADCASTQZrm,
            128: ins.I_VBROADCASTI32X4Zrm,
        }[unit]
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    if unit < 128:
        op = {
            8: ins.I_VPBROADCASTBZrr,
            16: ins.I_VPBROADCASTWZrr,
            32: ins.I_VBROADCASTSSZrr if floating else ins.I_VPBROADCASTDZrr,
            64: ins.I_VBROADCASTSDZrr if floating else ins.I_VPBROADCASTQZrr,
        }[unit]
        operation = new_mi_operation(op, block)
        _reg_op(ctx, operation, op.OP_src, value)
        return add_reg_res(operation, op.RES_dst)
    op = ins.I_VSHUFI64X2Zrri
    operation = new_mi_operation(op, block, op.properties_type(src3=0))
    for spec in (op.OP_src1, op.OP_src2):
        _reg_op(ctx, operation, spec, value)
    # Both read the XMM register inside a ZMM one.
    for constraint in operand_constraints(operation)[:2]:
        assert isinstance(constraint, RegisterClassOperand)
        constraint.register_class = CLS_VR128X
        constraint.outer_class = CLS_VR512
    return add_reg_res(operation, op.RES_dst)


def _zero_lane_zmm(ctx: X86ISel, block: Block, scalar: Value, typ: VectorType) -> Value:
    """`scalar` in lane 0 of a 512-bit vector of zeros: a VEX move into an
    XMM register, which zeroes the rest of the ZMM register, and that put
    into a zeroed ZMM register (`vinserti32x4 $0`), which x86_combine
    removes, as LLVM's SUBREG_TO_REG needs no instruction."""
    width = element_bits(typ)
    if typ.element_type in (typ_float, typ_double):
        # The scalar's lane 0 into a zeroed XMM register.
        zero = constant_bits(ctx, 0, 128)
        op = ins.I_VBLENDPSrri if width == 32 else ins.I_VBLENDPDrri
        operation = new_mi_operation(op, block, op.properties_type(src3=1))
        add_reg_op(operation, op.OP_src1, zero)
        isel._isel_reg_op(ctx, operation, op.OP_src2, scalar)
        low = add_reg_res(operation, op.RES_dst)
    elif width in (32, 64):
        move = ins.I_VMOV64toPQIrr if width == 64 else ins.I_VMOVDI2PDIrr
        low = isel._register_move(ctx, block, move, scalar)
    else:
        raise ValueError("Unsupported lane width for a 512-bit insert")
    op = ins.I_VINSERTI32X4Zrri
    operation = new_mi_operation(op, block, op.properties_type(src3=0))
    add_reg_op(operation, op.OP_src1, constant_bits(ctx, 0, 512))
    add_reg_op(operation, op.OP_src2, low)
    return add_reg_res(operation, op.RES_dst)


def _broadcast(ctx: X86ISel, block: Block, insert: Value, typ: VectorType) -> Value:
    """The scalar that `insert` puts into lane 0, in every lane of a YMM
    register: the only 256-bit shuffle legalization lets through
    (`_broadcast()` of x86/isel/vector_legalize.py). Floating point is in an
    XMM register already; integers move there first."""
    scalar = g.input_value(insert, 1)
    width = element_bits(typ)
    match = isel._match_load_address_operand(ctx, scalar)
    if match is not None:
        # Broadcast straight from memory.
        load, address = match
        floating = typ.element_type in (typ_float, typ_double)
        op = {
            8: ins.I_VPBROADCASTBYrm,
            16: ins.I_VPBROADCASTWYrm,
            32: ins.I_VBROADCASTSSYrm if floating else ins.I_VPBROADCASTDYrm,
            64: ins.I_VBROADCASTSDYrm if floating else ins.I_VPBROADCASTQYrm,
        }[width]
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    if typ.element_type in (typ_float, typ_double):
        op = ins.I_VBROADCASTSSYrr if width == 32 else ins.I_VBROADCASTSDYrr
        return isel._register_move(ctx, block, op, scalar)
    move = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
    low = isel._register_move(ctx, block, move, scalar)
    op = {
        8: ins.I_VPBROADCASTBYrr,
        16: ins.I_VPBROADCASTWYrr,
        32: ins.I_VPBROADCASTDYrr,
        64: ins.I_VPBROADCASTQYrr,
    }[width]
    return isel._register_move(ctx, block, op, low)


def _lane_splat(
    ctx: X86ISel, block: Block, source: Value, lane: int, typ: VectorType
) -> Value:
    """Lane `lane` of the vector `source` of at most 128 bits, for a ZMM
    register at most 256, in all lanes of a YMM or ZMM register:
    `vbroadcastss`, `vpbroadcastd` and the others from the XMM register, or
    from the lane's bytes in memory where `source` is a load only this
    reads. Another lane than 0 moves down by `vpshufd`, or `vpsrldq` for
    other widths, first, after `vextracti128 $1` from the upper half; qword
    lane 1 for a YMM register is one `vpermq`/`vpermpd` of the XMM register
    read as YMM, as in LLVM."""
    width = element_bits(typ)
    floating = typ.element_type in (typ_float, typ_double)
    match = isel._match_load_address_operand(ctx, source)
    if match is not None and lane:
        moved = _displaced(match[1], lane * width // 8)
        match = None if moved is None else (match[0], moved)
    if match is not None:
        load, address = match
        op = {
            8: ins.I_VPBROADCASTBYrm,
            16: ins.I_VPBROADCASTWYrm,
            32: ins.I_VBROADCASTSSYrm if floating else ins.I_VPBROADCASTDYrm,
            64: ins.I_VBROADCASTSDYrm if floating else ins.I_VPBROADCASTQYrm,
        }[width]
        if ctx.zmm:
            op = _ZMM_BROADCASTS[op]
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    if lane and width == 64 and not ctx.zmm:
        op = ins.I_VPERMPDYri if floating else ins.I_VPERMQYri
        operation = new_mi_operation(op, block, op.properties_type(src2=0x55))
        _reg_op(ctx, operation, op.OP_src1, source)
        _read_around(operation)
        return add_reg_res(operation, op.RES_dst)
    low: Value = source
    # A YMM source, of which the next instruction reads the lower half.
    whole = vector_bits(typ) == 256
    if whole and lane * width >= 128:
        low = _extract_half(ctx, block, source, True)
        lane -= 128 // width
        whole = False
    if lane:
        # The lane at the bottom.
        outer = ctx.ymm, ctx.zmm
        ctx.ymm = ctx.zmm = False
        try:
            moved = (
                _unary(ctx, block, ins.I_PSHUFDri, low, lane * 0x55)
                if width == 32
                else _shift(ctx, block, low, lane * width // 8)
            )
        finally:
            ctx.ymm, ctx.zmm = outer
        if whole:
            assert isinstance(moved.owner, Operation)
            _low_half(moved.owner, 0)
            whole = False
        low = moved
    op = {
        8: ins.I_VPBROADCASTBYrr,
        16: ins.I_VPBROADCASTWYrr,
        32: ins.I_VBROADCASTSSYrr if floating else ins.I_VPBROADCASTDYrr,
        64: ins.I_VBROADCASTSDYrr if floating else ins.I_VPBROADCASTQYrr,
    }[width]
    if ctx.zmm:
        op = _ZMM_BROADCASTS[op]
    operation = new_mi_operation(op, block)
    _reg_op(ctx, operation, op.OP_src, low)
    if whole:
        _low_half(operation, 0)
    return add_reg_res(operation, op.RES_dst)


_ZMM_BROADCASTS: dict[MIOperationName, MIOperationName] = {
    getattr(ins, f"I_{name}Y{form}"): getattr(ins, f"I_{name}Z{form}")
    for name in (
        "VPBROADCASTB",
        "VPBROADCASTW",
        "VPBROADCASTD",
        "VPBROADCASTQ",
        "VBROADCASTSS",
        "VBROADCASTSD",
    )
    for form in ("rr", "rm")
}


def _displaced(match: AddressMatch, offset: int) -> AddressMatch | None:
    """`match` `offset` bytes further on, or None where the displacement no
    longer fits its 32 bits."""
    address = match.address or ConstantAddress(0)
    displacement = address.offset + offset
    if not -(1 << 31) <= displacement < 1 << 31:
        return None
    return AddressMatch(
        ConstantAddress(
            displacement, address.relocation, address.symbol_or_stackaddress
        ),
        match.base,
        match.index,
        match.scale,
        match.segment,
    )


def _sign(ctx: X86ISel, block: Block, value: Value, *, absolute: bool) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    width = element_bits(typ)
    mask = (1 << (width - 1)) - 1 if absolute else 1 << (width - 1)
    bits = sum(mask << (i * width) for i in range(typ.num_elements))
    return _binary(
        ctx,
        block,
        ins.I_ANDPSrr if absolute else ins.I_XORPSrr,
        value,
        _bits(ctx, bits),
    )


def _all_ones(ctx: X86ISel, _block: Block) -> Value:
    return _bits(ctx, (1 << 128) - 1)


def _not(ctx: X86ISel, block: Block, value: Value) -> Value:
    return _binary(ctx, block, ins.I_XORPSrr, value, _all_ones(ctx, block))


# The predicate of `cmpps`/`cmppd` for each fcmp predicate, and whether its
# operands swap.
_FLOAT_PREDICATES: dict[LLVMPredicate, tuple[int, bool]] = {
    LLVMPredicate.OEQ: (0, False),
    LLVMPredicate.OLT: (1, False),
    LLVMPredicate.OLE: (2, False),
    LLVMPredicate.UNO: (3, False),
    LLVMPredicate.UNE: (4, False),
    LLVMPredicate.UGE: (5, False),
    LLVMPredicate.UGT: (6, False),
    LLVMPredicate.ORD: (7, False),
    LLVMPredicate.OGT: (1, True),
    LLVMPredicate.OGE: (2, True),
    LLVMPredicate.ULT: (6, True),
    LLVMPredicate.ULE: (5, True),
}


def _float_compare(
    ctx: X86ISel, block: Block, predicate: LLVMPredicate, a: Value, b: Value, width: int
) -> Value:
    op = ins.I_CMPPSrri if width == 32 else ins.I_CMPPDrri
    if predicate is LLVMPredicate.FCMP_TRUE:
        return _all_ones(ctx, block)
    if predicate is LLVMPredicate.FCMP_FALSE:
        return _bits(ctx, 0)
    if predicate in (LLVMPredicate.UEQ, LLVMPredicate.ONE):
        # Equal or unordered; ordered and unequal.
        first = _float_compare(
            ctx,
            block,
            LLVMPredicate.OEQ if predicate is LLVMPredicate.UEQ else LLVMPredicate.ORD,
            a,
            b,
            width,
        )
        second = _float_compare(
            ctx,
            block,
            LLVMPredicate.UNO if predicate is LLVMPredicate.UEQ else LLVMPredicate.UNE,
            a,
            b,
            width,
        )
        combine = ins.I_ORPSrr if predicate is LLVMPredicate.UEQ else ins.I_ANDPSrr
        return _binary(ctx, block, combine, first, second)
    code, swap = _FLOAT_PREDICATES[predicate]
    if swap:
        a, b = b, a
    op = vector_form(ctx, op)
    operation = new_mi_operation(op, block, op.properties_type(cc=code))
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _flip_sign(
    ctx: X86ISel, block: Block, value: Value, width: int, lanes: int
) -> Value:
    """`value` with each lane's sign bit flipped, so that a signed compare
    orders it as unsigned; a constant flips at compile time."""
    sign = 1 << (width - 1)
    constant = g.payload(value)
    if isinstance(constant, ConstantVector) and all(
        isinstance(lane, ConstantInt) for lane in constant.operands
    ):
        bits = 0
        for i, lane in enumerate(constant.operands):
            assert isinstance(lane, ConstantInt)
            bits |= ((lane.value ^ sign) & ((1 << width) - 1)) << (i * width)
        return _lane_bits(ctx, bits)
    if isinstance(constant, ConstantAggregateZero):
        return _bits(ctx, sum(sign << (i * width) for i in range(lanes)))
    flip = _bits(ctx, sum(sign << (i * width) for i in range(lanes)))
    return _binary(ctx, block, ins.I_XORPSrr, value, flip)


def _compare_by_minimum(
    ctx: X86ISel, block: Block, predicate: LLVMPredicate, a: Value, b: Value, width: int
) -> Value | None:
    """An unsigned compare as `x == min(x, y)` for `x <= y` and `x ==
    max(x, y)` for `x >= y`, where one instruction takes the minimum: two
    instructions and one constant at most, where a signed compare of lanes
    with flipped sign bits takes a constant for the flip too, and `<=` one
    more instruction for the negation. A strict compare with a constant is
    one that is not strict with the next constant, as LLVM's
    `LowerVSETCC()` makes it, or equality where that is the last one."""
    forms = {
        8: (ins.I_PMINUBrr, ins.I_PMAXUBrr, ins.I_PCMPEQBrr),
        16: (ins.I_PMINUWrr, ins.I_PMAXUWrr, ins.I_PCMPEQWrr),
        32: (ins.I_PMINUDrr, ins.I_PMAXUDrr, ins.I_PCMPEQDrr),
    }.get(width)
    if forms is None or (
        width != 8 and X86Feature.FeatureSSE41 not in ctx.policy.features
    ):
        return None
    minimum, maximum, equal = forms
    less = predicate in (LLVMPredicate.ULT, LLVMPredicate.ULE)
    if predicate in (LLVMPredicate.ULT, LLVMPredicate.UGT):
        constant = g.payload(b)
        if not isinstance(constant, ConstantVector):
            return None
        bits = 0
        for i, lane in enumerate(constant.operands):
            if not isinstance(lane, ConstantInt):
                return None
            bound = (lane.value & ((1 << width) - 1)) + (-1 if less else 1)
            if bound < 0 or bound >> width:
                return None
            bits |= bound << (i * width)
        b = _lane_bits(ctx, bits)
        if bits == (0 if less else (1 << (width * len(constant.operands))) - 1):
            # Below 1, or above all but the greatest.
            return _binary(ctx, block, equal, a, b)
    bounded = _binary(ctx, block, minimum if less else maximum, a, b)
    return _binary(ctx, block, equal, bounded, a)


def select_mask(ctx: X86ISel, compare: Operation) -> Value:
    """The mask of vector `icmp`/`fcmp` `compare`: each lane all ones where
    it holds, zeros where not, at the width of the operands' lanes."""
    a, b = g.data_inputs(compare)
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    width = element_bits(typ)
    block = isel_parent(ctx, compare)
    predicate = compare.props(CompareProperties).pred
    if vector_bits(typ) == 512:
        # Into a mask register, its lanes from there.
        mask = compare_into_mask(ctx, compare)
        letter = {8: "B", 16: "W", 32: "D", 64: "Q"}[width]
        return isel._register_move(
            ctx, block, getattr(ins, f"I_VPMOVM2{letter}Zrk"), mask
        )
    if compare.name is generic_ops.I_FCmp:
        return _float_compare(ctx, block, predicate, a, b, width)
    equal = {
        8: ins.I_PCMPEQBrr,
        16: ins.I_PCMPEQWrr,
        32: ins.I_PCMPEQDrr,
        64: ins.I_PCMPEQQrr,
    }
    greater = {
        8: ins.I_PCMPGTBrr,
        16: ins.I_PCMPGTWrr,
        32: ins.I_PCMPGTDrr,
        64: ins.I_PCMPGTQrr,
    }
    if predicate in (LLVMPredicate.EQ, LLVMPredicate.NE):
        mask = _fold_binary_load(
            ctx,
            compare,
            equal[width],
            a,
            b,
            commutative=True,
            memory_bits=vector_bits(typ),
        )
        if mask is None:
            mask = _binary(ctx, block, equal[width], a, b)
        return mask if predicate is LLVMPredicate.EQ else _not(ctx, block, mask)
    unsigned = predicate in (
        LLVMPredicate.UGT,
        LLVMPredicate.UGE,
        LLVMPredicate.ULT,
        LLVMPredicate.ULE,
    )
    if unsigned:
        same_sign = compare.props(CompareProperties).flags & FLAG_SAMESIGN or (
            sign_bits_clear(a) and sign_bits_clear(b)
        )
        if not same_sign or predicate in (LLVMPredicate.UGE, LLVMPredicate.ULE):
            mask = _compare_by_minimum(ctx, block, predicate, a, b, width)
            if mask is not None:
                return mask
        # Lanes of the same sign have the same order signed and unsigned.
        unsigned = not same_sign
    if unsigned:
        a = _flip_sign(ctx, block, a, width, typ.num_elements)
        b = _flip_sign(ctx, block, b, width, typ.num_elements)
    # Greater than, the swapped operands for less than; the others negate.
    swap, negate = {
        LLVMPredicate.SGT: (False, False),
        LLVMPredicate.UGT: (False, False),
        LLVMPredicate.SLT: (True, False),
        LLVMPredicate.ULT: (True, False),
        LLVMPredicate.SGE: (True, True),
        LLVMPredicate.UGE: (True, True),
        LLVMPredicate.SLE: (False, True),
        LLVMPredicate.ULE: (False, True),
    }[predicate]
    if swap:
        a, b = b, a
    mask = _fold_binary_load(
        ctx,
        compare,
        greater[width],
        a,
        b,
        commutative=False,
        memory_bits=vector_bits(typ),
    )
    if mask is None:
        mask = _binary(ctx, block, greater[width], a, b)
    return _not(ctx, block, mask) if negate else mask


# The predicates of AVX-512's compares of floating-point lanes into a mask
# register, as LLVM's X86 lowering takes them for each condition.
_EVEX_FLOAT_PREDICATES: dict[LLVMPredicate, int] = {
    LLVMPredicate.OEQ: 0x00,
    LLVMPredicate.OLT: 0x01,
    LLVMPredicate.OLE: 0x02,
    LLVMPredicate.UNO: 0x03,
    LLVMPredicate.UNE: 0x04,
    LLVMPredicate.UGE: 0x05,
    LLVMPredicate.UGT: 0x06,
    LLVMPredicate.ORD: 0x07,
    LLVMPredicate.UEQ: 0x08,
    LLVMPredicate.ULT: 0x09,
    LLVMPredicate.ULE: 0x0A,
    LLVMPredicate.FCMP_FALSE: 0x0B,
    LLVMPredicate.ONE: 0x0C,
    LLVMPredicate.OGE: 0x0D,
    LLVMPredicate.OGT: 0x0E,
    LLVMPredicate.FCMP_TRUE: 0x0F,
}

# Those of integer lanes, `vpcmp` for signed ones and `vpcmpu` for unsigned.
_EVEX_INTEGER_PREDICATES: dict[LLVMPredicate, tuple[int, bool]] = {
    LLVMPredicate.EQ: (0, False),
    LLVMPredicate.NE: (4, False),
    LLVMPredicate.SLT: (1, False),
    LLVMPredicate.SLE: (2, False),
    LLVMPredicate.SGE: (5, False),
    LLVMPredicate.SGT: (6, False),
    LLVMPredicate.ULT: (1, True),
    LLVMPredicate.ULE: (2, True),
    LLVMPredicate.UGE: (5, True),
    LLVMPredicate.UGT: (6, True),
}


def compare_into_mask(ctx: X86ISel, compare: Operation) -> Value:
    """The mask register of a compare of vectors, a bit per lane:
    `vcmpps`/`vcmppd` or `vpcmp`/`vpcmpu` with the predicate as immediate.
    Every predicate is one instruction, as no lane of the mask is needed but
    its bit. It is made once, in the compare's block, which dominates every
    reader: a test of any lane in a loop and the search for the first lane
    after it share it, as LLVM's do (`X86ISel.mask_registers`)."""
    known = ctx.mask_registers.get(compare)
    if known is not None:
        return known
    mask = _compare_into_mask(ctx, isel_parent(ctx, compare), compare)
    ctx.mask_registers[compare] = mask
    return mask


def classify_into_mask(ctx: X86ISel, call: Operation) -> Value:
    """The mask register of VFPCLASSPS/PD, the `CLASSIFY` calls of
    `SIMD_INTRINSICS`, made once in the call's block as that of a compare is.
    A load of the source that only the call reads is the memory operand."""
    known = ctx.mask_registers.get(call)
    if known is not None:
        return known
    source, immediate = g.call_arguments(call)
    classes = g.int_constant(immediate)
    if classes is None:
        raise ValueError("vfpclass needs a constant immediate")
    op = SIMD_INTRINSICS[call.props(BuiltinCallProperties).callee_name].op
    block = isel_parent(ctx, call)
    match = _foldable_load(ctx, source, hoist_consumer=call)
    if match is not None:
        op = _CLASSIFY_MEMORY[op]
    operation = new_mi_operation(op, block, op.properties_type(src2=classes & 0xFF))
    if match is None:
        isel._isel_reg_op(ctx, operation, op.OP_src1, source)
    else:
        load, address = match
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_address_op(ctx, operation, op.OP_src1, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    mask = add_reg_res(operation, op.RES_dst)
    ctx.mask_registers[call] = mask
    return mask


_CLASSIFY_MEMORY = {
    intrinsic.op: getattr(ins, f"I_{intrinsic.op.name.rsplit('.', 1)[-1][:-2]}mi")
    for intrinsic in SIMD_INTRINSICS.values()
    if intrinsic.kind is SimdKind.CLASSIFY
}


def _classified(value: Value, lanes: int) -> Operation | None:
    """The `CLASSIFY` call whose mask register has the low `lanes` bits of the
    integer `value`, all that an instruction under the mask reads: `value` is
    the call's result, maybe in the wider register that scalar legalization
    gave it. An extension from fewer bits than the call has lanes clears
    some of them, such as the upper eight of `zext (trunc i16 %m to i8) to
    i16`, and is the call's mask only where the instruction does not read
    them."""
    cleared = lanes
    while g.matches(value, generic_ops.I_ZExt, generic_ops.I_Trunc):
        extends = g.matches(value, generic_ops.I_ZExt)
        (value,) = g.data_inputs(g.operation(value))
        if extends:
            typ = g.value_type(value)
            assert isinstance(typ, IntegerType)
            cleared = min(cleared, typ.bits)
    if not g.matches(value, generic_ops.I_BuiltinCall):
        return None
    call = g.operation(value)
    intrinsic = SIMD_INTRINSICS.get(call.props(BuiltinCallProperties).callee_name)
    if intrinsic is None or intrinsic.kind is not SimdKind.CLASSIFY:
        return None
    source = intrinsic.arguments[0]
    assert isinstance(source, VectorType)
    # VFPCLASS clears the bits above its lanes.
    return call if min(lanes, source.num_elements) <= cleared else None


def _evex_size(bits: int) -> str:
    """What the names of EVEX instructions have for the registers that hold
    vectors of `bits` bits."""
    return "Z128" if bits <= 128 else "Z256" if bits == 256 else "Z"


def _compare_into_mask(ctx: X86ISel, block: Block, compare: Operation) -> Value:
    a, b = g.data_inputs(compare)
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    width = element_bits(typ)
    predicate = compare.props(CompareProperties).pred
    tested = _tested_for_zero(ctx, compare)
    if tested is not None:
        a, b = tested
    # The second operand from memory where it is a load only this reads; the
    # first one so with the operands swapped.
    # A load of less than a register stays on its own.
    size = _evex_size(vector_bits(typ))
    whole = vector_bits(typ) >= 128
    match = (
        _foldable_load(ctx, b, hoist_consumer=compare, hoist_inputs=(a, b))
        if whole and a is not b
        else None
    )
    if (
        whole
        and match is None
        and a is not b
        and (
            match := _foldable_load(ctx, a, hoist_consumer=compare, hoist_inputs=(a, b))
        )
    ):
        a, b = b, a
        predicate = _SWAPPED_PREDICATES.get(predicate, predicate)
    form = "rr" if match is None else "rm"
    letter = {8: "B", 16: "W", 32: "D", 64: "Q"}[width]
    if tested is not None:
        test = "TESTNM" if predicate is LLVMPredicate.EQ else "TESTM"
        op = getattr(ins, f"I_VP{test}{letter}{size}{form}")
        properties = op.properties_type()
    elif compare.name is generic_ops.I_FCmp:
        op = getattr(ins, f"I_VCMPP{'S' if width == 32 else 'D'}{size}{form}i")
        properties = op.properties_type(cc=_EVEX_FLOAT_PREDICATES[predicate])
    else:
        code, unsigned = _EVEX_INTEGER_PREDICATES[predicate]
        op = getattr(ins, f"I_VPCMP{'U' if unsigned else ''}{letter}{size}{form}i")
        properties = op.properties_type(cc=code)
    operation = new_mi_operation(op, block, properties)
    if match is not None:
        load, address = match
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
        isel._isel_reg_op(ctx, operation, op.OP_src1, a)
        isel._isel_address_op(ctx, operation, op.OP_src2, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_dst)
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _tested_for_zero(ctx: X86ISel, compare: Operation) -> tuple[Value, Value] | None:
    """The two vectors whose common bits `compare` tests for zero in each
    lane, for `vptestnm` (equal) or `vptestm` (not equal), which take no
    register of zeros: the operands of an `and` that only the compare reads,
    otherwise the compared vector twice. That one stays with `vpcmp` where
    it is a load that folds. An `and` with a complement is made by `vpandn`
    and tested itself, as is a vector made of a scalar `and`."""
    if compare.name is not generic_ops.I_ICmp or compare.props(
        CompareProperties
    ).pred not in (LLVMPredicate.EQ, LLVMPredicate.NE):
        return None
    value, zero = g.data_inputs(compare)
    if not is_zero_vector(zero):
        return None
    source = value
    while len(source.uses) == 1 and g.matches(source, generic_ops.I_BitCast):
        source = g.input_value(source, 0)
    if (
        len(source.uses) == 1
        and isinstance(g.value_type(source), VectorType)
        and g.matches(source, generic_ops.I_And)
        and g.operation(source).block is compare.block
    ):
        a, b = g.data_inputs(g.operation(source))
        if complemented(a) is None and complemented(b) is None:
            return a, b
    if _foldable_load(ctx, value, hoist_consumer=compare) is not None:
        return None
    return value, value


# The predicate that holds of the operands swapped where one holds.
_SWAPPED_PREDICATES: dict[LLVMPredicate, LLVMPredicate] = {
    LLVMPredicate.OLT: LLVMPredicate.OGT,
    LLVMPredicate.OGT: LLVMPredicate.OLT,
    LLVMPredicate.OLE: LLVMPredicate.OGE,
    LLVMPredicate.OGE: LLVMPredicate.OLE,
    LLVMPredicate.ULT: LLVMPredicate.UGT,
    LLVMPredicate.UGT: LLVMPredicate.ULT,
    LLVMPredicate.ULE: LLVMPredicate.UGE,
    LLVMPredicate.UGE: LLVMPredicate.ULE,
    LLVMPredicate.SLT: LLVMPredicate.SGT,
    LLVMPredicate.SGT: LLVMPredicate.SLT,
    LLVMPredicate.SLE: LLVMPredicate.SGE,
    LLVMPredicate.SGE: LLVMPredicate.SLE,
}


_MASK_PACK = {
    (8, 128): ins.I_VPMOVB2MZ128kr,
    (8, 256): ins.I_VPMOVB2MZ256kr,
    (8, 512): ins.I_VPMOVB2MZkr,
    (16, 128): ins.I_VPMOVW2MZ128kr,
    (16, 256): ins.I_VPMOVW2MZ256kr,
    (16, 512): ins.I_VPMOVW2MZkr,
    (32, 128): ins.I_VPMOVD2MZ128kr,
    (32, 256): ins.I_VPMOVD2MZ256kr,
    (32, 512): ins.I_VPMOVD2MZkr,
    (64, 128): ins.I_VPMOVQ2MZ128kr,
    (64, 256): ins.I_VPMOVQ2MZ256kr,
    (64, 512): ins.I_VPMOVQ2MZkr,
}


_MASK_UNPACK = {
    (8, 128): ins.I_VPMOVM2BZ128rk,
    (8, 256): ins.I_VPMOVM2BZ256rk,
    (8, 512): ins.I_VPMOVM2BZrk,
    (16, 128): ins.I_VPMOVM2WZ128rk,
    (16, 256): ins.I_VPMOVM2WZ256rk,
    (16, 512): ins.I_VPMOVM2WZrk,
    (32, 128): ins.I_VPMOVM2DZ128rk,
    (32, 256): ins.I_VPMOVM2DZ256rk,
    (32, 512): ins.I_VPMOVM2DZrk,
    (64, 128): ins.I_VPMOVM2QZ128rk,
    (64, 256): ins.I_VPMOVM2QZ256rk,
    (64, 512): ins.I_VPMOVM2QZrk,
}


def mask_register(ctx: X86ISel, block: Block, value: Value) -> Value:
    """The mask register with the sign bit of each lane of the
    vector `value`: that of the compare whose mask `value` is, made in the
    mask register directly, a constant's bits through a general register
    (`kmov`), the integer's of lanes made of one (`MASK_LANES`, of the same
    or another lane width), else `vpmov*2m` of it."""
    source = value
    while (inner := cast_lanes(source)) is not None:
        source = inner
    lanes = source
    while (same := _same_mask_lanes(lanes)) is not None:
        lanes = same
    typ, source_type = g.value_type(value), g.value_type(source)
    assert isinstance(typ, VectorType) and isinstance(source_type, VectorType)
    size = vector_bits(typ)
    if (
        size >= 128
        and g.matches(lanes, generic_ops.I_BuiltinCall)
        and g.operation(lanes).props(BuiltinCallProperties).callee_name in MASK_LANES
    ):
        # The integer's bits are the mask register's; an instruction ignores
        # those above its vector's lanes.
        return _bits_into_mask(ctx, block, g.operation(lanes))
    if (bits := constant_mask_bits(value)) is not None:
        lanes = typ.num_elements
        move = {8: ins.I_KMOVBkr, 16: ins.I_KMOVWkr, 32: ins.I_KMOVDkr}.get(
            lanes, ins.I_KMOVQkr
        )
        load = ins.I_MOV64ri if lanes == 64 else ins.I_MOV32ri
        operation = new_mi_operation(load, ctx.entry, load.properties_type(src=bits))
        return isel._register_move(
            ctx, block, move, add_reg_res(operation, load.RES_dst)
        )
    if (
        size == 512
        and g.matches(source, generic_ops.I_SExt)
        and element_bits(source_type) == element_bits(typ)
    ):
        compare = g.data_inputs(g.operation(source))[0].owner
        if isinstance(compare, Operation) and compare.name in (
            generic_ops.I_ICmp,
            generic_ops.I_FCmp,
        ):
            return compare_into_mask(ctx, compare)
    if size == 64:
        # The masked move still names an XMM. Keep the unused upper lanes
        # inactive even when the vector register holding the input has
        # unspecified bits above its low qword.
        value = isel._register_move(ctx, block, ins.I_VMOVZPQILo2PQIrr, value)
    return isel._register_move(
        ctx, block, _MASK_PACK[element_bits(typ), max(128, size)], value
    )


def _same_mask_lanes(value: Value) -> Value | None:
    """The mask whose lanes `value`, a mask of integer lanes of all ones or
    zeros, has from lane 0 on, at another width or as the low lanes of it."""
    if g.matches(value, generic_ops.I_Trunc, generic_ops.I_SExt):
        source = g.data_inputs(g.operation(value))[0]
        typ = g.value_type(source)
        # The extension of a compare's `<N x i1>` is the mask itself.
        return (
            source
            if isinstance(typ, VectorType) and typ.element_type != typ_i1
            else None
        )
    if g.matches(value, generic_ops.I_ShuffleVector):
        order = g.vector_mask(value)
        source = g.data_inputs(g.operation(value))[0]
        typ = g.value_type(source)
        assert isinstance(typ, VectorType)
        if (
            order is not None
            and len(order) <= typ.num_elements
            and all(lane is None or lane == i for i, lane in enumerate(order))
        ):
            return source
    return None


def _mask_bits(ctx: X86ISel, block: Block, call: Operation) -> Value:
    """`MASK_BITS`: the mask register of the vector, `kmov` to a general
    register."""
    name = call.props(BuiltinCallProperties).callee_name
    (value,) = g.call_arguments(call)
    _width, bits = MASK_BITS[name]
    mask = mask_register(ctx, block, value)
    move = {8: ins.I_KMOVBrk, 16: ins.I_KMOVWrk, 64: ins.I_KMOVQrk}[bits]
    return isel._register_move(ctx, block, move, mask)


def _mask_lanes(ctx: X86ISel, block: Block, call: Operation) -> Value:
    """`MASK_LANES`: `kmov` of the integer into a mask register,
    `vpmovm2*` of that."""
    width, lanes = MASK_LANES[call.props(BuiltinCallProperties).callee_name]
    mask = _bits_into_mask(ctx, block, call)
    return isel._register_move(ctx, block, _MASK_UNPACK[width, width * lanes], mask)


def _bits_into_mask(ctx: X86ISel, block: Block, call: Operation) -> Value:
    """The mask register with the bits of the integer of `MASK_LANES` call
    `call`: `kmov` from a general register, which scalar legalization made
    32 bits wide for an integer of fewer."""
    _width, bits = MASK_LANES[call.props(BuiltinCallProperties).callee_name]
    (source,) = g.call_arguments(call)
    if (classified := _classified(source, bits)) is not None:
        return classify_into_mask(ctx, classified)
    move = {16: ins.I_KMOVWkr, 32: ins.I_KMOVDkr, 64: ins.I_KMOVQkr}.get(
        bits, ins.I_KMOVBkr
    )
    return isel._register_move(ctx, block, move, source)


def _pack_lane_order(block: Block, packed: Value) -> Value:
    """Restore sequential lanes after a half-local AVX2 narrowing pack."""
    permute = new_mi_operation(
        ins.I_VPERMQYri, block, ins.I_VPERMQYri.properties_type(src2=0xD8)
    )
    add_reg_op(permute, ins.I_VPERMQYri.OP_src1, packed)
    return add_reg_res(permute, ins.I_VPERMQYri.RES_dst)


def _signed_pack_source(instruction: Operation) -> Value | None:
    """The signed dwords that can replace this clamp/truncate with PACKSSDW."""
    if instruction.name is not generic_ops.I_Trunc:
        return None
    source = instruction.operands[0].value
    src, dst = g.value_type(source), g.value_type(instruction.results[0])
    if not (
        isinstance(src, VectorType)
        and isinstance(dst, VectorType)
        and src.element_type == IntegerType(32)
        and dst.element_type == IntegerType(16)
        and src.num_elements == dst.num_elements
    ):
        return None
    clamp = clamp_bounds(source)
    if clamp is None:
        return None
    raw, low, high = clamp
    if not -32768 <= low <= high <= 32767:
        return None
    # Tighter bounds remain observable, but prove that packing needs no
    # truncate/sign-extension shifts.
    return raw if (low, high) == (-32768, 32767) else source


def _packed_truncation(value: Value) -> tuple[Value, MIOperationName] | None:
    """The source of a truncation to half the lane width that a signed pack
    does exactly, and the pack: a clamp to the narrow range
    (`_signed_pack_source()`), or lanes whose sign fills more than their
    top half, qwords whose values fit in a word for `packssdw`. Two such
    truncations put together are one pack of both sources."""
    instruction = g.defining_op(value)
    if instruction is None or instruction.name is not generic_ops.I_Trunc:
        return None
    source = instruction.operands[0].value
    src, dst = g.value_type(source), g.value_type(instruction.results[0])
    if not (
        isinstance(src, VectorType)
        and isinstance(dst, VectorType)
        and isinstance(src.element_type, IntegerType)
        and isinstance(dst.element_type, IntegerType)
        and src.num_elements == dst.num_elements
        and element_bits(src) == 2 * element_bits(dst)
    ):
        return None
    width = element_bits(src)
    if width == 32:
        clamped = _signed_pack_source(instruction)
        if clamped is not None:
            return clamped, ins.I_PACKSSDWrr
    pack, needed = {
        64: (ins.I_PACKSSDWrr, 48),
        32: (ins.I_PACKSSDWrr, 16),
        16: (ins.I_PACKSSWBrr, 8),
    }.get(width, (None, 0))
    if pack is None or num_sign_bits(source) <= needed:
        return None
    return source, pack


def _unsigned_pack_source(ctx: X86ISel, instruction: Operation) -> Value | None:
    """The dwords that an unsigned pack truncates to words exactly: a
    `umin` with a bound that fits a word, whose lanes are words as signed
    dwords too, as LLVM packs a truncation after such a clamp
    (`detectUSatPattern()`). PACKUSDW needs SSE4.1."""
    if (
        instruction.name is not generic_ops.I_Trunc
        or X86Feature.FeatureSSE41 not in ctx.policy.features
    ):
        return None
    source = instruction.operands[0].value
    src, dst = g.value_type(source), g.value_type(instruction.results[0])
    if not (
        isinstance(src, VectorType)
        and isinstance(dst, VectorType)
        and src.element_type == IntegerType(32)
        and dst.element_type == IntegerType(16)
        and src.num_elements == dst.num_elements
    ):
        return None
    bound = unsigned_bound(source)
    return source if bound is not None and bound <= 0xFFFF else None


def _saturating_truncate(ctx: X86ISel, instruction: Operation) -> Value | None:
    """Use a pack for an i16 clamp and truncation: a signed one for an exact
    or tighter signed clamp, an unsigned one below a `umin` to a word."""
    pack = ins.I_PACKSSDWrr
    packed_source = _signed_pack_source(instruction)
    if packed_source is None:
        pack = ins.I_PACKUSDWrr
        packed_source = _unsigned_pack_source(ctx, instruction)
    if packed_source is None:
        return None
    src = g.value_type(instruction.operands[0].value)
    assert isinstance(src, VectorType)
    block = isel_parent(ctx, instruction)
    packed = _binary(ctx, block, pack, packed_source, packed_source)
    if vector_bits(src) != 256:
        return packed
    # PACK works separately in each 128-bit half: move the meaningful
    # qwords 0 and 2 together, then read the XMM low half without an extract.
    packed = _pack_lane_order(block, packed)
    copy = new_mi_operation(ins.I_VMOVAPSrr, block)
    add_reg_op(copy, ins.I_VMOVAPSrr.OP_src, packed)
    _low_half(copy, 0)
    return add_reg_res(copy, ins.I_VMOVAPSrr.RES_dst)


def _integer_cast(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    source = instruction.operands[0].value
    typ, source_type = (g.value_type(instruction.results[0]), g.value_type(source))
    assert isinstance(typ, VectorType) and isinstance(source_type, VectorType)
    if source_type.element_type == IntegerType(1):
        # A compare's mask, at the width of the compare's operands
        # (isel/vector_masks.py).
        compare = source.owner
        assert isinstance(compare, Operation)
        operand = g.value_type(compare.operands[0].value)
        assert isinstance(operand, VectorType)
        if element_bits(operand) != element_bits(typ):
            raise ValueError("A vector mask extends to its compare's lane width")
        return select_mask(ctx, compare)
    # An extension in the register takes the low lanes of a source with more
    # lanes; the instructions below extend the low lanes anyway.
    in_register = instruction.name in (I_ZExtInReg, I_SExtInReg)
    signed = instruction.name in (generic_ops.I_SExt, I_SExtInReg)
    if (
        not isinstance(typ.element_type, IntegerType)
        or not isinstance(source_type.element_type, IntegerType)
        or (
            typ.num_elements > source_type.num_elements
            if in_register
            else typ.num_elements != source_type.num_elements
        )
    ):
        raise ValueError("Unsupported X86 vector integer cast")
    width, target_width = element_bits(source_type), element_bits(typ)
    block = isel_parent(ctx, instruction)
    if vector_bits(source_type) == 512 and width > target_width:
        return _truncate_zmm(ctx, block, instruction, width, target_width)
    if instruction.name is generic_ops.I_Trunc:
        saturated = _saturating_truncate(ctx, instruction)
        if saturated is not None:
            return saturated
    if width > target_width and _truncates_natively(ctx, source_type, target_width):
        return _truncate_vlx(ctx, block, source, width, target_width)
    result: Value = source
    if width > target_width:
        top = _top_bits(instruction, width, target_width)
    if (
        width == 16
        and target_width == 8
        and top.sign <= 8
        and top.zero < 8
        and X86Feature.FeatureSSSE3 in ctx.policy.features
    ):
        return _truncate_words_to_bytes(ctx, block, source)
    if vector_bits(source_type) == 256 and width > target_width:
        # The first halving in each half of the YMM register, then the two
        # halves joined into one XMM register; the rest as for 128 bits.
        result = _halve_ymm(ctx, block, source, width, top)
        width //= 2
        top = top.halved(width)
        outer = ctx.ymm
        ctx.ymm = False
        try:
            return _truncate(ctx, block, result, width, target_width, top)
        finally:
            ctx.ymm = outer
    if width > target_width:
        return _truncate(ctx, block, result, width, target_width, top)
    if width < target_width and X86Feature.FeatureSSE41 in ctx.policy.features:
        # pmovsx/pmovzx extend the low lanes to any wider size at once.
        reg, mem = ins.PACKED_EXTEND_FORMS[signed, width, target_width]
        folded = (
            None
            if in_register
            else _extend_load(
                ctx,
                instruction,
                block,
                mem,
                width,
                target_width,
            )
        )
        if folded is not None:
            return folded
        if ctx.zmm and ctx.policy.widen_through_ymm and target_width >= 4 * width:
            # Into a YMM register first, then the 512-bit extension of that
            # (`widen_through_ymm`).
            half = target_width // 2
            outer = ctx.ymm, ctx.zmm
            ctx.ymm, ctx.zmm = True, False
            try:
                result = _unary(
                    ctx, block, ins.PACKED_EXTEND_FORMS[signed, width, half][0], result
                )
            finally:
                ctx.ymm, ctx.zmm = outer
            reg = ins.PACKED_EXTEND_FORMS[signed, half, target_width][0]
        return _unary(ctx, block, reg, result)
    while width < target_width:
        zero = _bits(ctx, 0)
        high = zero
        if signed:
            compare = {8: ins.I_PCMPGTBrr, 16: ins.I_PCMPGTWrr, 32: ins.I_PCMPGTDrr}
            high = _binary(ctx, block, compare[width], zero, result)
        unpack = {8: ins.I_PUNPCKLBWrr, 16: ins.I_PUNPCKLWDrr, 32: ins.I_PUNPCKLDQrr}
        result = _binary(ctx, block, unpack[width], result, high)
        width *= 2
    return result if g.is_selected(result, ctx.function) else Forward(result)


def _truncate_zmm(
    ctx: X86ISel,
    block: Block,
    instruction: Operation,
    width: int,
    target_width: int,
) -> Value:
    """A truncation of a 512-bit vector: one AVX-512 `vpmov*`, which keeps the
    low bits of each lane; a clamp of dwords to the signed word range,
    `vpmovsdw`, which saturates instead, as LLVM's `detectSSatPattern()`."""
    letter = {8: "B", 16: "W", 32: "D", 64: "Q"}
    source = instruction.operands[0].value
    clamped = _signed_pack_source(instruction)
    if clamped is not None and clamped is not source:
        return _unary(ctx, block, ins.I_VPMOVSDWZrr, clamped)
    op = getattr(ins, f"I_VPMOV{letter[width]}{letter[target_width]}Zrr")
    return _unary(ctx, block, op, source)


def _extend_load(
    ctx: X86ISel,
    instruction: Operation,
    block: Block,
    op: MIOperationName,
    width: int,
    target_width: int,
) -> Value | None:
    """`pmovsx`/`pmovzx` reading the lanes it extends from memory, where they
    are a load only it reads, as LLVM folds them. The memory operand is as
    wide as the lanes of the whole register, without an alignment
    requirement: a load of fewer, as of a `<2 x i16>` that `pmovzxwd`
    extends into an XMM register (eight bytes), stays a load of its own, as
    the instruction would read past it."""
    (source,) = g.data_inputs(instruction)
    result_type = g.value_type(instruction.results[0])
    source_type = g.value_type(source)
    assert isinstance(result_type, VectorType) and isinstance(source_type, VectorType)
    register_bits = max(128, vector_bits(result_type))
    if source_type.num_elements * width < register_bits // target_width * width:
        return None
    match = isel._match_load_address_operand(ctx, source, hoist_consumer=instruction)
    if match is None:
        return None
    load, address = match
    op = vector_form(ctx, op)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    isel._isel_address_op(ctx, operation, op.OP_src, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


@dataclass(slots=True, frozen=True)
class _TopBits:
    """What the top of each lane of a truncated vector holds: copies of the
    sign bit (at least 1) and zeros (perhaps none), which let a signed or
    an unsigned pack truncate without shifting first."""

    sign: int
    zero: int

    def halved(self, width: int) -> _TopBits:
        """The same of the lanes of `width` bits that keep the low halves."""
        return _TopBits(max(self.sign - width, 1), max(self.zero - width, 0))


def _truncates_natively(
    ctx: X86ISel, source_type: VectorType, target_width: int
) -> bool:
    """Whether AVX-512VL truncates the lanes of an XMM or YMM `source_type`
    to `target_width` bits in one `vpmov*`, as LLVM's `LowerTRUNCATE()`
    does with VLX: words only with BWI, and not the qwords of an XMM
    register to dwords, which one shuffle keeps."""
    features = ctx.policy.features
    width = element_bits(source_type)
    if (
        X86Feature.FeatureAVX512 not in features
        or X86Feature.FeatureVLX not in features
        or (width == 16 and X86Feature.FeatureBWI not in features)
    ):
        return False
    return vector_bits(source_type) == 256 or (width, target_width) != (64, 32)


def _truncate_vlx(
    ctx: X86ISel, block: Block, source: Value, width: int, target_width: int
) -> Value:
    """A truncation by one AVX-512VL `vpmov*` (`_truncates_natively()`),
    which keeps the low bits of each lane and zeroes the rest of the XMM
    register, of a YMM source as its 256-bit form."""
    letter = {8: "B", 16: "W", 32: "D", 64: "Q"}
    op = getattr(ins, f"I_VPMOV{letter[width]}{letter[target_width]}Z128rr")
    return _unary(ctx, block, op, source)


def _truncate_words_to_bytes(ctx: X86ISel, block: Block, source: Value) -> Value:
    """Keep each word's low byte without rounding or saturation."""
    native = X86Feature.FeatureAVX512 | X86Feature.FeatureBWI | X86Feature.FeatureVLX
    if native in ctx.policy.features:
        return _unary(ctx, block, ins.I_VPMOVWBZ128rr, source)
    # PSHUFB picks the low bytes in each 128-bit half. The high eight
    # output bytes of each half are zero, and only the low ones are used.
    pattern = sum((2 * i if i < 8 else 0x80) << (8 * i) for i in range(16))
    shuffled = _binary(ctx, block, ins.I_PSHUFBrr, source, _bits(ctx, pattern))
    if ctx.ymm:
        return _fold_halves(ctx, block, ins.I_PUNPCKLQDQrr, shuffled)
    return shuffled


def _top_bits(truncation: Operation, width: int, target_width: int) -> _TopBits:
    """The `_TopBits` of what `truncation` truncates from `width` to
    `target_width` bits: what is known of its bits, and under `nuw` zeros
    down to the target width, the lanes being poison otherwise."""
    source = truncation.operands[0].value
    known = known_bits(source)
    zero = 0 if known is None else width - known.count_max_active_bits()
    if (
        truncation.name is generic_ops.I_Trunc
        and truncation.props(generic_ops.CastProperties).flags & FLAG_NUW
    ):
        zero = max(zero, width - target_width)
    return _TopBits(max(num_sign_bits(source), zero, 1), zero)


def _halve_lanes(
    ctx: X86ISel,
    block: Block,
    value: Value,
    width: int,
    top: _TopBits,
    joined: bool,
) -> tuple[Value, MIOperationName]:
    """The first step of truncating `width`-bit lanes to half the width in
    place, and the instruction that takes the new lanes of two registers
    into one: qwords move their low dwords down (`pshufd`), and wider lanes
    keep their low half as a signed number, which a signed saturating pack
    then keeps intact. Lanes with more than half their bits copies of the
    sign (`sign_bits`), such as compare masks, are such a number already
    and pack as they are; so do qwords whose value fits in a word, when
    the halves of a YMM register are `joined`, since `packssdw` of their
    dwords then leaves the low dword (LLVM's truncateVectorWithPACKSS).
    Lanes whose top half is zero are an unsigned number of the narrow width
    and pack unsigned (`packuswb`, SSE4.1's `packusdw`), as LLVM's
    truncateVectorWithPACKUS: the last step of a `trunc nuw` to bytes, or of
    dwords shifted right by 24."""
    if width == 64:
        if joined and top.sign > 48:
            return value, ins.I_PACKSSDWrr
        return _unary(ctx, block, ins.I_PSHUFDri, value, 0x88), ins.I_PUNPCKLQDQrr
    shift, sign, pack = (
        (ins.I_PSLLDri, ins.I_PSRADri, ins.I_PACKSSDWrr)
        if width == 32
        else (ins.I_PSLLWri, ins.I_PSRAWri, ins.I_PACKSSWBrr)
    )
    if top.sign > width // 2:
        return value, pack
    if top.zero >= width // 2 and (
        width == 16 or X86Feature.FeatureSSE41 in ctx.policy.features
    ):
        return value, ins.I_PACKUSWBrr if width == 16 else ins.I_PACKUSDWrr
    value = _unary(ctx, block, shift, value, width // 2)
    return _unary(ctx, block, sign, value, width // 2), pack


def _halve_ymm(
    ctx: X86ISel, block: Block, value: Value, width: int, top: _TopBits
) -> Value:
    """Lanes of half the width from a YMM register into an XMM one: halved
    in each half, then the halves joined (`_fold_halves()`)."""
    halved, join = _halve_lanes(ctx, block, value, width, top, True)
    return _fold_halves(ctx, block, join, halved)


def _truncate(
    ctx: X86ISel,
    block: Block,
    value: Value,
    width: int,
    target_width: int,
    top: _TopBits,
) -> Value | Forward:
    result = value
    while width > target_width:
        halved, join = _halve_lanes(ctx, block, result, width, top, False)
        result = halved if width == 64 else _binary(ctx, block, join, halved, halved)
        width //= 2
        top = top.halved(width)
    return result if g.is_selected(result, ctx.function) else Forward(result)


def _byte_multiply(ctx: X86ISel, block: Block, a: Value, b: Value) -> Value:
    """Bytes multiply as words, as LLVM does: each half widened (the high
    bytes, garbage or not, only reach the high byte of a product), pmullw,
    the low bytes kept and packed back."""
    low_byte = _bits(ctx, sum(0xFF << (16 * i) for i in range(8)))
    halves = []
    for unpack in (ins.I_PUNPCKLBWrr, ins.I_PUNPCKHBWrr):
        x = _binary(ctx, block, unpack, a, a)
        y = _binary(ctx, block, unpack, b, b)
        product = _binary(ctx, block, ins.I_PMULLWrr, x, y)
        halves.append(_binary(ctx, block, ins.I_ANDPSrr, product, low_byte))
    return _binary(ctx, block, ins.I_PACKUSWBrr, halves[0], halves[1])


def _multiply_dwords(ctx: X86ISel, block: Block, a: Value, b: Value) -> Value:
    if X86Feature.FeatureSSE41 in ctx.policy.features:
        return _binary(ctx, block, ins.I_PMULLDrr, a, b)
    even = _binary(ctx, block, ins.I_PMULUDQrr, a, b)
    odd = _binary(
        ctx,
        block,
        ins.I_PMULUDQrr,
        _shift(ctx, block, a, 4),
        _shift(ctx, block, b, 4),
    )
    # Keep the low half of each product, then interleave even and odd lanes.
    even = _unary(ctx, block, ins.I_PSHUFDri, even, 0x88)
    odd = _unary(ctx, block, ins.I_PSHUFDri, odd, 0x88)
    return _binary(ctx, block, ins.I_PUNPCKLDQrr, even, odd)


def _splat_lane(value: Value) -> int | None:
    """The integer every lane of a constant vector holds."""
    constant = g.payload(value) if g.matches(value, generic_ops.I_Constant) else None
    if not isinstance(constant, ConstantVector):
        return None
    lanes = {
        lane.value if isinstance(lane, ConstantInt) else None
        for lane in constant.operands
    }
    return lanes.pop() if len(lanes) == 1 and None not in lanes else None


def _word_factors(ctx: X86ISel, a: Value, b: Value) -> bool:
    """Whether a dword product of `a` and `b` is one `pmaddwd`, as LLVM's
    `combineMulToPMADDWD()` decides: both factors are signed words, and
    the high word and its next bit of one of them are zero, so that its
    high word's product adds nothing and its low word is the factor
    itself. Not on CPUs where `pmaddwd` is slow, nor in ZMM registers
    without BWI."""
    features = ctx.policy.features
    if X86Feature.TuningSlowPMADDWD in features or (
        ctx.zmm and X86Feature.FeatureBWI not in features
    ):
        return False
    if num_sign_bits(a) <= 16 or num_sign_bits(b) <= 16:
        return False
    for factor in (a, b):
        known = known_bits(factor)
        if known is not None and known.count_max_active_bits() <= 15:
            return True
    return False


def _word_product_sum(ctx: X86ISel, value: Operation) -> Value | None:
    """A dword `add` of a `pmaddwd` product (`_word_factors()`) that only
    it reads, in its block, and another term: one `vpdpwssd` of AVX-512
    VNNI (with VL for XMM and YMM) or AVX-VNNI, which adds the product to
    the term in its tied destination, as LLVM's patterns of
    `X86vpmaddwd_su` take it. Only on CPUs tuned `fast-dpwssd`: on others
    LLVM's machine combiner splits it again where the latency of its tied
    accumulator lengthens a chain, which selection cannot see."""
    features = ctx.policy.features
    if X86Feature.TuningFastDPWSSD not in features:
        return None
    if X86Feature.FeatureVNNI in features and (
        ctx.zmm or X86Feature.FeatureVLX in features
    ):
        op = ins.I_VPDPWSSDZ128rr
    elif X86Feature.FeatureAVXVNNI in features and not ctx.zmm:
        op = ins.I_VPDPWSSDrr
    else:
        return None
    terms = g.data_inputs(value)
    for product, other in (terms, terms[::-1]):
        multiply = product.owner
        if (
            not isinstance(multiply, Operation)
            or multiply.name is not generic_ops.I_Mul
            or len(product.uses) != 1
            or multiply.block is not value.block
        ):
            continue
        a, b = g.data_inputs(multiply)
        if not _word_factors(ctx, a, b):
            continue
        op = vector_form(ctx, op)
        operation = new_mi_operation(op, isel_parent(ctx, value))
        for spec, operand in zip(
            (op.OP_src1, op.OP_src2, op.OP_src3), (other, a, b), strict=True
        ):
            isel._isel_reg_op(ctx, operation, spec, operand)
        return add_reg_res(operation, op.RES_dst)
    return None


def _splat_factor(value: Value) -> int | None:
    """The signed integer in every lane of a constant factor that is not
    undefined, which a widened short vector has; None if they differ."""
    constant = g.payload(value) if g.matches(value, generic_ops.I_Constant) else None
    if not isinstance(constant, ConstantVector):
        return None
    lanes = [x for x in constant.operands if not isinstance(x, UndefValue)]
    if not lanes or not all(isinstance(lane, ConstantInt) for lane in lanes):
        return None
    values = {lane.value for lane in lanes if isinstance(lane, ConstantInt)}
    return values.pop() if len(values) == 1 else None


def _multiply_by_shifts(
    ctx: X86ISel, block: Block, x: Value, factor: int
) -> Value | None:
    """The dword product `x * factor` for a factor `2^a +- 1` or its
    negation as a shift and an add or subtract: two cycles where `pmulld`
    takes three on Zen 5 and ten on Intel's cores. `2^a +- 2^b` takes a
    second shift, worth it on CPUs tuned for slow `pmulld` or with two
    vector shifts per cycle (`TuningFastImmVectorShift`), and in place of
    the sequence SSE2 needs. Both are where LLVM does it; it negates
    `x * 3` for a factor of -3, though, and here that is `x - (x << 2)`."""
    if factor < 0:
        # x * -(2^a - 2^b) is the same difference the other way around.
        low = -factor & factor
        if not is_power_of_two(low - factor):
            return None
        a, b, plus = (low - factor).bit_length() - 1, low.bit_length() - 1, False
    else:
        shifts = _two_shifts(factor) if factor else None
        if shifts is None:
            return None
        a, b, plus = shifts
    features = ctx.policy.features
    if a >= 32:
        return None
    if (
        b
        and X86Feature.FeatureSSE41 in features
        and X86Feature.TuningSlowPMULLD not in features
        and X86Feature.TuningFastImmVectorShift not in features
    ):
        return None
    high, low = (_shift_left_dwords(ctx, block, x, count) for count in (a, b))
    if plus:
        return _binary(ctx, block, ins.I_PADDDrr, high, low)
    if factor < 0:
        high, low = low, high
    return _binary(ctx, block, ins.I_PSUBDrr, high, low)


def _shift_left_dwords(ctx: X86ISel, block: Block, x: Value, count: int) -> Value:
    if count == 0:
        return x
    if count == 1:
        # An add runs on more ports than a shift.
        return _binary(ctx, block, ins.I_PADDDrr, x, x)
    return _unary(ctx, block, ins.I_PSLLDri, x, count)


def _multiply(ctx: X86ISel, instruction: Operation) -> Value:
    block = isel_parent(ctx, instruction)
    a, b = g.data_inputs(instruction)
    typ = g.value_type(instruction.results[0])
    assert isinstance(typ, VectorType)
    if element_bits(typ) == 8:
        return _byte_multiply(ctx, block, a, b)
    if element_bits(typ) == 32:
        if _word_factors(ctx, a, b):
            folded = _fold_load(ctx, instruction, ins.I_PMADDWDrr)
            if folded is not None:
                return folded
            return _binary(ctx, block, ins.I_PMADDWDrr, a, b)
        for x, constant in ((a, b), (b, a)):
            factor = _splat_factor(constant)
            if factor is not None:
                product = _multiply_by_shifts(ctx, block, x, factor)
                if product is not None:
                    return product
        if X86Feature.FeatureSSE41 in ctx.policy.features:
            folded = _fold_load(ctx, instruction, ins.I_PMULLDrr)
            if folded is not None:
                return folded
        return _multiply_dwords(ctx, block, a, b)
    assert element_bits(typ) == 64
    factor = _splat_lane(a)
    if factor is not None:
        a, b = b, a
    else:
        factor = _splat_lane(b)
    if factor is not None and factor & ((1 << 64) - 1):
        factor &= (1 << 64) - 1
        if factor & (factor - 1) == 0:
            # A GEP's stride: a shift.
            return _unary(ctx, block, ins.I_PSLLQri, a, factor.bit_length() - 1)
    narrowed = qword_product_opcode(a, b, ctx.policy.features)
    if narrowed is not None:
        return _binary(ctx, block, narrowed, a, b)
    features = ctx.policy.features
    if (
        X86Feature.FeatureDQI in features
        and (ctx.zmm or X86Feature.FeatureVLX in features)
        and X86Feature.FeatureAVX512 in features
    ):
        # AVX-512DQ's VPMULLQ, which LLVM selects wherever it has it.
        folded = _fold_load(ctx, instruction, ins.I_VPMULLQZ128rr)
        if folded is not None:
            return folded
        return _binary(ctx, block, ins.I_VPMULLQZ128rr, a, b)
    if factor is not None and 0 < factor < 1 << 32:
        # No high half: the low product and one cross product, as LLVM
        # multiplies by such a constant.
        even = _binary(ctx, block, ins.I_PMULUDQrr, a, b)
        high_a = _unary(ctx, block, ins.I_PSRLQri, a, 32)
        cross = _binary(ctx, block, ins.I_PMULUDQrr, high_a, b)
        cross = _unary(ctx, block, ins.I_PSLLQri, cross, 32)
        return _binary(ctx, block, ins.I_PADDQrr, even, cross)
    # (a0 + a1*2^32)(b0 + b1*2^32) modulo 2^64 needs the low product plus
    # both cross products; the high-high term disappears.
    even = _binary(ctx, block, ins.I_PMULUDQrr, a, b)
    high_a = _unary(ctx, block, ins.I_PSRLQri, a, 32)
    high_b = _unary(ctx, block, ins.I_PSRLQri, b, 32)
    ab = _binary(ctx, block, ins.I_PMULUDQrr, a, high_b)
    ba = _binary(ctx, block, ins.I_PMULUDQrr, high_a, b)
    cross = _binary(ctx, block, ins.I_PADDQrr, ab, ba)
    cross = _unary(ctx, block, ins.I_PSLLQri, cross, 32)
    return _binary(ctx, block, ins.I_PADDQrr, even, cross)


def _packed_shift(ctx: X86ISel, instruction: Operation) -> Value:
    typ = g.value_type(instruction.results[0])
    assert isinstance(typ, VectorType)
    width = element_bits(typ)
    source, counts = g.data_inputs(instruction)
    constant = g.payload(counts)
    if isinstance(constant, ConstantAggregateZero):
        count = 0
    elif isinstance(constant, ConstantVector) and all(
        isinstance(lane, ConstantInt) for lane in constant.operands
    ):
        amounts = {
            lane_index(lane)
            for lane in constant.operands
            if isinstance(lane, ConstantInt)
        }
        if len(amounts) != 1:
            return _lane_shift(ctx, instruction, source, constant, width)
        count = amounts.pop()
    else:
        return _variable_shift(ctx, instruction, source, counts, width)
    ops: dict[OperationName, dict[int, MIOperationName]] = {
        generic_ops.I_Shl: {16: ins.I_PSLLWri, 32: ins.I_PSLLDri, 64: ins.I_PSLLQri},
        generic_ops.I_LShr: {16: ins.I_PSRLWri, 32: ins.I_PSRLDri, 64: ins.I_PSRLQri},
        generic_ops.I_AShr: {16: ins.I_PSRAWri, 32: ins.I_PSRADri},
    }
    block = isel_parent(ctx, instruction)
    if width == 8:
        return _byte_shift(ctx, block, instruction.name, source, min(count, 8))
    if width == 64 and instruction.name is generic_ops.I_AShr:
        count = min(count, 63)
        features = ctx.policy.features
        if X86Feature.FeatureAVX512 in features and (
            ctx.zmm or X86Feature.FeatureVLX in features
        ):
            return _unary(ctx, block, ins.I_VPSRAQZ128ri, source, count)
        if count == 63:
            # The sign in every bit: that of the high dwords, as LLVM has it.
            high = _unary(ctx, block, ins.I_PSHUFDri, source, 0xF5)
            return _unary(ctx, block, ins.I_PSRADri, high, 31)
        # No psraq: shift logically, then move the sign down with
        # (x ^ m) - m, m the shifted sign bit.
        logical = _unary(ctx, block, ins.I_PSRLQri, source, count)
        sign = _bits(ctx, sum((1 << (63 - count)) << (64 * i) for i in range(2)))
        flipped = _binary(ctx, block, ins.I_XORPSrr, logical, sign)
        return _binary(ctx, block, ins.I_PSUBQrr, flipped, sign)
    op = ops[instruction.name].get(width)
    if op is None:
        raise ValueError("Unsupported X86 packed shift lane width")
    # An oversized LLVM shift is poison; any concrete result is permissible.
    return _unary(ctx, block, op, source, min(count, width))


def _variable_shift(
    ctx: X86ISel, instruction: Operation, source: Value, counts: Value, width: int
) -> Value:
    """Keep shared counts in an XMM low qword, independent counts in lanes.

    MOVD clears the high count bits. A word scalar needs a zero extension
    first: otherwise its undefined GPR bits could change an in-range shift.
    """
    block = isel_parent(ctx, instruction)
    scalar = scalar_splat(counts)
    uniform = uniform_shift_opcode(
        instruction.name, width, ctx.policy.features, zmm=ctx.zmm
    )
    if scalar is not None and uniform is not None:
        if width == 16:
            scalar = isel._register_move(ctx, block, ins.I_MOVZX32rr16, scalar)
        move = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
        count = isel._register_move(ctx, block, move, scalar)
        return _binary(ctx, block, uniform, source, count)
    variable = variable_shift_opcode(
        instruction.name, width, ctx.policy.features, zmm=ctx.zmm
    )
    assert variable is not None, "unsupported variable shift escaped legalization"
    folded = _fold_load(ctx, instruction, variable)
    return (
        folded if folded is not None else _binary(ctx, block, variable, source, counts)
    )


def _lane_shift(
    ctx: X86ISel,
    instruction: Operation,
    source: Value,
    counts: ConstantVector,
    width: int,
) -> Value:
    """Shifts by a constant count per lane: AVX2's vpsllv/vpsrlv/vpsrav with
    the counts as a vector; without it two qword lanes shift each by its
    count and shufpd takes one lane from each."""
    block = isel_parent(ctx, instruction)
    amounts = [
        min(lane_index(lane), width)
        for lane in counts.operands
        if isinstance(lane, ConstantInt)
    ]
    variable = variable_shift_opcode(
        instruction.name, width, ctx.policy.features, zmm=ctx.zmm
    )
    if variable is not None:
        vector = _lane_bits(ctx, sum(a << (width * i) for i, a in enumerate(amounts)))
        return _binary(ctx, block, variable, source, vector)
    if (
        width == 16
        and (multiply := word_shift_multiply(instruction.name, ctx.policy.features))
        is not None
    ):
        return _multiply_word_shift(ctx, block, multiply, source, amounts)
    assert width == 64 and instruction.name is not generic_ops.I_AShr
    op = ins.I_PSLLQri if instruction.name is generic_ops.I_Shl else ins.I_PSRLQri
    low = _unary(ctx, block, op, source, amounts[0])
    high = _unary(ctx, block, op, source, amounts[1] if len(amounts) > 1 else 0)
    return _binary(ctx, block, ins.I_SHUFPDrri, low, high, 2)


def _multiply_word_shift(
    ctx: X86ISel,
    block: Block,
    multiply: MIOperationName,
    source: Value,
    amounts: list[int],
) -> Value:
    """Word shifts by constants: the low or high half of a power-of-two
    product. A logical right shift by zero takes the original lane."""
    left = multiply is ins.I_PMULLWrr
    factors = [
        (1 << (amount if left else 16 - amount)) & 0xFFFF if amount < 16 else 0
        for amount in amounts
    ]
    vector = _lane_bits(ctx, sum(f << (16 * i) for i, f in enumerate(factors)))
    product = _binary(ctx, block, multiply, source, vector)
    if left:
        return product
    zeros = sum(1 << i for i, amount in enumerate(amounts) if amount == 0)
    if not zeros:
        return product
    if X86Feature.FeatureSSE41 in ctx.policy.features and (
        not ctx.ymm or (zeros >> 8) == (zeros & 0xFF)
    ):
        return _binary(ctx, block, ins.I_PBLENDWrri, product, source, zeros & 0xFF)
    mask = _lane_bits(
        ctx, sum(0xFFFF << (16 * i) for i, a in enumerate(amounts) if not a)
    )
    op = vector_form(ctx, ins.I_VPBLENDVBrrr)
    operation = new_mi_operation(op, block)
    for spec, operand in (
        (op.OP_src1, product),
        (op.OP_src2, source),
        (op.OP_src3, mask),
    ):
        _reg_op(ctx, operation, spec, operand)
    return add_reg_res(operation, op.RES_dst)


def _byte_shift(
    ctx: X86ISel,
    block: Block,
    name: OperationName,
    source: Value,
    count: int,
) -> Value:
    """A shift of byte lanes, which SSE2 lacks, as LLVM does it: a shift of
    words with the bits that crossed into a byte masked off; an arithmetic
    one shifts logically and moves the sign down with `(x ^ m) - m`, m the
    shifted sign bit."""
    if count >= 8:
        return _bits(ctx, 0)
    if count == 0:
        return (
            source
            if g.is_selected(source, ctx.function)
            else _unary(ctx, block, ins.I_PSRLWri, source, 0)
        )
    lanes = 16

    def splat(byte: int) -> Value:
        return _bits(ctx, sum(byte << (8 * i) for i in range(lanes)))

    if name is generic_ops.I_Shl:
        shifted = _unary(ctx, block, ins.I_PSLLWri, source, count)
        return _binary(
            ctx, block, ins.I_ANDPSrr, shifted, splat((0xFF << count) & 0xFF)
        )
    shifted = _unary(ctx, block, ins.I_PSRLWri, source, count)
    logical = _binary(ctx, block, ins.I_ANDPSrr, shifted, splat(0xFF >> count))
    if name is generic_ops.I_LShr:
        return logical
    sign = splat(0x80 >> count)
    flipped = _binary(ctx, block, ins.I_XORPSrr, logical, sign)
    return _binary(ctx, block, ins.I_PSUBBrr, flipped, sign)


def _integer_reduce(ctx: X86ISel, call: Operation, name: str) -> Value:
    if (
        len(g.call_arguments(call)) != 1
        or g.call_properties(call).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid vector reduction: {name}")
    source = g.call_arguments(call)[0]
    typ = g.value_type(source)
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        raise ValueError(f"Invalid vector reduction: {name}")
    vector_bits(typ)
    width = element_bits(typ)
    base = name.removeprefix("llvm.vector.reduce.").removesuffix(
        f".v{typ.num_elements}i{width}"
    )
    if (
        g.call_properties(call).function_type.return_type != typ.element_type
        or name != f"llvm.vector.reduce.{base}.v{typ.num_elements}i{width}"
    ):
        raise ValueError(f"Invalid vector reduction: {name}")
    op = {
        "add": {
            8: ins.I_PADDBrr,
            16: ins.I_PADDWrr,
            32: ins.I_PADDDrr,
            64: ins.I_PADDQrr,
        }[width],
        "xor": ins.I_XORPSrr,
        "and": ins.I_ANDPSrr,
        "or": ins.I_ORPSrr,
    }[base]
    block = isel_parent(ctx, call)
    result: Value = source
    lanes = typ.num_elements
    if vector_bits(typ) == 512:
        # The upper 256 bits onto the lower ones, then as for 256 bits.
        high = _extract_zmm_half(ctx, block, source, True)
        low = _extract_zmm_half(ctx, block, source, False)
        ctx.zmm, ctx.ymm = False, True
        result = _binary(ctx, block, op, low, high)
        lanes //= 2
        result = _fold_halves(ctx, block, op, result)
        lanes //= 2
    elif vector_bits(typ) == 256:
        # The upper half onto the lower one, which a 128-bit instruction
        # reads as the XMM register inside (`_low_half()`); the rest works
        # on 128 bits.
        result = _fold_halves(ctx, block, op, source)
        lanes //= 2
    outer = ctx.ymm
    ctx.ymm = False
    try:
        while lanes > 1:
            lanes //= 2
            result = _binary(
                ctx, block, op, result, _shift(ctx, block, result, lanes * width // 8)
            )
        move = ins.I_MOVPQIto64rr if width == 64 else ins.I_MOVPDI2DIrr
        return isel._register_move(ctx, block, move, result)
    finally:
        ctx.ymm = outer


def _low_half(operation: Operation, index: int) -> None:
    """Let operand `index` of a 128-bit instruction read the low half of a
    256-bit value: the XMM register inside its YMM register, as a 32-bit
    instruction reads a 64-bit register."""
    constraint = operand_constraints(operation)[index]
    assert isinstance(constraint, RegisterClassOperand)
    constraint.register_class = CLS_VR256
    constraint.subregister_index = X86SubReg.sub_xmm


def _fold_halves(
    ctx: X86ISel, block: Block, op: MIOperationName, value: Value
) -> Value:
    """`op` of the two 128-bit halves of the 256-bit `value`: the upper one
    by `vextracti128`, the lower one read in place."""
    high = _extract_half(ctx, block, value, True)
    combine = new_mi_operation(op, block)
    if g.is_selected(value, ctx.function):
        add_reg_op(combine, op.OP_src1, value)
    else:
        isel._isel_reg_op(ctx, combine, op.OP_src1, value)
    _low_half(combine, 0)
    add_reg_op(combine, op.OP_src2, high)
    return add_reg_res(combine, op.RES_dst)


# Per register lane width: add, subtract, logical and arithmetic right
# shift, left shift, low multiply.
_LANE_OPS = {
    16: (
        ins.I_PADDWrr,
        ins.I_PSUBWrr,
        ins.I_PSRLWri,
        ins.I_PSRAWri,
        ins.I_PSLLWri,
    ),
    32: (
        ins.I_PADDDrr,
        ins.I_PSUBDrr,
        ins.I_PSRLDri,
        ins.I_PSRADri,
        ins.I_PSLLDri,
    ),
    64: (
        ins.I_PADDQrr,
        ins.I_PSUBQrr,
        ins.I_PSRLQri,
        ins.I_VPSRAQZ128ri,
        ins.I_PSLLQri,
    ),
}


def _splat(ctx: X86ISel, value: int, lane: int) -> Value:
    mask = (1 << lane) - 1
    return _bits(ctx, sum((value & mask) << (lane * i) for i in range(128 // lane)))


def _multiply_high_dwords(
    ctx: X86ISel, block: Block, x: Value, magic: int, *, signed: bool
) -> Value:
    """The high halves of `x * magic` in dword lanes: `pmuludq` (`pmuldq`)
    of the even lanes and of the odd ones moved down, the high dwords of the
    products put back together. Without SSE4.1 a signed high half is the
    unsigned one corrected for negative factors:
    `mulhs(x, m) = mulhu(x, m) - (x < 0 ? m : 0) - (m < 0 ? x : 0)`. ZMM
    registers have no `pblendw`: one `vpermt2d` takes the high dwords of
    both products, as llc's."""
    sse41 = X86Feature.FeatureSSE41 in ctx.policy.features
    factor = _splat(ctx, magic, 32)
    op = ins.I_PMULDQrr if signed and sse41 else ins.I_PMULUDQrr
    even = _binary(ctx, block, op, x, factor)
    odd = _binary(ctx, block, op, _unary(ctx, block, ins.I_PSHUFDri, x, 0xF5), factor)
    if ctx.zmm:
        # Lane 2i from the even products' dword 2i + 1, lane 2i + 1 from
        # the odd ones' (indices from 16 name the second table).
        indices = sum((k | 1 | (16 if k & 1 else 0)) << (32 * k) for k in range(16))
        permute = new_mi_operation(ins.I_VPERMT2DZrr, block)
        add_reg_op(permute, ins.I_VPERMT2DZrr.OP_src1, even)
        add_reg_op(permute, ins.I_VPERMT2DZrr.OP_src2, constant_bits(ctx, indices, 512))
        add_reg_op(permute, ins.I_VPERMT2DZrr.OP_src3, odd)
        high = add_reg_res(permute, ins.I_VPERMT2DZrr.RES_dst)
    elif sse41:
        even = _unary(ctx, block, ins.I_PSRLQri, even, 32)
        high = _binary(ctx, block, ins.I_PBLENDWrri, even, odd, 0xCC)
    else:
        even = _unary(ctx, block, ins.I_PSHUFDri, even, 0xDD)
        odd = _unary(ctx, block, ins.I_PSHUFDri, odd, 0xDD)
        high = _binary(ctx, block, ins.I_PUNPCKLDQrr, even, odd)
    if signed and not sse41:
        negative = _unary(ctx, block, ins.I_PSRADri, x, 31)
        correction = _binary(ctx, block, ins.I_ANDPSrr, negative, factor)
        high = _binary(ctx, block, ins.I_PSUBDrr, high, correction)
        if magic < 0:
            high = _binary(ctx, block, ins.I_PSUBDrr, high, x)
    return high


def _multiply_high_qwords(ctx: X86ISel, block: Block, x: Value, magic: int) -> Value:
    """The high half of each unsigned product, from four dword products.

    PMULUDQ multiplies the low dwords of each qword. After adding the low
    product's carry to the first cross product, split that result before
    adding the other cross product so no partial sum loses a carry.
    """
    low_mask = (1 << 32) - 1
    lo = _splat(ctx, magic & low_mask, 64)
    hi = _splat(ctx, magic >> 32, 64)
    xhi = _unary(ctx, block, ins.I_PSRLQri, x, 32)
    low = _binary(ctx, block, ins.I_PMULUDQrr, x, lo)
    high = _binary(ctx, block, ins.I_PMULUDQrr, xhi, hi)
    cross_left = _binary(ctx, block, ins.I_PMULUDQrr, xhi, lo)
    cross_right = _binary(ctx, block, ins.I_PMULUDQrr, x, hi)
    carry = _unary(ctx, block, ins.I_PSRLQri, low, 32)
    cross_left = _binary(ctx, block, ins.I_PADDQrr, cross_left, carry)
    left_high = _unary(ctx, block, ins.I_PSRLQri, cross_left, 32)
    left_low = _binary(ctx, block, ins.I_PANDrr, cross_left, _splat(ctx, low_mask, 64))
    middle = _binary(ctx, block, ins.I_PADDQrr, cross_right, left_low)
    right_high = _unary(ctx, block, ins.I_PSRLQri, middle, 32)
    carries = _binary(ctx, block, ins.I_PADDQrr, left_high, right_high)
    return _binary(ctx, block, ins.I_PADDQrr, high, carries)


def _multiply_high(
    ctx: X86ISel,
    block: Block,
    x: Value,
    magic: int,
    width: int,
    *,
    signed: bool,
) -> Value:
    """The high `width` bits of `x * magic` in each lane. Bytes are widened
    to words (`_divide_lanes()`), whose low product holds the whole one."""
    if width == 64:
        assert not signed and ctx.zmm
        return _multiply_high_qwords(ctx, block, x, magic)
    if width == 32:
        return _multiply_high_dwords(ctx, block, x, magic, signed=signed)
    if width == 16:
        op = ins.I_PMULHWrr if signed else ins.I_PMULHUWrr
        return _binary(ctx, block, op, x, _splat(ctx, magic, 16))
    product = _binary(ctx, block, ins.I_PMULLWrr, x, _splat(ctx, magic, 16))
    return _unary(ctx, block, ins.I_PSRAWri if signed else ins.I_PSRLWri, product, 8)


def _two_shifts(factor: int) -> tuple[int, int, bool] | None:
    """`(a, b, True)` for `factor = 2^a + 2^b`, `(a, b, False)` for
    `2^a - 2^b`, `None` for a factor of neither form."""
    low = factor & -factor
    b = low.bit_length() - 1
    for high, add in ((factor - low, True), (factor + low, False)):
        if high and is_power_of_two(high):
            return high.bit_length() - 1, b, add
    return None


def _multiply_low(
    ctx: X86ISel, block: Block, x: Value, factor: int, lane: int
) -> Value:
    """`x * factor` in `lane`-bit lanes, `factor > 1`. Dwords multiply by
    `2^a +- 2^b` with two shifts and an add or subtract, as LLVM does, which
    is quicker than `pmulld` and much quicker than its SSE2 replacement;
    words by `pmullw`, which is as fast as a shift."""
    add, sub, _, _, shl = _LANE_OPS[lane]
    if lane == 32 and (shifts := _two_shifts(factor)) is not None:
        a, b, plus = shifts
        high = _unary(ctx, block, shl, x, a)
        low = _unary(ctx, block, shl, x, b) if b else x
        return _binary(ctx, block, add if plus else sub, high, low)
    value = _splat(ctx, factor, lane)
    if lane == 64:
        return _binary(ctx, block, ins.I_VPMULLQZ128rr, x, value)
    if lane == 16:
        return _binary(ctx, block, ins.I_PMULLWrr, x, value)
    return _multiply_dwords(ctx, block, x, value)


def _shift_lanes(
    ctx: X86ISel, block: Block, op: MIOperationName, value: Value, count: int
) -> Value:
    return _unary(ctx, block, op, value, count) if count else value


def _divide_lanes(
    ctx: X86ISel,
    block: Block,
    x: Value,
    d: int,
    width: int,
    lane: int,
    *,
    signed: bool,
    remainder: bool,
) -> Value:
    """`x / d` or `x % d` of `width`-bit lanes held in `lane`-bit register
    lanes, extended to them as `signed` says, with LLVM's sequences
    (`BuildUDIV`/`BuildSDIV`) and the constants of `isel/magic_division.py`.
    `d` is the divisor as a signed or unsigned number."""
    add, sub, srl, sra, _ = _LANE_OPS[lane]
    magnitude = abs(d)
    if is_power_of_two(magnitude):
        k = magnitude.bit_length() - 1
        if not signed:
            if remainder:
                return _binary(ctx, block, ins.I_ANDPSrr, x, _splat(ctx, d - 1, lane))
            return _shift_lanes(ctx, block, srl, x, k)
        # Round towards zero: add 2^k - 1 to a negative dividend first.
        biased = _binary(
            ctx,
            block,
            add,
            x,
            _shift_lanes(
                ctx, block, srl, _shift_lanes(ctx, block, sra, x, lane - 1), lane - k
            ),
        )
        if remainder:
            rounded = _binary(
                ctx, block, ins.I_ANDPSrr, biased, _splat(ctx, -magnitude, lane)
            )
            return _binary(ctx, block, sub, x, rounded)
        q = _shift_lanes(ctx, block, sra, biased, k)
        return _binary(ctx, block, sub, _bits(ctx, 0), q) if d < 0 else q
    if signed:
        splan = signed_division(d, width)
        q = _multiply_high(ctx, block, x, splan.magic, width, signed=True)
        if d > 0 and splan.magic < 0:
            q = _binary(ctx, block, add, q, x)
        elif d < 0 and splan.magic > 0:
            q = _binary(ctx, block, sub, q, x)
        q = _shift_lanes(ctx, block, sra, q, splan.shift)
        q = _binary(ctx, block, add, q, _shift_lanes(ctx, block, srl, q, lane - 1))
    else:
        uplan = unsigned_division(d, width)
        dividend = _shift_lanes(ctx, block, srl, x, uplan.pre_shift)
        if uplan.increment:
            # x + 1, saturating at the largest dividend (which the magic
            # number divides as well); bytes have room in their words.
            ones = _splat(ctx, 1, lane)
            if width == 8:
                dividend = _binary(ctx, block, add, dividend, ones)
            elif width == 16:
                dividend = _binary(ctx, block, ins.I_PADDUSWrr, dividend, ones)
            elif ctx.zmm:
                # min(x, MAX - 1) + 1 saturates without expanding the mask.
                minimum = ins.I_VPMINUQZ128rr if width == 64 else ins.I_PMINUDrr
                capped = _binary(ctx, block, minimum, dividend, _splat(ctx, -2, lane))
                dividend = _binary(ctx, block, add, capped, ones)
            else:
                all_ones = _bits(ctx, -1)
                largest = _binary(ctx, block, ins.I_PCMPEQDrr, dividend, all_ones)
                dividend = _binary(
                    ctx,
                    block,
                    add,
                    _binary(ctx, block, sub, dividend, all_ones),
                    largest,
                )
        if width == 8:
            product = _binary(
                ctx, block, ins.I_PMULLWrr, dividend, _splat(ctx, uplan.magic, 16)
            )
            q = _shift_lanes(ctx, block, srl, product, 8 + uplan.shift)
        else:
            q = _multiply_high(ctx, block, dividend, uplan.magic, width, signed=False)
            q = _shift_lanes(ctx, block, srl, q, uplan.shift)
    if not remainder:
        return q
    # x - q * d; a negative divisor adds q * |d|.
    product = _multiply_low(ctx, block, q, magnitude, lane)
    return _binary(ctx, block, add if d < 0 else sub, x, product)


def _divide_bytes_by_power_of_two(
    ctx: X86ISel,
    block: Block,
    x: Value,
    d: int,
    *,
    signed: bool,
    remainder: bool,
) -> Value:
    """Byte lanes divided by `+-2^k` in place, by byte shifts
    (`_byte_shift()`): no multiply that needs words."""
    magnitude = abs(d)
    k = magnitude.bit_length() - 1
    if not signed:
        if remainder:
            return _binary(ctx, block, ins.I_ANDPSrr, x, _splat(ctx, d - 1, 8))
        return _byte_shift(ctx, block, generic_ops.I_LShr, x, k)
    # Round towards zero: add 2^k - 1 to a negative dividend first.
    sign = _binary(ctx, block, ins.I_PCMPGTBrr, _bits(ctx, 0), x)
    bias = _byte_shift(ctx, block, generic_ops.I_LShr, sign, 8 - k)
    biased = _binary(ctx, block, ins.I_PADDBrr, x, bias)
    if remainder:
        rounded = _binary(ctx, block, ins.I_ANDPSrr, biased, _splat(ctx, -magnitude, 8))
        return _binary(ctx, block, ins.I_PSUBBrr, x, rounded)
    q = _byte_shift(ctx, block, generic_ops.I_AShr, biased, k)
    return _binary(ctx, block, ins.I_PSUBBrr, _bits(ctx, 0), q) if d < 0 else q


def select_constant_divrem(
    ctx: X86ISel,
    instruction: Operation,
) -> Value:
    """Divide by one nonzero constant in every lane using multiply-high
    sequences. Bytes widen to words; unsigned full-width qwords use
    dword partial products. The caller forwards the state chain."""
    typ = g.value_type(instruction.results[0])
    assert isinstance(typ, VectorType)
    width = element_bits(typ)
    source, divisors = g.data_inputs(instruction)
    constant = g.payload(divisors)
    lanes = (
        {lane.value for lane in constant.operands if isinstance(lane, ConstantInt)}
        if isinstance(constant, ConstantVector)
        and all(isinstance(lane, ConstantInt) for lane in constant.operands)
        else set()
    )
    signed = instruction.name in (generic_ops.I_SDiv, generic_ops.I_SRem)
    remainder = instruction.name in (generic_ops.I_SRem, generic_ops.I_URem)
    qword = (
        width == 64
        and ctx.zmm
        and not signed
        and (not remainder or X86Feature.FeatureDQI in ctx.policy.features)
    )
    if (width not in (8, 16, 32) and not qword) or len(lanes) != 1 or 0 in lanes:
        raise ValueError("Unsupported x86 packed constant division")
    d = lanes.pop()
    if not signed:
        d &= (1 << width) - 1
    block = isel_parent(ctx, instruction)
    if d == 1 or d == -1:
        # In the lanes themselves: -x wraps for the smallest dividend, as
        # llc's does (the quotient overflows, which is undefined).
        if remainder:
            return _bits(ctx, 0)
        if d == 1:
            selected = isel._isel_value_now(ctx, source)
            assert selected is not None
            return selected
        op = {8: ins.I_PSUBBrr, 16: ins.I_PSUBWrr, 32: ins.I_PSUBDrr}[width]
        return _binary(ctx, block, op, _bits(ctx, 0), source)
    if width == 8 and is_power_of_two(abs(d)):
        return _divide_bytes_by_power_of_two(
            ctx, block, source, d, signed=signed, remainder=remainder
        )
    if width > 8:
        return _divide_lanes(
            ctx, block, source, d, width, width, signed=signed, remainder=remainder
        )
    halves = []
    unpacks = [ins.I_PUNPCKLBWrr]
    if vector_bits(typ) >= 128:
        unpacks.append(ins.I_PUNPCKHBWrr)
    for unpack in unpacks:
        if signed:
            words = _binary(ctx, block, unpack, source, source)
            words = _unary(ctx, block, ins.I_PSRAWri, words, 8)
        else:
            words = _binary(ctx, block, unpack, source, _bits(ctx, 0))
        halves.append(
            _divide_lanes(
                ctx, block, words, d, 8, 16, signed=signed, remainder=remainder
            )
        )
    pack = ins.I_PACKSSWBrr if signed else ins.I_PACKUSWBrr
    return _binary(ctx, block, pack, halves[0], halves[-1])


def _target_instruction(ctx: X86ISel, call: Operation, name: str) -> Value:
    """A target intrinsic that is one instruction (`TARGET_INSTRUCTIONS`):
    the YMM form for one of 256 bits; `pblendvb` takes the second operand
    where the mask's byte has its sign bit set, its legacy form the mask
    in XMM0."""
    op, bits = TARGET_INSTRUCTIONS[name]
    arguments = g.call_arguments(call)
    typ = g.call_properties(call).function_type.return_type
    if (
        not isinstance(typ, VectorType)
        or vector_bits(typ) != bits
        or any(g.value_type(argument) != typ for argument in arguments)
        or (bits == 256 and X86Feature.FeatureAVX2 not in ctx.policy.features)
    ):
        raise ValueError(f"Invalid or unsupported vector intrinsic: {name}")
    block = isel_parent(ctx, call)
    if op is not ins.I_PBLENDVBrr0:
        a, b = arguments
        return _binary(ctx, block, op, a, b)
    a, b, mask = arguments
    if X86Feature.FeatureAVX in ctx.policy.features:
        op = vector_form(ctx, ins.I_VPBLENDVBrrr)
        operation = new_mi_operation(op, block)
        for spec, value in ((op.OP_src1, a), (op.OP_src2, b), (op.OP_src3, mask)):
            isel._isel_reg_op(ctx, operation, spec, value)
        return add_reg_res(operation, op.RES_dst)
    operation = new_mi_operation(op, block)
    for spec, value in ((op.OP_XMM0, mask), (op.OP_src1, a), (op.OP_src2, b)):
        isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _commuted_selector(immediate: int) -> int:
    """The PCLMULQDQ selector with the operands exchanged: bit 0 picks the
    qword of the first, bit 4 that of the second (LLVM's
    `PCLMULCommuteImm`)."""
    return ((immediate >> 4) | (immediate << 4)) & 0xFF


def _carryless_multiply(ctx: X86ISel, call: Operation, name: str) -> Value:
    """`llvm.x86.pclmulqdq(a, b, imm)`, `.256` and `.512`: in each 128-bit lane the
    carry-less product of the qword of `a` that bit 0 of `imm` selects and
    that of `b` bit 4 selects. The XMM form needs PCLMUL, the YMM form
    VPCLMULQDQ, and the ZMM form VPCLMULQDQ with AVX-512F. A single-use
    load of either operand can fold, with the selector's halves exchanged
    for the first operand. The SSE form needs a 16-byte-aligned load."""
    bits = CARRYLESS_MULTIPLY[name]
    a, b, selector = g.call_arguments(call)
    immediate = g.int_constant(selector)
    typ = g.call_properties(call).function_type.return_type
    if (
        immediate is None
        or not isinstance(typ, VectorType)
        or vector_bits(typ) != bits
        or any(g.value_type(value) != typ for value in (a, b))
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    feature, spelling = (
        (X86Feature.FeaturePCLMUL, "pclmul")
        if bits == 128
        else (X86Feature.FeatureVPCLMULQDQ, "vpclmulqdq")
    )
    if feature not in ctx.policy.features:
        raise ValueError(f"{name} requires the {spelling} target feature")
    if bits == 512 and X86Feature.FeatureAVX512 not in ctx.policy.features:
        raise ValueError(f"{name} requires the avx512f target feature")
    immediate &= 0xFF
    block = isel_parent(ctx, call)
    # LLVM's x86 intrinsics are not `speculatable`: the call stays in the
    # state chain, and the fold moves it to the load's state.
    match = _foldable_load(ctx, b, hoist_consumer=call)
    first = a
    if match is None or isel._is_independent_load(ctx, match[0]):
        other = _foldable_load(ctx, a, hoist_consumer=call)
        if other is not None and (
            match is None or not isel._is_independent_load(ctx, other[0])
        ):
            first, match = b, other
            immediate = _commuted_selector(immediate)
    if match is None:
        return _binary(ctx, block, ins.I_PCLMULQDQrri, a, b, immediate)
    load, address = match
    op = vector_form(ctx, ins.I_PCLMULQDQrmi)
    operation = new_mi_operation(op, block, op.properties_type(src3=immediate))
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    isel._isel_reg_op(ctx, operation, op.OP_src1, first)
    isel._isel_address_op(ctx, operation, op.OP_src2, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def _aes(ctx: X86ISel, call: Operation, name: str) -> Value:
    """An AES-NI intrinsic (`AES_INSTRUCTIONS`): AESENC, AESENCLAST, AESDEC
    and AESDECLAST of a state and a round key, AESIMC of a round key and
    AESKEYGENASSIST of one with its round constant, with the `aes` feature
    as in LLVM; AVX functions get the VEX forms (x86/vex.py), VL ones with
    VAES the EVEX forms (x86/evex.py). The 256-bit rounds are VAES's YMM
    forms, which need the `vaes` feature, the 512-bit ones its ZMM forms,
    which also need `avx512f`. A load of the round key, or of
    the single operand, that only the call reads is the memory operand; the
    state is no operand of a memory form, as LLVM does not commute them.
    SSE folds only a load aligned to 16 bytes."""
    register, bits, memory, vector_count, has_immediate = AES_INSTRUCTIONS[name]
    arguments = g.call_arguments(call)
    typ = g.call_properties(call).function_type.return_type
    immediate = None
    vectors = arguments
    if has_immediate:
        *vectors, selector = arguments
        immediate = g.int_constant(selector)
        if immediate is None:
            raise ValueError(f"Invalid vector intrinsic: {name}")
        immediate &= 0xFF
    if (
        not isinstance(typ, VectorType)
        or vector_bits(typ) != bits
        or len(vectors) != vector_count
        or any(g.value_type(value) != typ for value in vectors)
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    feature, spelling = (
        (X86Feature.FeatureAES, "aes")
        if bits == 128
        else (X86Feature.FeatureVAES, "vaes")
    )
    if feature not in ctx.policy.features:
        raise ValueError(f"{name} requires the {spelling} target feature")
    if bits == 512 and X86Feature.FeatureAVX512 not in ctx.policy.features:
        raise ValueError(f"{name} requires the avx512f target feature")
    block = isel_parent(ctx, call)
    unary = len(vectors) == 1
    match = _foldable_load(ctx, vectors[-1], hoist_consumer=call)
    if match is None:
        if unary:
            return _unary(ctx, block, register, vectors[0], immediate)
        return _binary(ctx, block, register, vectors[0], vectors[1])
    load, address = match
    op = vector_form(ctx, memory)
    properties = None if immediate is None else op.properties_type(src2=immediate)
    operation = new_mi_operation(op, block, properties)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    if unary:
        isel._isel_address_op(ctx, operation, op.OP_src1, address)
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src1, vectors[0])
        isel._isel_address_op(ctx, operation, op.OP_src2, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


# VPTERNLOG by lane width and vector width: register and memory form.
_TERNARY_LOGIC_FORMS = {
    ("d", 128): (ins.I_VPTERNLOGDZ128rri, ins.I_VPTERNLOGDZ128rmi),
    ("q", 128): (ins.I_VPTERNLOGQZ128rri, ins.I_VPTERNLOGQZ128rmi),
    ("d", 256): (ins.I_VPTERNLOGDZ256rri, ins.I_VPTERNLOGDZ256rmi),
    ("q", 256): (ins.I_VPTERNLOGQZ256rri, ins.I_VPTERNLOGQZ256rmi),
    ("d", 512): (ins.I_VPTERNLOGDZrri, ins.I_VPTERNLOGDZrmi),
    ("q", 512): (ins.I_VPTERNLOGQZrri, ins.I_VPTERNLOGQZrmi),
}


def _permuted_table(table: int, order: tuple[int, int, int]) -> int:
    """The truth table `table` of operands a, b, c (bit `a << 2 | b << 1 |
    c`) for the operands `order` names in their place: `order[i]` is the
    operand that comes to stand at position i."""
    result = 0
    for index in range(8):
        new = ((index >> 2) & 1, (index >> 1) & 1, index & 1)
        old = [0, 0, 0]
        for position, original in enumerate(order):
            old[original] = new[position]
        if table >> (old[0] << 2 | old[1] << 1 | old[2]) & 1:
            result |= 1 << index
    return result


def _ternary_logic_intrinsic(ctx: X86ISel, call: Operation, name: str) -> Value:
    """`llvm.x86.avx512.pternlog.{d,q}.{128,256,512}(a, b, c, imm)`: each bit of
    the result is bit `a << 2 | b << 1 | c` of `imm`, VPTERNLOG with
    AVX-512F (with VL for XMM and YMM) as in LLVM. A load only the call
    reads is the memory operand, the third: one of `a` or `b` takes its place,
    with the truth table permuted to match. Those of 512 bits only in a
    graph of ZMM pieces (x86/isel/wide_intrinsics.py splits the others)."""
    bits = TERNARY_LOGIC[name]
    *operands, selector = g.call_arguments(call)
    table = g.int_constant(selector)
    typ = g.call_properties(call).function_type.return_type
    if (
        table is None
        or not isinstance(typ, VectorType)
        or vector_bits(typ) != bits
        or any(g.value_type(value) != typ for value in operands)
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    features = ctx.policy.features
    if X86Feature.FeatureAVX512 not in features:
        raise ValueError(f"{name} requires the avx512f target feature")
    if bits < 512 and X86Feature.FeatureVLX not in features:
        raise ValueError(f"{name} requires the avx512vl target feature")
    table &= 0xFF
    register, memory = _TERNARY_LOGIC_FORMS[name.split(".")[-2], bits]
    block = isel_parent(ctx, call)
    match = None
    # The third operand as it is, else the second or the first in its place.
    for order in ((0, 1, 2), (0, 2, 1), (1, 2, 0)):
        ordered = tuple(operands[index] for index in order)
        match = isel._match_load_address_operand(
            ctx, ordered[2], hoist_consumer=call, hoist_inputs=ordered
        )
        if match is not None:
            operands = list(ordered)
            table = _permuted_table(table, order)
            break
    op = register if match is None else memory
    operation = new_mi_operation(op, block, op.properties_type(src4=table))
    if match is not None:
        load, _ = match
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    for spec, value in zip((op.OP_src1, op.OP_src2), operands[:2], strict=True):
        isel._isel_reg_op(ctx, operation, spec, value)
    if match is None:
        isel._isel_reg_op(ctx, operation, op.OP_src3, operands[2])
    else:
        load, address = match
        isel._isel_address_op(ctx, operation, op.OP_src3, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def zero_test_flags(ctx: X86ISel, block: Block, value: Value) -> Value | None:
    """The flags of `ptest` whose ZF says whether `value`, an or-reduction
    of an integer vector in one XMM or YMM register, is zero: the form
    x86/isel/zero_tests.py gives whole-vector zero tests. The vector's
    `and`, which nothing else reads, is tested without computing it, as
    `test` takes an `and` of scalars. None for any other value, or without
    SSE4.1."""
    if (
        g.matches(value, generic_ops.I_BuiltinCall)
        and (name := g.operation(value).props(BuiltinCallProperties).callee_name)
        in MASK_BITS
    ):
        # The sign bits of a 512-bit mask: `kortest` of its mask register.
        (vector,) = g.call_arguments(g.operation(value))
        mask = mask_register(ctx, block, vector)
        _width, bits = MASK_BITS[name]
        op = {8: ins.I_KORTESTBkk, 16: ins.I_KORTESTWkk, 64: ins.I_KORTESTQkk}[bits]
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_src1, mask)
        add_reg_op(operation, op.OP_src2, mask)
        return add_reg_res(operation, op.RES_EFLAGS)
    if (
        X86Feature.FeatureSSE41 not in ctx.policy.features
        or not g.matches(value, generic_ops.I_BuiltinCall)
        or not g.operation(value)
        .props(BuiltinCallProperties)
        .callee_name.startswith("llvm.vector.reduce.or.")
    ):
        return None
    (vector,) = g.call_arguments(g.operation(value))
    typ = g.value_type(vector)
    if not isinstance(typ, VectorType) or element_bits(typ) * typ.num_elements not in (
        128,
        256,
    ):
        return None
    first = second = vector
    if (
        g.matches(vector, generic_ops.I_And)
        and len(g.data_uses(vector)) == 1
        and g.value_block(vector) is g.value_block(value)
        and g.result_value(vector) not in ctx.value_map
    ):
        first, second = g.data_inputs(g.operation(vector))
    op = ins.I_PTESTrr
    if vector_bits(typ) == 256:
        op = ymm_form(op)
    operation = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, operation, op.OP_src1, first)
    isel._isel_reg_op(ctx, operation, op.OP_src2, second)
    return add_reg_res(operation, op.RES_EFLAGS)


def reverse_bits(ctx: X86ISel, block: Block, source: Value, width: int) -> Value:
    """Reverse bits in each integer lane, with a byte-wise GFNI matrix or
    two PSHUFB nibble lookups. Wider lanes also reverse their byte order.
    The same routine handles scalar values carried in the low XMM bits.
    """
    if width > 8:
        if X86Feature.FeatureSSSE3 in ctx.policy.features:
            size = width // 8
            indices = bytes(i // size * size + size - 1 - i % size for i in range(16))
            source = _binary(
                ctx,
                block,
                ins.I_PSHUFBrr,
                source,
                _bits(ctx, int.from_bytes(indices, "little")),
            )
        else:
            # GFNI is independently selectable from SSSE3. Reverse bytes
            # with SSE2 swaps of adjacent groups inside each lane.
            for shift in (8, 16, 32):
                if shift >= width:
                    break
                mask = sum(((1 << shift) - 1) << i for i in range(0, 128, 2 * shift))
                lo = _binary(ctx, block, ins.I_PANDrr, source, _bits(ctx, mask))
                lo = _unary(ctx, block, ins.I_PSLLQri, lo, shift)
                hi = _unary(ctx, block, ins.I_PSRLQri, source, shift)
                hi = _binary(ctx, block, ins.I_PANDrr, hi, _bits(ctx, mask))
                source = _binary(ctx, block, ins.I_PORrr, lo, hi)
    if X86Feature.FeatureGFNI in ctx.policy.features:
        size = 256 if ctx.ymm else 128
        matrix = int.from_bytes(
            bytes((1, 2, 4, 8, 16, 32, 64, 128)) * (size // 64), "little"
        )
        entry = vector_pool_entry(ctx.source, matrix, size)
        op = ins.I_GF2P8AFFINEQBrmi
        if ctx.ymm or X86Feature.FeatureAVX in ctx.policy.features:
            op = ins.I_VGF2P8AFFINEQBrmi
        op = vector_form(ctx, op)
        operation = new_mi_operation(op, block, op.properties_type(src3=0))
        add_state_op(operation, op.OP_state, isel.isel_arbitrary_state(ctx))
        _reg_op(ctx, operation, op.OP_src1, source)
        add_address_op(
            operation,
            op.OP_src2,
            ConstantAddress(0, RelocationType.RIPREL, SymbolName(entry.name)),
            None,
            None,
            0,
        )
        add_state_res(operation, op.RES_state)
        return add_reg_res(operation, op.RES_dst)
    mask = _bits(ctx, int.from_bytes(b"\x0f" * 16, "little"))
    lo = _binary(ctx, block, ins.I_PANDrr, source, mask)
    hi = _unary(ctx, block, ins.I_PSRLWri, source, 4)
    hi = _binary(ctx, block, ins.I_PANDrr, hi, mask)
    table = bytes((0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15))
    low_table = _bits(ctx, int.from_bytes(table, "little"))
    high_table = _bits(ctx, int.from_bytes(bytes(i << 4 for i in table), "little"))
    lo = _binary(ctx, block, ins.I_PSHUFBrr, high_table, lo)
    hi = _binary(ctx, block, ins.I_PSHUFBrr, low_table, hi)
    return _binary(ctx, block, ins.I_PORrr, lo, hi)


def _splat_bytes(ctx: X86ISel, byte: int) -> Value:
    return _bits(ctx, int.from_bytes(bytes((byte,)) * 16, "little"))


def _byte_counts(ctx: X86ISel, block: Block, source: Value) -> Value:
    """The number of set bits of each byte, as LLVM's LowerVectorCTPOP: two
    PSHUFB lookups of the nibbles with SSSE3, else the sums of bit pairs,
    nibbles and bytes in SSE2 (LowerVectorCTPOPBitmath)."""
    if X86Feature.FeatureSSSE3 in ctx.policy.features:
        mask = _splat_bytes(ctx, 0x0F)
        table = _bits(
            ctx, int.from_bytes(bytes(i.bit_count() for i in range(16)), "little")
        )
        lo = _binary(ctx, block, ins.I_PANDrr, source, mask)
        hi = _unary(ctx, block, ins.I_PSRLWri, source, 4)
        hi = _binary(ctx, block, ins.I_PANDrr, hi, mask)
        lo = _binary(ctx, block, ins.I_PSHUFBrr, table, lo)
        hi = _binary(ctx, block, ins.I_PSHUFBrr, table, hi)
        return _binary(ctx, block, ins.I_PADDBrr, lo, hi)
    # x - ((x >> 1) & 0x55): the count of each pair of bits.
    pairs = _unary(ctx, block, ins.I_PSRLWri, source, 1)
    pairs = _binary(ctx, block, ins.I_PANDrr, pairs, _splat_bytes(ctx, 0x55))
    value = _binary(ctx, block, ins.I_PSUBBrr, source, pairs)
    # (x & 0x33) + ((x >> 2) & 0x33): of each nibble.
    mask = _splat_bytes(ctx, 0x33)
    low = _binary(ctx, block, ins.I_PANDrr, value, mask)
    high = _unary(ctx, block, ins.I_PSRLWri, value, 2)
    high = _binary(ctx, block, ins.I_PANDrr, high, mask)
    value = _binary(ctx, block, ins.I_PADDBrr, low, high)
    # (x + (x >> 4)) & 0x0F: of each byte.
    high = _unary(ctx, block, ins.I_PSRLWri, value, 4)
    value = _binary(ctx, block, ins.I_PADDBrr, value, high)
    return _binary(ctx, block, ins.I_PANDrr, value, _splat_bytes(ctx, 0x0F))


def _sum_bytes(ctx: X86ISel, block: Block, counts: Value, width: int) -> Value:
    """The sums of the bytes of each `width`-bit lane, as LLVM's
    LowerHorizontalByteSum: words add their high byte to the low one, and
    PSADBW, the sum of the absolute differences with zero, adds the bytes of
    each quadword; dwords are unpacked to quadwords first and packed back."""
    if width == 8:
        return counts
    if width == 16:
        shifted = _unary(ctx, block, ins.I_PSLLWri, counts, 8)
        sums = _binary(ctx, block, ins.I_PADDBrr, shifted, counts)
        return _unary(ctx, block, ins.I_PSRLWri, sums, 8)
    zero = _bits(ctx, 0)
    if width == 64:
        return _binary(ctx, block, ins.I_PSADBWrr, counts, zero)
    high = _binary(ctx, block, ins.I_PUNPCKHDQrr, counts, zero)
    high = _binary(ctx, block, ins.I_PSADBWrr, high, zero)
    low = _binary(ctx, block, ins.I_PUNPCKLDQrr, counts, zero)
    low = _binary(ctx, block, ins.I_PSADBWrr, low, zero)
    return _binary(ctx, block, ins.I_PACKUSWBrr, low, high)


_LANE_ADD = {8: ins.I_PADDBrr, 16: ins.I_PADDWrr, 32: ins.I_PADDDrr, 64: ins.I_PADDQrr}
_LANE_SHIFT_RIGHT = {16: ins.I_PSRLWri, 32: ins.I_PSRLDri, 64: ins.I_PSRLQri}
_LANE_EQUAL = {8: ins.I_PCMPEQBrr, 16: ins.I_PCMPEQWrr, 32: ins.I_PCMPEQDrr}


def _leading_zeros_lookup(
    ctx: X86ISel, block: Block, source: Value, width: int
) -> Value:
    """The leading zeros of each lane with SSSE3, as LLVM's
    LowerVectorCTLZInRegLUT: a PSHUFB lookup of each nibble's leading zeros,
    the low nibble's counted only where the high one is zero. Its index is
    the whole byte: one with the top bit set looks up zero, and its high
    nibble is not zero. Then each doubling of the lane width adds the low
    half's count to the high half's where the high half is zero."""
    table = _bits(ctx, int.from_bytes(bytes((4, 3, 2, 2, 1, 1, 1, 1)), "little"))
    zero = _bits(ctx, 0)
    high = _unary(ctx, block, ins.I_PSRLWri, source, 4)
    high = _binary(ctx, block, ins.I_PANDrr, high, _splat_bytes(ctx, 0x0F))
    low = _binary(ctx, block, ins.I_PSHUFBrr, table, source)
    high_zero = _binary(ctx, block, ins.I_PCMPEQBrr, high, zero)
    low = _binary(ctx, block, ins.I_PANDrr, low, high_zero)
    high = _binary(ctx, block, ins.I_PSHUFBrr, table, high)
    result = _binary(ctx, block, ins.I_PADDBrr, low, high)
    half = 8
    while half < width:
        upper_zero = _binary(ctx, block, _LANE_EQUAL[half], source, zero)
        shift = _LANE_SHIFT_RIGHT[2 * half]
        upper_zero = _unary(ctx, block, shift, upper_zero, half)
        lower = _binary(ctx, block, ins.I_PANDrr, upper_zero, result)
        upper = _unary(ctx, block, shift, result, half)
        result = _binary(ctx, block, _LANE_ADD[2 * half], upper, lower)
        half *= 2
    return result


def _shift_lanes_right(
    ctx: X86ISel, block: Block, value: Value, width: int, amount: int
) -> Value:
    if width > 8:
        return _unary(ctx, block, _LANE_SHIFT_RIGHT[width], value, amount)
    # No byte shift: shift words and clear what came from the byte above.
    shifted = _unary(ctx, block, ins.I_PSRLWri, value, amount)
    return _binary(ctx, block, ins.I_PANDrr, shifted, _splat_bytes(ctx, 0xFF >> amount))


def bit_count(
    ctx: X86ISel, block: Block, kind: str, source: Value, width: int
) -> Value:
    """`ctpop`, `ctlz` or `cttz` of each `width`-bit lane of `source`.
    `cttz` counts the bits of ~x & (x - 1), the ones below the lowest set
    bit, and `ctlz` without SSSE3 the zeros of x with its highest set bit
    copied into every bit below, as LLVM expands them. A zero lane gives the
    width, which is correct whether or not zero is poison."""
    if kind == "ctlz":
        if X86Feature.FeatureSSSE3 in ctx.policy.features:
            return _leading_zeros_lookup(ctx, block, source, width)
        amount = 1
        while amount < width:
            shifted = _shift_lanes_right(ctx, block, source, width, amount)
            source = _binary(ctx, block, ins.I_PORrr, source, shifted)
            amount *= 2
        source = _binary(ctx, block, ins.I_PXORrr, source, _bits(ctx, -1))
    elif kind == "cttz":
        less = _binary(ctx, block, _LANE_ADD[width], source, _bits(ctx, -1))
        source = _binary(ctx, block, ins.I_PANDNrr, source, less)
    return _sum_bytes(ctx, block, _byte_counts(ctx, block, source), width)


BIT_COUNTS = ("ctpop", "ctlz", "cttz")


def _funnel_shift(
    ctx: X86ISel,
    call: Operation,
    kind: str,
    typ: VectorType,
    first: Value,
    second: Value,
    count: Value,
) -> Value | None:
    """A vector `llvm.fshl` or `llvm.fshr` in the form `funnel_shift_form()`
    chooses: a rotate instruction, or two shifts by an immediate and an OR.
    A count that is a multiple of the width leaves one input whole. Lane
    counts from memory or the constant pool are read by the rotate itself."""
    block = isel_parent(ctx, call)
    form = funnel_shift_form(kind, typ, first, second, count, ctx.policy.features)
    if form is None:
        return None
    op, amount = form
    if isinstance(op, MIOperationName):
        if amount is not None:
            return _unary(ctx, block, op, first, amount)
        folded = _fold_binary_load(ctx, call, op, first, count, commutative=False)
        if folded is not None:
            return folded
        return _binary(ctx, block, op, first, count)
    assert amount is not None
    if amount == 0:
        # A whole lane of one input: the first's for fshl, the second's for fshr.
        return isel._isel_value_now(ctx, first if kind == "fshl" else second)
    width = element_bits(typ)
    left, right = immediate_shifts(width)
    left_count, right_count = (
        (amount, width - amount) if kind == "fshl" else (width - amount, amount)
    )
    low = _unary(ctx, block, right, second, right_count)
    high = _unary(ctx, block, left, first, left_count)
    return _binary(ctx, block, ins.I_PORrr, high, low)


def select_intrinsic(ctx: X86ISel, call: Operation, name: str) -> Value | None:
    if name in PMADD_INTRINSICS:
        lanes = PMADD_INTRINSICS[name]
        arguments = g.call_arguments(call)
        typ = VectorType(IntegerType(16), lanes * 2)
        if (
            g.call_properties(call).function_type.return_type
            != VectorType(IntegerType(32), lanes)
            or len(arguments) != 2
            or any(g.value_type(arg) != typ for arg in arguments)
            or g.call_properties(call).function_type.variable_arguments
            or (lanes == 8 and X86Feature.FeatureAVX2 not in ctx.policy.features)
            or (lanes == 16 and X86Feature.FeatureBWI not in ctx.policy.features)
        ):
            raise ValueError(f"Invalid or unsupported vector intrinsic: {name}")
        folded = _fold_binary_load(
            ctx, call, ins.I_PMADDWDrr, arguments[0], arguments[1], commutative=True
        )
        return (
            folded
            if folded is not None
            else _binary(
                ctx, isel_parent(ctx, call), ins.I_PMADDWDrr, arguments[0], arguments[1]
            )
        )
    if name in MASK_BITS:
        return _mask_bits(ctx, isel_parent(ctx, call), call)
    if name in MASK_LANES:
        return _mask_lanes(ctx, isel_parent(ctx, call), call)
    if name in TARGET_INSTRUCTIONS:
        return _target_instruction(ctx, call, name)
    if name in CARRYLESS_MULTIPLY:
        return _carryless_multiply(ctx, call, name)
    if name in TERNARY_LOGIC:
        return _ternary_logic_intrinsic(ctx, call, name)
    if name in AES_INSTRUCTIONS:
        return _aes(ctx, call, name)
    if (op := ins.MOVMSK_INTRINSICS.get(name)) is not None:
        # The sign bits of the lanes, in a 32-bit register.
        (source,) = g.call_arguments(call)
        operation = new_mi_operation(op, isel_parent(ctx, call))
        isel._isel_reg_op(ctx, operation, op.OP_src, source)
        return add_reg_res(operation, op.RES_dst)
    if any(
        name.startswith(f"llvm.vector.reduce.{op}.")
        for op in ("add", "xor", "and", "or")
    ):
        return _integer_reduce(ctx, call, name)
    typ = g.call_properties(call).function_type.return_type
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    width = element_bits(typ)
    if isinstance(typ.element_type, IntegerType) and name.startswith(
        "llvm.bitreverse."
    ):
        (source,) = g.call_arguments(call)
        return reverse_bits(ctx, isel_parent(ctx, call), source, width)
    kind = name.removeprefix("llvm.").split(".")[0]
    if isinstance(typ.element_type, IntegerType) and kind in BIT_COUNTS:
        arguments = g.call_arguments(call)
        if (
            name != f"llvm.{kind}.v{typ.num_elements}i{width}"
            or width not in (8, 16, 32, 64)
            or len(arguments) != (1 if kind == "ctpop" else 2)
            or g.value_type(arguments[0]) != typ
            or g.call_properties(call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid vector bit count {name}")
        return bit_count(ctx, isel_parent(ctx, call), kind, arguments[0], width)
    if isinstance(typ.element_type, IntegerType) and kind in ("fshl", "fshr"):
        arguments = g.call_arguments(call)
        if (
            name != f"llvm.{kind}.v{typ.num_elements}i{width}"
            or len(arguments) != 3
            or any(g.value_type(arg) != typ for arg in arguments)
            or g.call_properties(call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid vector funnel shift {name}")
        return _funnel_shift(ctx, call, kind, typ, *arguments)
    if isinstance(typ.element_type, IntegerType) and kind == "abs":
        # The second argument says whether the minimum is poison; pabs maps
        # it to itself, which is right either way.
        arguments = g.call_arguments(call)
        opcode = abs_opcode(width, ctx.policy.features)
        if (
            name != f"llvm.abs.v{typ.num_elements}i{width}"
            or len(arguments) != 2
            or g.value_type(arguments[0]) != typ
            or g.call_properties(call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid vector intrinsic: {name}")
        if opcode is None:
            return None
        return _unary(ctx, isel_parent(ctx, call), opcode, arguments[0])
    if isinstance(typ.element_type, IntegerType):
        kind = name.removeprefix("llvm.").rsplit(".", 1)[0]
        opcode = minmax_opcode(kind, width, ctx.policy.features)
        saturating = saturation_opcode(kind, width)
        if saturating is not None:
            opcode = saturating
        if opcode is None:
            return None
        arguments = g.call_arguments(call)
        if (
            name != f"llvm.{kind}.v{typ.num_elements}i{width}"
            or len(arguments) != 2
            or any(g.value_type(arg) != typ for arg in arguments)
            or g.call_properties(call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid vector intrinsic: {name}")
        folded = _fold_binary_load(
            ctx,
            call,
            opcode,
            arguments[0],
            arguments[1],
            commutative=kind in MINMAX_KINDS or kind[1:4] == "add",
        )
        if folded is not None:
            return folded
        return _binary(
            ctx,
            isel_parent(ctx, call),
            opcode,
            arguments[0],
            arguments[1],
        )
    if typ.element_type not in (typ_float, typ_double):
        return None
    suffix = f"v{typ.num_elements}f{width}"
    base = name.removeprefix("llvm.").removesuffix(f".{suffix}")
    rounding = (
        ROUNDING_IMMEDIATES.get(base)
        if X86Feature.FeatureSSE41 in ctx.policy.features
        else None
    )
    if name != f"llvm.{base}.{suffix}" or (
        base not in ("sqrt", "fabs") and rounding is None
    ):
        return None
    if (
        len(g.call_arguments(call)) != 1
        or g.value_type(g.call_arguments(call)[0]) != typ
        or g.call_properties(call).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    block = isel_parent(ctx, call)
    if base == "fabs":
        return _sign(ctx, block, g.call_arguments(call)[0], absolute=True)
    if base == "sqrt":
        return _unary(
            ctx,
            block,
            ins.I_SQRTPSr if width == 32 else ins.I_SQRTPDr,
            g.call_arguments(call)[0],
        )
    assert rounding is not None
    folded = _fold_rounding_load(ctx, call, width, rounding)
    if folded is not None:
        return folded
    return _unary(
        ctx,
        block,
        ins.I_ROUNDPSri if width == 32 else ins.I_ROUNDPDri,
        g.call_arguments(call)[0],
        rounding,
    )


def _masked_move(ctx: X86ISel, typ: VectorType, store: bool) -> MIOperationName:
    """`vmaskmovps`/`vmaskmovpd` for floating-point lanes, and for integer
    ones without AVX2, which brings `vpmaskmovd`/`vpmaskmovq`."""
    wide = element_bits(typ) == 64
    integer = (
        typ.element_type not in (typ_float, typ_double)
        and X86Feature.FeatureAVX2 in ctx.policy.features
    )
    load_form, store_form = ins.MASKED_MOVE_FORMS[integer, wide]
    return vector_form(ctx, store_form if store else load_form)


def select_masked_memory(ctx: X86ISel, call: Operation) -> tuple[Value, Value | None]:
    """A masked load or store that `masked_memory_legality()` kept, its mask
    integer lanes of the data's width: `vmaskmov*`, which leaves the memory
    of inactive lanes alone and does not fault on it, and loads zeros
    there. A load under a pass-through other than zero, poison or undef
    blends it in. The state after, and the loaded value."""
    stored, pointer, _, mask, passthru, typ = masked_parts(call)
    block = isel_parent(ctx, call)
    address = match_address(pointer, ctx.data_layout, protected=ctx.protected_addresses)
    if vector_bits(typ) == 512 or element_bits(typ) in (8, 16):
        return _masked_memory_evex(ctx, block, call, address, typ)
    op = _masked_move(ctx, typ, stored is not None)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    isel._isel_reg_op(ctx, operation, op.OP_src1, mask)
    if stored is not None:
        isel._isel_reg_op(ctx, operation, op.OP_src2, stored)
        isel._isel_address_op(ctx, operation, op.OP_dst, address)
    else:
        isel._isel_address_op(ctx, operation, op.OP_src2, address)
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, call, state)
    if stored is not None:
        return state, None
    loaded = add_reg_res(operation, op.RES_dst)
    assert passthru is not None
    payload = (
        g.payload(passthru) if g.matches(passthru, generic_ops.I_Constant) else None
    )
    if g.is_undef_or_poison(passthru) or isinstance(payload, ConstantAggregateZero):
        return state, loaded
    blend = vector_form(
        ctx, ins.I_VBLENDVPDrrr if element_bits(typ) == 64 else ins.I_VBLENDVPSrrr
    )
    selection = new_mi_operation(blend, block)
    isel._isel_reg_op(ctx, selection, blend.OP_src1, passthru)
    add_reg_op(selection, blend.OP_src2, loaded)
    isel._isel_reg_op(ctx, selection, blend.OP_src3, mask)
    return state, add_reg_res(selection, blend.RES_dst)


# Store, merging load, zeroing load by lane and register width.
_MASKED_EVEX_MOVES = {
    (8, 128): (ins.I_VMOVDQU8Z128mrk, ins.I_VMOVDQU8Z128rmk, ins.I_VMOVDQU8Z128rmkz),
    (8, 256): (ins.I_VMOVDQU8Z256mrk, ins.I_VMOVDQU8Z256rmk, ins.I_VMOVDQU8Z256rmkz),
    (8, 512): (ins.I_VMOVDQU8Zmrk, ins.I_VMOVDQU8Zrmk, ins.I_VMOVDQU8Zrmkz),
    (16, 128): (
        ins.I_VMOVDQU16Z128mrk,
        ins.I_VMOVDQU16Z128rmk,
        ins.I_VMOVDQU16Z128rmkz,
    ),
    (16, 256): (
        ins.I_VMOVDQU16Z256mrk,
        ins.I_VMOVDQU16Z256rmk,
        ins.I_VMOVDQU16Z256rmkz,
    ),
    (16, 512): (ins.I_VMOVDQU16Zmrk, ins.I_VMOVDQU16Zrmk, ins.I_VMOVDQU16Zrmkz),
    (32, 512): (ins.I_VMOVUPSZmrk, ins.I_VMOVUPSZrmk, ins.I_VMOVUPSZrmkz),
    (64, 512): (ins.I_VMOVUPDZmrk, ins.I_VMOVUPDZrmk, ins.I_VMOVUPDZrmkz),
}


def _masked_memory_evex(
    ctx: X86ISel,
    block: Block,
    call: Operation,
    address: AddressMatch,
    typ: VectorType,
) -> tuple[Value, Value | None]:
    """A masked load or store under EVEX: `vmovups`/`vmovupd`, for byte
    and word lanes `vmovdqu8`/`vmovdqu16`, under the mask register of the
    mask (`mask_register()`) as write mask, which
    leaves the memory of inactive lanes alone and does not fault on it, as
    `vmaskmov*` of 256 bits; a load zeroes those lanes, or keeps the
    pass-through's where it has one that is neither zero nor undefined."""
    stored, _, _, mask, passthru, _ = masked_parts(call)
    store, merge, zero = _MASKED_EVEX_MOVES[
        element_bits(typ), max(128, vector_bits(typ))
    ]
    register = mask_register(ctx, block, mask)
    if stored is not None:
        op = store
        operation = new_mi_operation(op, block)
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
        add_reg_op(operation, op.OP_mask, register)
        isel._isel_reg_op(ctx, operation, op.OP_src, stored)
        isel._isel_address_op(ctx, operation, op.OP_dst, address)
        state = add_state_res(operation, op.RES_state)
        isel_map_state(ctx, call, state)
        return state, None
    assert passthru is not None
    payload = (
        g.payload(passthru) if g.matches(passthru, generic_ops.I_Constant) else None
    )
    zeroed = g.is_undef_or_poison(passthru) or isinstance(
        payload, ConstantAggregateZero
    )
    op = zero if zeroed else merge
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    if not zeroed:
        isel._isel_reg_op(ctx, operation, op.OP_src0, passthru)
    add_reg_op(operation, op.OP_mask, register)
    isel._isel_address_op(ctx, operation, op.OP_src if zeroed else op.OP_src1, address)
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, call, state)
    return state, add_reg_res(operation, op.RES_dst)


def _compress_op(typ: VectorType, kind: str, suffix: str) -> MIOperationName:
    """The `COMPRESS` or `EXPAND` instruction for vectors of `typ`."""
    stem = _COMPRESS_EXPAND_STEMS[
        element_bits(typ), isinstance(typ.element_type, IntegerType)
    ]
    width = {128: "Z128", 256: "Z256", 512: "Z"}[vector_bits(typ)]
    return getattr(ins, f"I_{stem.format(kind)}{width}{suffix}")


# The stores under a mask register that `_MASKED_EVEX_MOVES` leaves to AVX's
# `vmaskmov*`, whose mask is a vector.
_FILLED_LANE_STORES: dict[tuple[int, int], MIOperationName] = {
    (32, 128): ins.I_VMOVUPSZ128mrk,
    (64, 128): ins.I_VMOVUPDZ128mrk,
    (32, 256): ins.I_VMOVUPSZ256mrk,
    (64, 256): ins.I_VMOVUPDZ256mrk,
}


def _compress_then_store(
    ctx: X86ISel, block: Block, call: Operation, parts: CompressExpand, mask: Value
) -> Value:
    """A compressing store as the register form and a store of the lanes it
    filled (`X86Policy.compress_through_register`): `pext` of the mask's bits
    by themselves gives as many low bits as the mask has active lanes, and
    the store under those leaves the memory behind them alone."""
    assert parts.data is not None and parts.pointer is not None
    typ = parts.typ
    lanes = typ.num_elements
    op = _compress_op(typ, "COMPRESS", "rrkz")
    compress = new_mi_operation(op, block)
    add_reg_op(compress, op.OP_mask, mask)
    isel._isel_reg_op(ctx, compress, op.OP_src1, parts.data)
    packed = add_reg_res(compress, op.RES_dst)
    out, into, extract = {
        16: (ins.I_KMOVWrk, ins.I_KMOVWkr, ins.I_PEXT32rr),
        32: (ins.I_KMOVDrk, ins.I_KMOVDkr, ins.I_PEXT32rr),
        64: (ins.I_KMOVQrk, ins.I_KMOVQkr, ins.I_PEXT64rr),
    }.get(lanes, (ins.I_KMOVBrk, ins.I_KMOVBkr, ins.I_PEXT32rr))
    bits = isel._register_move(ctx, block, out, mask)
    if lanes < 8:
        # The mask register may have bits above the vector's lanes.
        low = new_mi_operation(
            ins.I_AND32ri, block, ins.I_AND32ri.properties_type(src2=(1 << lanes) - 1)
        )
        add_reg_op(low, ins.I_AND32ri.OP_src1, bits)
        bits = add_reg_res(low, ins.I_AND32ri.RES_dst)
        add_reg_res(low, ins.I_AND32ri.RES_EFLAGS)
    count = new_mi_operation(extract, block)
    add_reg_op(count, extract.OP_src1, bits)
    add_reg_op(count, extract.OP_src2, bits)
    filled = isel._register_move(ctx, block, into, add_reg_res(count, extract.RES_dst))
    address = match_address(
        parts.pointer, ctx.data_layout, protected=ctx.protected_addresses
    )
    op = _FILLED_LANE_STORES.get((element_bits(typ), vector_bits(typ)))
    if op is None:
        op, _, _ = _MASKED_EVEX_MOVES[element_bits(typ), vector_bits(typ)]
    store = new_mi_operation(op, block)
    isel._isel_state_op(ctx, store, op.OP_state, isel._state_input(ctx, call))
    add_reg_op(store, op.OP_mask, filled)
    add_reg_op(store, op.OP_src, packed)
    isel._isel_address_op(ctx, store, op.OP_dst, address)
    state = add_state_res(store, op.RES_state)
    isel_map_state(ctx, call, state)
    return state


def select_compress_expand(
    ctx: X86ISel, call: Operation, parts: CompressExpand
) -> tuple[Value | None, Value | None]:
    """`vpcompress*`/`vpexpand*` or their `ps`/`pd` forms under the mask
    register of the mask (x86/isel/compress_expand.py): merging into the
    pass-through, zeroing where it is zero or undefined; a compressing
    store, an expanding load. The state after a memory form, and the
    result of one that has one."""
    typ = parts.typ
    assert compress_expand_legal(parts, ctx.policy.features)
    block = isel_parent(ctx, call)
    register = mask_register(ctx, block, parts.mask)
    if (
        parts.pointer is not None
        and not parts.expand
        and ctx.policy.compress_through_register
    ):
        return _compress_then_store(ctx, block, call, parts, register), None
    kind = "EXPAND" if parts.expand else "COMPRESS"
    memory = parts.pointer is not None
    zeroed = parts.passthru is not None and (
        g.is_undef_or_poison(parts.passthru)
        or isinstance(
            g.payload(parts.passthru)
            if g.matches(parts.passthru, generic_ops.I_Constant)
            else None,
            ConstantAggregateZero,
        )
    )
    if memory and not parts.expand:
        suffix = "mrk"
    else:
        suffix = ("rm" if memory else "rr") + ("kz" if zeroed else "k")
    op = _compress_op(typ, kind, suffix)
    operation = new_mi_operation(op, block)
    state = None
    if memory:
        assert parts.pointer is not None
        address = match_address(
            parts.pointer, ctx.data_layout, protected=ctx.protected_addresses
        )
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    if parts.passthru is not None and not zeroed:
        isel._isel_reg_op(ctx, operation, op.OP_src0, parts.passthru)
    add_reg_op(operation, op.OP_mask, register)
    if memory and not parts.expand:
        assert parts.data is not None
        isel._isel_reg_op(ctx, operation, op.OP_src, parts.data)
        isel._isel_address_op(ctx, operation, op.OP_dst, address)
    elif memory:
        isel._isel_address_op(ctx, operation, op.OP_src1, address)
    else:
        assert parts.data is not None
        isel._isel_reg_op(ctx, operation, op.OP_src1, parts.data)
    if memory:
        state = add_state_res(operation, op.RES_state)
        isel_map_state(ctx, call, state)
    if not parts.expand and memory:
        return state, None
    return state, add_reg_res(operation, op.RES_dst)


def select_truncating_store(ctx: X86ISel, call: Operation, name: str) -> Value:
    """The `TRUNCATING_STORES` intrinsic `name`: `vpmovdb`, `vpmovsdb`,
    ... of the data to memory under the mask register of the
    integer mask, unmasked where the mask is constant with every lane's bit
    set, as LLVM. The state after the store."""
    wide, narrow, saturation, size = TRUNCATING_STORES[name]
    lanes = size // wide
    if wide == 16 and X86Feature.FeatureBWI not in ctx.policy.features:
        raise ValueError(f"{name} requires the avx512bw target feature")
    if X86Feature.FeatureAVX512 not in ctx.policy.features:
        raise ValueError(f"{name} requires the avx512f target feature")
    if size < 512 and X86Feature.FeatureVLX not in ctx.policy.features:
        raise ValueError(f"{name} requires the avx512vl target feature")
    pointer, data, mask = g.call_arguments(call)
    function_type = g.call_properties(call).function_type
    if function_type.variable_arguments or tuple(function_type.parameter_types) != (
        g.value_type(pointer),
        VectorType(IntegerType(wide), lanes),
        IntegerType(max(8, lanes)),
    ):
        raise ValueError(f"Invalid signature for {name}")
    block = isel_parent(ctx, call)
    bits = g.int_constant(mask)
    every = (1 << lanes) - 1
    whole = bits is not None and bits & every == every
    letter = {8: "B", 16: "W", 32: "D", 64: "Q"}
    op = getattr(
        ins,
        f"I_VPMOV{saturation}{letter[wide]}{letter[narrow]}"
        + {128: "Z128", 256: "Z256", 512: "Z"}[size]
        + ("mr" if whole else "mrk"),
    )
    register = None if whole else _integer_mask(ctx, block, mask, lanes)
    address = match_address(pointer, ctx.data_layout, protected=ctx.protected_addresses)
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    if register is not None:
        add_reg_op(operation, op.OP_mask, register)
    isel._isel_reg_op(ctx, operation, op.OP_src, data)
    isel._isel_address_op(ctx, operation, op.OP_dst, address)
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, call, state)
    return state


def _integer_mask(ctx: X86ISel, block: Block, mask: Value, lanes: int) -> Value:
    """The mask register with the low `lanes` bits of the integer `mask`:
    `kmov` from a general register, `kmovw` for up to 16 lanes, which needs
    no DQ, the integer's bits above those lanes left as they come. Scalar
    legalization has put an i8 or i16 into a 32-bit register."""
    move = (
        ins.I_KMOVWkr
        if lanes <= 16
        else ins.I_KMOVDkr
        if lanes == 32
        else ins.I_KMOVQkr
    )
    if (classified := _classified(mask, lanes)) is not None:
        return classify_into_mask(ctx, classified)
    bits = g.int_constant(mask)
    if bits is not None:
        load = ins.I_MOV64ri if lanes == 64 else ins.I_MOV32ri
        operation = new_mi_operation(
            load, ctx.entry, load.properties_type(src=bits & ((1 << lanes) - 1))
        )
        return isel._register_move(
            ctx, block, move, add_reg_res(operation, load.RES_dst)
        )
    return isel._register_move(ctx, block, move, mask)


# The instruction name of compress or expand ({}) by lane width and whether
# the lanes are integers.
_COMPRESS_EXPAND_STEMS = {
    (8, True): "VP{}B",
    (16, True): "VP{}W",
    (32, True): "VP{}D",
    (64, True): "VP{}Q",
    (32, False): "V{}PS",
    (64, False): "V{}PD",
}


def _bitcast(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    source = instruction.operands[0].value
    source_type, target_type = (
        g.value_type(source),
        g.value_type(instruction.results[0]),
    )

    def bits(typ: Type) -> int:
        if isinstance(typ, VectorType):
            return vector_bits(typ)
        if isinstance(typ, IntegerType) and typ.bits in (32, 64):
            return typ.bits
        if typ in (typ_float, typ_double):
            return 32 if typ is typ_float else 64
        raise ValueError("Unsupported X86 scalar/vector bitcast type")

    width = bits(source_type)
    if width != bits(target_type):
        raise ValueError("X86 bitcast requires equal source and destination widths")
    if isinstance(source_type, IntegerType):
        op = ins.I_MOVDI2PDIrr if width == 32 else ins.I_MOV64toPQIrr
    elif isinstance(target_type, IntegerType):
        op = ins.I_MOVPDI2DIrr if width == 32 else ins.I_MOVPQIto64rr
    else:
        # Floating scalars and vectors already occupy the low bits of an XMM.
        return Forward(source)
    return isel._register_move(ctx, isel_parent(ctx, instruction), op, source)


def _fp_conversion(ctx: X86ISel, instruction: Operation) -> Value:
    source = instruction.operands[0].value
    typ, source_type = (g.value_type(instruction.results[0]), g.value_type(source))
    if (
        not isinstance(typ, VectorType)
        or not isinstance(source_type, VectorType)
        or typ.num_elements != source_type.num_elements
    ):
        raise ValueError("X86 vector conversion requires matching lane counts")
    vector_bits(source_type)
    block = isel_parent(ctx, instruction)
    src, dst = source_type.element_type, typ.element_type
    if (
        instruction.name is generic_ops.I_FPExt
        and src is typ_float
        and (dst is typ_double)
    ):
        return isel._register_move(
            ctx, block, vector_form(ctx, ins.I_CVTPS2PDrr), source
        )
    if (
        instruction.name is generic_ops.I_FPTrunc
        and src is typ_double
        and (dst is typ_float)
    ):
        return isel._register_move(
            ctx, block, vector_form(ctx, ins.I_CVTPD2PSrr), source
        )
    if instruction.name in (generic_ops.I_SIToFP, generic_ops.I_UIToFP):
        if src != IntegerType(32) or dst not in (typ_float, typ_double):
            raise ValueError(
                "X86 vector integer-to-float conversion requires i32 lanes"
            )
        convert = vector_form(
            ctx, ins.I_CVTDQ2PSrr if dst is typ_float else ins.I_CVTDQ2PDrr
        )
        if (
            instruction.name is generic_ops.I_SIToFP
            or instruction.props(generic_ops.CastProperties).flags & FLAG_NNEG
        ):
            return isel._register_move(ctx, block, convert, source)
        if X86Feature.FeatureAVX512 in ctx.policy.features and (
            ctx.zmm or X86Feature.FeatureVLX in ctx.policy.features
        ):
            op = ins.I_VCVTUDQ2PSZ128rr if dst is typ_float else ins.I_VCVTUDQ2PDZ128rr
            return isel._register_move(ctx, block, vector_form(ctx, op), source)
        if dst is typ_double:
            # Signed conversion is exact. Add 2^32 for lanes whose sign bit is set.
            high = _unary(ctx, block, ins.I_PSRLDri, source, 31)
            low: Value = source
            scale_bits = 0x41F0000000000000  # double 2^32
        else:
            # Both halves convert exactly, as does high*2^16. Only the final
            # addition rounds: converting signed i32 and adding 2^32 would
            # introduce double rounding for unsigned inputs near 2^31.
            high = _unary(ctx, block, ins.I_PSRLDri, source, 16)
            low = _binary(
                ctx,
                block,
                ins.I_ANDPSrr,
                source,
                _bits(ctx, 0xFFFF * sum(1 << (i * 32) for i in range(4))),
            )
            scale_bits = 0x47800000  # float 2^16
        high = isel._register_move(ctx, block, convert, high)
        low = isel._register_move(ctx, block, convert, low)
        width = element_bits(typ)
        scale = _bits(
            ctx, sum(scale_bits << (i * width) for i in range(typ.num_elements))
        )
        high = _binary(
            ctx,
            block,
            ins.I_MULPSrr if dst is typ_float else ins.I_MULPDrr,
            high,
            scale,
        )
        return _binary(
            ctx, block, ins.I_ADDPSrr if dst is typ_float else ins.I_ADDPDrr, low, high
        )
    if instruction.name in (generic_ops.I_FPToSI, generic_ops.I_FPToUI):
        if dst != IntegerType(32) or src not in (typ_float, typ_double):
            raise ValueError(
                "X86 vector float-to-integer conversion requires i32 lanes"
            )
        if instruction.name is generic_ops.I_FPToSI:
            op = ins.I_CVTTPS2DQrr if src is typ_float else ins.I_CVTTPD2DQrr
            return isel._register_move(ctx, block, vector_form(ctx, op), source)
        if X86Feature.FeatureAVX512 in ctx.policy.features and (
            ctx.zmm or X86Feature.FeatureVLX in ctx.policy.features
        ):
            op = (
                ins.I_VCVTTPS2UDQZ128rr if src is typ_float else ins.I_VCVTTPD2UDQZ128rr
            )
            return isel._register_move(ctx, block, vector_form(ctx, op), source)
        # A valid u32 result fits signed i64. SSE2 only has scalar conversion
        # to i64, so extract lanes and repack their low dwords. Mask even poison
        # results, whose high bits must not affect neighboring valid lanes.
        convert = ins.I_CVTTSS2SI64rr if src is typ_float else ins.I_CVTTSD2SI64rr
        result = _bits(ctx, 0)
        for i in range(typ.num_elements):
            lane = _shift(ctx, block, source, i * element_bits(source_type) // 8)
            integer = isel._register_move(ctx, block, convert, lane)
            lane = isel._register_move(ctx, block, ins.I_MOV64toPQIrr, integer)
            lane = _binary(ctx, block, ins.I_ANDPSrr, lane, _bits(ctx, 0xFFFFFFFF))
            result = _binary(
                ctx,
                block,
                ins.I_ORPSrr,
                result,
                _shift(ctx, block, lane, i * 4, left=True),
            )
        return result
    raise ValueError("Unsupported X86 vector floating-point conversion")


def _foldable_load(
    ctx: X86ISel,
    operand: Value,
    *,
    hoist_consumer: Operation | None = None,
    hoist_inputs: tuple[Value, ...] | None = None,
) -> tuple[Operation, AddressMatch] | None:
    """A load of a whole vector that the one instruction reading it can do.

    SSE requires a 16-byte aligned memory operand; the VEX forms, which AVX
    functions get, do not.
    """
    match = isel._match_load_address_operand(
        ctx, operand, hoist_consumer=hoist_consumer, hoist_inputs=hoist_inputs
    )
    if match is None:
        return None
    if (
        X86Feature.FeatureAVX not in ctx.policy.features
        and match[0].props(generic_ops.MemoryAccessProperties).align < 16
    ):
        return None
    return match


def _fold_rounding_load(
    ctx: X86ISel, call: Operation, width: int, immediate: int
) -> Value | None:
    """`roundps`/`roundpd` reading its whole source from memory, as LLVM
    folds it. The scalar forms are not folded: their memory form writes
    only the low lane, which makes it wait for the register's last writer;
    LLVM folds them only when optimizing for size."""
    (source,) = g.call_arguments(call)
    if vector_bits(g.value_type(source)) < 128:
        return None
    match = _foldable_load(ctx, source, hoist_consumer=call)
    if match is None:
        return None
    load, address = match
    op = vector_form(ctx, ins.I_ROUNDPSmi if width == 32 else ins.I_ROUNDPDmi)
    operation = new_mi_operation(
        op, isel_parent(ctx, call), op.properties_type(src2=immediate)
    )
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    isel._isel_address_op(ctx, operation, op.OP_src1, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def _fold_load(ctx: X86ISel, value: Operation, op: MIOperationName) -> Value | None:
    """`op` with its second operand read from memory, if a load folds there.

    Only whole registers: the memory operand reads 16 bytes, or 32 in the
    256-bit form. Commutative operations take a foldable first operand there
    as well.
    """
    commutative = (
        generic_ops.I_FAdd,
        generic_ops.I_FMul,
        generic_ops.I_Add,
        generic_ops.I_Mul,
        generic_ops.I_And,
        generic_ops.I_Or,
        generic_ops.I_Xor,
    )
    lhs, rhs = g.data_inputs(value)
    return _fold_binary_load(
        ctx, value, op, lhs, rhs, commutative=value.name in commutative
    )


def _fold_binary_load(
    ctx: X86ISel,
    value: Operation,
    op: MIOperationName,
    lhs: Value,
    rhs: Value,
    *,
    commutative: bool,
    memory_bits: int | None = None,
    hoist: bool = False,
) -> Value | None:
    """Fold a whole-register read into arithmetic, an intrinsic or comparison.

    Comparisons specify the input width: their logical result has i1 lanes,
    but the instruction still reads the complete source vector from memory.
    Set `hoist` for a pure consumer whose only ordered effect after folding
    is the original load.
    """
    memory_form = PACKED_MEMORY_FORMS.get(op)
    if memory_bits is None:
        memory_bits = vector_bits(g.value_type(value.results[0]))
    if memory_form is None or memory_bits < 128:
        return None
    memory_form = vector_form(ctx, memory_form)
    foldable = (
        partial(_foldable_load, hoist_consumer=value) if hoist else _foldable_load
    )
    lhs, match = isel._match_binary_load(
        ctx, lhs, rhs, commutative=commutative, foldable=foldable
    )
    if match is None:
        return None
    load, address = match
    operation = new_mi_operation(memory_form, isel_parent(ctx, value))
    isel._isel_state_op(
        ctx, operation, memory_form.OP_state, isel._state_input(ctx, load)
    )
    isel._isel_reg_op(ctx, operation, memory_form.OP_src1, lhs)
    isel._isel_address_op(ctx, operation, memory_form.OP_src2, address)
    isel_map_state(ctx, load, add_state_res(operation, memory_form.RES_state))
    return add_reg_res(operation, memory_form.RES_dst)


# Variable blends by lane width: SSE4.1 (mask in XMM0) and AVX forms, as
# LLVM selects them for VSELECT; the dword and qword ones read only each
# lane's sign bit.
_VARIABLE_BLENDS = {
    32: (ins.I_BLENDVPSrr0, ins.I_VBLENDVPSrrr),
    64: (ins.I_BLENDVPDrr0, ins.I_VBLENDVPDrrr),
}


def _blended_minmax(
    ctx: X86ISel, block: Block, mask: Value, true: Value, false: Value
) -> Value | None:
    """The bitwise expansion of an exact FP min/max select, still in XMM."""
    if not g.matches(mask, generic_ops.I_SExt):
        return None
    compare = g.input_value(mask, 0)
    if not g.matches(compare, generic_ops.I_FCmp):
        return None
    # Vector-mask lowering bitcasts the selected FP arms to integer lanes.
    if g.matches(true, generic_ops.I_BitCast):
        true = g.input_value(true, 0)
    if g.matches(false, generic_ops.I_BitCast):
        false = g.input_value(false, 0)
    typ = g.value_type(true)
    if (
        not isinstance(typ, VectorType)
        or typ.element_type not in (typ_float, typ_double)
        or g.value_type(false) != typ
    ):
        return None
    matched = minmax_operands(g.operation(compare), true, false)
    if matched is None:
        return None
    minimum, first, second = matched
    if typ.element_type is typ_float:
        op = ins.I_MINPSrr if minimum else ins.I_MAXPSrr
    else:
        op = ins.I_MINPDrr if minimum else ins.I_MAXPDrr
    return _binary(ctx, block, op, first, second)


def _blend(ctx: X86ISel, value: Operation) -> Value | None:
    """`(m & a) | (~m & b)` under a mask m as one blend: `blendvps` and
    `blendvpd` for dword and qword lanes, `pblendvb` otherwise, with
    SSE4.1, whose mask is XMM0, or their VEX forms with AVX."""
    features = ctx.policy.features
    typ = g.value_type(value.results[0])
    assert isinstance(typ, VectorType)
    legacy, vex = _VARIABLE_BLENDS.get(
        element_bits(typ), (ins.I_PBLENDVBrr0, ins.I_VPBLENDVBrrr)
    )
    x, y = g.data_inputs(value)
    for taken, other in ((x, y), (y, x)):
        if not (
            g.matches(taken, generic_ops.I_And) and g.matches(other, generic_ops.I_And)
        ):
            continue
        for m, a in (
            g.data_inputs(g.operation(taken)),
            g.data_inputs(g.operation(taken))[::-1],
        ):
            for not_m, b in (
                g.data_inputs(g.operation(other)),
                g.data_inputs(g.operation(other))[::-1],
            ):
                if complemented(not_m) is m and is_mask(m):
                    block = isel_parent(ctx, value)
                    minmax = _blended_minmax(ctx, block, m, a, b)
                    if minmax is not None:
                        return minmax
                    if X86Feature.FeatureSSE41 not in features:
                        return None
                    masked = _masked_blend(ctx, block, m, a, b, typ)
                    if masked is not None:
                        return masked
                    if ctx.zmm:
                        # No variable blend of ZMM registers takes lanes:
                        # the logic as it is, or `vpternlog`.
                        return None
                    if X86Feature.FeatureAVX in features:
                        op = vector_form(ctx, vex)
                        operation = new_mi_operation(op, block)
                        for spec, v in (
                            (op.OP_src1, b),
                            (op.OP_src2, a),
                            (op.OP_src3, m),
                        ):
                            isel._isel_reg_op(ctx, operation, spec, v)
                        return add_reg_res(operation, op.RES_dst)
                    op = legacy
                    operation = new_mi_operation(op, block)
                    for spec, v in ((op.OP_XMM0, m), (op.OP_src1, b), (op.OP_src2, a)):
                        isel._isel_reg_op(ctx, operation, spec, v)
                    return add_reg_res(operation, op.RES_dst)
    return None


def mask_group_register(ctx: X86ISel, value: Value) -> Value:
    """The mask register of the mask `value`, which `in_mask_register()` puts
    there: a compare's own, `kand`, `kandn`, `kor`, `kxor` and `knot` for
    logic, and the same register for a cast, which keeps the lanes' bits.
    Each is made once, in the block of its operation. Bits above the lanes
    are undefined; the blends and moves that read it do not look at them."""
    while (source := cast_of(value)) is not None:
        value = source
    compare = compare_of(value)
    if compare is not None:
        return compare_into_mask(ctx, compare)
    owner = g.operation(value)
    if constant_mask_bits(value) is not None:
        return mask_register(ctx, ctx.entry, value)
    known = ctx.mask_registers.get(owner)
    if known is not None:
        return known
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    suffix = "W" if typ.num_elements <= 16 else "D" if typ.num_elements <= 32 else "Q"
    block = isel_parent(ctx, owner)
    negated = complemented(value)
    if negated is not None:
        mask = isel._register_move(
            ctx,
            block,
            getattr(ins, f"I_KNOT{suffix}kk"),
            mask_group_register(ctx, negated),
        )
    else:
        a, b = g.data_inputs(owner)
        names: dict[OperationName, str] = {
            generic_ops.I_And: "KAND",
            generic_ops.I_Or: "KOR",
            generic_ops.I_Xor: "KXOR",
        }
        name = names[owner.name]
        if owner.name is generic_ops.I_And:
            if complemented(b) is not None:
                a, b = b, a
            if (kept := complemented(a)) is not None:
                name, a = "KANDN", kept
        op = getattr(ins, f"I_{name}{suffix}kk")
        first, second = (mask_group_register(ctx, v) for v in (a, b))
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_src1, first)
        add_reg_op(operation, op.OP_src2, second)
        mask = add_reg_res(operation, op.RES_dst)
    ctx.mask_registers[owner] = mask
    return mask


def _masked_lanes(ctx: X86ISel, value: Operation) -> Value | None:
    """`m & x` of a mask in a mask register: the zero-masking move of x, as
    `vmovdqa32 %zmm0, %zmm1 {%k1} {z}`."""
    typ = g.value_type(value.results[0])
    assert isinstance(typ, VectorType)
    a, b = g.data_inputs(value)
    for mask, lanes in ((a, b), (b, a)):
        if is_mask(lanes) or not in_mask_register(ctx, mask):
            continue
        name = {8: "VMOVDQU8", 16: "VMOVDQU16", 32: "VMOVDQA32", 64: "VMOVDQA64"}[
            element_bits(typ)
        ]
        op = getattr(ins, f"I_{name}{_evex_size(vector_bits(typ))}rrkz")
        operation = new_mi_operation(op, isel_parent(ctx, value))
        add_reg_op(operation, op.OP_mask, mask_group_register(ctx, mask))
        isel._isel_reg_op(ctx, operation, op.OP_src, lanes)
        return add_reg_res(operation, op.RES_dst)
    return None


def _masked_blend(
    ctx: X86ISel, block: Block, mask: Value, a: Value, b: Value, typ: VectorType
) -> Value | None:
    """`a` where `mask` is set, else `b`, as `vpblendm*` under a mask
    register, as LLVM selects such a select with AVX-512; None for a mask
    that does not live in one."""
    if not in_mask_register(ctx, mask):
        return None
    letter = {8: "B", 16: "W", 32: "D", 64: "Q"}[element_bits(typ)]
    op = getattr(ins, f"I_VPBLENDM{letter}{_evex_size(vector_bits(typ))}rrk")
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_mask, mask_group_register(ctx, mask))
    for spec, v in ((op.OP_src1, b), (op.OP_src2, a)):
        isel._isel_reg_op(ctx, operation, spec, v)
    return add_reg_res(operation, op.RES_dst)


def _blended_abs(ctx: X86ISel, value: Operation) -> Value | None:
    """`(x ^ s) - s` of qword lanes, s the sign `x >> 63` (how vector
    legalization expands `llvm.abs`), as `0 - x` and `x` blended on the
    sign bit of x by `blendvpd`, with SSE4.1, as LLVM's x86 `LowerABS()`
    has it."""
    if ctx.zmm or X86Feature.FeatureSSE41 not in ctx.policy.features:
        return None
    flipped, sign = g.data_inputs(value)
    if not (
        g.matches(flipped, generic_ops.I_Xor) and g.matches(sign, generic_ops.I_AShr)
    ):
        return None
    x, count = g.data_inputs(g.operation(sign))
    if _splat_lane(count) != 63 or sign not in g.data_inputs(g.operation(flipped)):
        return None
    if x not in g.data_inputs(g.operation(flipped)):
        return None
    block = isel_parent(ctx, value)
    zero = _lane_bits(ctx, 0)
    negated = _binary(ctx, block, ins.I_PSUBQrr, zero, x)
    if X86Feature.FeatureAVX in ctx.policy.features:
        op = vector_form(ctx, ins.I_VBLENDVPDrrr)
        operation = new_mi_operation(op, block)
        isel._isel_reg_op(ctx, operation, op.OP_src1, x)
        add_reg_op(operation, op.OP_src2, negated)
        isel._isel_reg_op(ctx, operation, op.OP_src3, x)
        return add_reg_res(operation, op.RES_dst)
    op = ins.I_BLENDVPDrr0
    # The allocator cannot give one value both XMM0 and the tied operand,
    # so the mask is a copy.
    mask = isel._register_move(ctx, block, ins.I_MOVAPSrr, x)
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_XMM0, mask)
    isel._isel_reg_op(ctx, operation, op.OP_src1, x)
    add_reg_op(operation, op.OP_src2, negated)
    return add_reg_res(operation, op.RES_dst)


_BOOLEAN_OPERATIONS = (generic_ops.I_And, generic_ops.I_Or, generic_ops.I_Xor)


def _boolean_table(name: OperationName, a: int, b: int) -> int:
    if name is generic_ops.I_And:
        return a & b
    if name is generic_ops.I_Or:
        return a | b
    assert name is generic_ops.I_Xor
    return a ^ b


def _ternary_logic(ctx: X86ISel, value: Operation) -> Value | None:
    """Fold two Boolean operations when a dying input can be the tied dst.

    Keep variable blends and ANDN ahead of this rule. Both folded operations
    must disappear, and a leaf must die here: otherwise a destination copy
    can erase the instruction saving. The truth table is independent of lane
    type; only AVX-512F+VL register forms are needed for XMM/YMM values.
    """
    block = value.block
    features = ctx.policy.features
    if (
        X86Feature.FeatureAVX512 not in features
        or (not ctx.zmm and X86Feature.FeatureVLX not in features)
        or value.name not in _BOOLEAN_OPERATIONS
    ):
        return None
    outer = g.data_inputs(value)
    for nested, other in (outer, outer[::-1]):
        if (
            not isinstance(nested.owner, Operation)
            or nested.owner.name not in _BOOLEAN_OPERATIONS
            or len(nested.uses) != 1
            or nested.owner.block is not block
        ):
            continue
        inner = nested.owner
        if any(in_mask_register(ctx, leaf) for leaf in g.data_inputs(inner)):
            continue  # A masked move, not logic on the mask's lanes.
        if all(value_block(leaf) is not block for leaf in g.data_inputs(inner)):
            continue  # Do not hide an operation placement can hoist out.
        leaves = (*g.data_inputs(inner), other)
        if len(set(leaves)) != 3:
            continue  # Leave two-input identities to ordinary simplification.
        # Constants cannot donate a register. An edge or any use outside the
        # folded tree means that the leaf remains live after this operation.
        for tied in leaves:
            if (
                g.payload(tied) is not tied
                or value_block(tied) is not block
                or not all(
                    isinstance(use, OpOperand) and use.owner in (inner, value)
                    for use in tied.uses
                )
            ):
                continue
            ordered = [tied, *(leaf for leaf in leaves if leaf is not tied)]
            # Preserve a foldable load as src3, the sole memory operand.
            # The access remains exactly one whole register; short vectors
            # must use the register form to avoid widening their read.
            match = None
            if vector_bits(g.value_type(value.results[0])) >= 128:
                for index in (2, 1):
                    if ordered[index] is tied:
                        continue
                    candidate = isel._match_load_address_operand(
                        ctx,
                        ordered[index],
                        hoist_consumer=value,
                        hoist_inputs=tuple(ordered),
                        absorbed=(inner,),
                    )
                    if candidate is not None:
                        ordered[index], ordered[2] = ordered[2], ordered[index]
                        match = candidate
                        break
            tables = dict(zip(ordered, (0xF0, 0xCC, 0xAA), strict=True))
            a, b, c = (tables[leaf] for leaf in leaves)
            immediate = _boolean_table(value.name, _boolean_table(inner.name, a, b), c)
            op = vector_form(
                ctx,
                ins.I_VPTERNLOGDZ128rri if match is None else ins.I_VPTERNLOGDZ128rmi,
            )
            operation = new_mi_operation(
                op, isel_parent(ctx, value), op.properties_type(src4=immediate)
            )
            if match is not None:
                load, _ = match
                isel._isel_state_op(
                    ctx, operation, op.OP_state, isel._state_input(ctx, load)
                )
            for spec, leaf in zip((op.OP_src1, op.OP_src2), ordered[:2], strict=True):
                isel._isel_reg_op(ctx, operation, spec, leaf)
            if match is None:
                isel._isel_reg_op(ctx, operation, op.OP_src3, ordered[2])
            else:
                load, address = match
                isel._isel_address_op(ctx, operation, op.OP_src3, address)
                isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
            return add_reg_res(operation, op.RES_dst)
    return None


def select_value(ctx: X86ISel, value: Operation) -> Value | Forward | None:
    if value.name is generic_ops.I_BitCast and (
        isinstance(g.value_type(value.results[0]), VectorType)
        or isinstance(g.value_type(value.operands[0].value), VectorType)
    ):
        return _bitcast(ctx, value)
    if value.name is generic_ops.I_ExtractElement:
        return _extract(ctx, value)
    typ = g.value_type(value.results[0])
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    if value.name in (
        generic_ops.I_SExt,
        generic_ops.I_Trunc,
        generic_ops.I_And,
        generic_ops.I_Or,
        generic_ops.I_Xor,
    ) and in_mask_register(ctx, value.results[0]):
        # Its lanes, for a reader that cannot take the mask register.
        form = _MASK_UNPACK[element_bits(typ), max(vector_bits(typ), 128)]
        mask = mask_group_register(ctx, value.results[0])
        return isel._register_move(ctx, isel_parent(ctx, value), form, mask)
    if value.name is generic_ops.I_Freeze:
        # Undef lanes are materialized as zero, so forwarding is stable.
        return Forward(value.operands[0].value)
    if value.name is generic_ops.I_InsertElement:
        return _insert(ctx, value)
    if value.name is generic_ops.I_ShuffleVector:
        return _shuffle(ctx, value)
    if value.name in (
        generic_ops.I_SIToFP,
        generic_ops.I_UIToFP,
        generic_ops.I_FPToSI,
        generic_ops.I_FPToUI,
        generic_ops.I_FPExt,
        generic_ops.I_FPTrunc,
    ):
        return _fp_conversion(ctx, value)
    if value.name in (
        generic_ops.I_Trunc,
        generic_ops.I_ZExt,
        generic_ops.I_SExt,
        I_ZExtInReg,
        I_SExtInReg,
    ):
        return _integer_cast(ctx, value)
    if value.name in (generic_ops.I_Shl, generic_ops.I_LShr, generic_ops.I_AShr):
        return _packed_shift(ctx, value)
    if value.name is generic_ops.I_Mul and element_bits(typ) in (8, 32, 64):
        return _multiply(ctx, value)
    if value.name is generic_ops.I_FNeg:
        return _sign(
            ctx, isel_parent(ctx, value), value.operands[0].value, absolute=False
        )
    if value.name in (
        generic_ops.I_SDiv,
        generic_ops.I_UDiv,
        generic_ops.I_SRem,
        generic_ops.I_URem,
    ):
        return None  # Select value and state together in the main selector.
    if value.name in (
        generic_ops.I_AShr,
        generic_ops.I_Add,
        generic_ops.I_And,
        generic_ops.I_FAdd,
        generic_ops.I_FDiv,
        generic_ops.I_FMul,
        generic_ops.I_FRem,
        generic_ops.I_FSub,
        generic_ops.I_LShr,
        generic_ops.I_Mul,
        generic_ops.I_Or,
        generic_ops.I_SDiv,
        generic_ops.I_SRem,
        generic_ops.I_Shl,
        generic_ops.I_Sub,
        generic_ops.I_UDiv,
        generic_ops.I_URem,
        generic_ops.I_Xor,
    ):
        width = element_bits(typ)
        floating: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
            generic_ops.I_FAdd: (ins.I_ADDPSrr, ins.I_ADDPDrr),
            generic_ops.I_FSub: (ins.I_SUBPSrr, ins.I_SUBPDrr),
            generic_ops.I_FMul: (ins.I_MULPSrr, ins.I_MULPDrr),
            generic_ops.I_FDiv: (ins.I_DIVPSrr, ins.I_DIVPDrr),
        }
        bitwise: dict[OperationName, MIOperationName] = {
            generic_ops.I_And: ins.I_ANDPSrr,
            generic_ops.I_Or: ins.I_ORPSrr,
            generic_ops.I_Xor: ins.I_XORPSrr,
        }
        integer: dict[OperationName, tuple[MIOperationName, ...]] = {
            generic_ops.I_Add: (
                ins.I_PADDBrr,
                ins.I_PADDWrr,
                ins.I_PADDDrr,
                ins.I_PADDQrr,
            ),
            generic_ops.I_Sub: (
                ins.I_PSUBBrr,
                ins.I_PSUBWrr,
                ins.I_PSUBDrr,
                ins.I_PSUBQrr,
            ),
        }
        if value.name in floating:
            op = floating[value.name][width == 64]
        elif value.name in bitwise:
            op = bitwise[value.name]
        elif value.name in integer:
            op = integer[value.name][(8, 16, 32, 64).index(width)]
        elif value.name is generic_ops.I_Mul and width == 16:
            op = ins.I_PMULLWrr
        else:
            raise ValueError(
                f"Unsupported X86 vector arithmetic: {type(value).__name__}"
            )
        if value.name is generic_ops.I_Or:
            blended = _blend(ctx, value)
            if blended is not None:
                return blended
        if value.name is generic_ops.I_Sub and width == 64:
            absolute = _blended_abs(ctx, value)
            if absolute is not None:
                return absolute
        if value.name is generic_ops.I_And:
            masked = _masked_lanes(ctx, value)
            if masked is not None:
                return masked
            # `~m & b`, as blends of masks have it, is one andnps.
            a, b = g.data_inputs(value)
            for negated, other in ((a, b), (b, a)):
                inner = complemented(negated)
                if inner is not None:
                    return _binary(
                        ctx, isel_parent(ctx, value), ins.I_ANDNPSrr, inner, other
                    )
        ternary = _ternary_logic(ctx, value)
        if ternary is not None:
            return ternary
        if value.name is generic_ops.I_Add and width == 32:
            accumulated = _word_product_sum(ctx, value)
            if accumulated is not None:
                return accumulated
        folded = _fold_load(ctx, value, op)
        if folded is not None:
            return folded
        return _binary(
            ctx,
            isel_parent(ctx, value),
            op,
            value.operands[0].value,
            value.operands[1].value,
        )
    if value.name in (generic_ops.I_Load, generic_ops.I_BuiltinCall):
        return None  # Shared state/CFG handling in the main selector.
    raise ValueError(f"Unsupported X86 vector operation: {type(value).__name__}")
