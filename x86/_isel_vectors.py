"""SSE2 selection for fixed vectors of 32, 64, or 128 bits.

The low bits of an XMM value hold the LLVM lanes in memory order. Unused high
bits are unspecified. Memory accesses use exactly the LLVM size, even when the
register is larger. Lane indices must be constants; general shuffles have a
shift/mask fallback, with single-instruction paths for common 32/64-bit cases.
"""

from __future__ import annotations

from ir.ir import Block, BlockArgument, Operation, OperationName, Value
from isel import generic as g
from isel import generic_ops
from isel.isel import Forward, isel_map_state, isel_parent
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantFP,
    ConstantVector,
)
from llvm_ir.instructions import FLAG_NNEG
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mioperation import MIOperationName, new_mi_operation
from x86 import isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.isel_context import X86ISel
from x86.vector import element_bits, lane_index, vector_bits

from ._isel_address import AddressMatch
from .instruction_lists import FMA_FORMS, PACKED_MEMORY_FORMS
from .operands import add_reg_op, add_reg_res, add_state_res


def _unary(
    ctx: X86ISel,
    block: Block,
    op: MIOperationName,
    value: g.SourceValue,
    immediate: int | None = None,
) -> Value:
    properties = None if immediate is None else op.properties_type(src2=immediate)
    operation = new_mi_operation(op, block, properties)
    spec = (
        op.OP_src
        if op in (ins.I_SQRTPSr, ins.I_SQRTPDr, ins.I_MOVDDUPrr)
        else op.OP_src1
    )
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, spec, value)
    else:
        isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _binary(
    ctx: X86ISel,
    block: Block,
    op: MIOperationName,
    a: g.SourceValue,
    b: g.SourceValue,
    immediate: int | None = None,
) -> Value:
    properties = None if immediate is None else op.properties_type(src3=immediate)
    operation = new_mi_operation(op, block, properties)
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    return add_reg_res(operation, op.RES_dst)


def _bits(ctx: X86ISel, bits: int) -> Value:
    """Materialize all 128 bits without a constant pool or ISA beyond SSE2."""
    lo, hi = bits & ((1 << 64) - 1), bits >> 64
    low = isel._register_move(
        ctx, ctx.entry, ins.I_MOV64toPQIrr, isel._isel_int_constant(ctx, lo, 64)
    )
    if not hi:
        return low  # MOVQ from a GPR zeros the upper 64 bits.
    high = (
        low
        if lo == hi
        else isel._register_move(
            ctx, ctx.entry, ins.I_MOV64toPQIrr, isel._isel_int_constant(ctx, hi, 64)
        )
    )
    return _binary(ctx, ctx.entry, ins.I_PUNPCKLQDQrr, low, high)


def _constant(ctx: X86ISel, value: g.SourceValue) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if isinstance(g.payload(value), ConstantAggregateZero) or g.is_undef_or_poison(
        value
    ):
        return _bits(ctx, 0)
    assert isinstance(g.payload(value), ConstantVector)
    if isinstance(typ.element_type, PointerType):
        # Select each address normally so symbols retain their relocations.
        lanes = [
            isel._register_move(ctx, ctx.entry, ins.I_MOV64toPQIrr, element)
            for element in g.data_inputs(value)
        ]
        return (
            lanes[0]
            if len(lanes) == 1
            else _binary(ctx, ctx.entry, ins.I_PUNPCKLQDQrr, lanes[0], lanes[1])
        )
    width = element_bits(typ)
    bits = 0
    for lane, element in enumerate(g.data_inputs(value)):
        if isinstance(g.payload(element), ConstantFP):
            raw = g.attr(element, "bits")
        elif g.int_constant(element) is not None:
            raw = g.attr(element, "value")
        elif g.is_undef_or_poison(element):
            raw = 0
        else:
            raise ValueError("Unsupported vector constant element")
        bits |= (raw & ((1 << width) - 1)) << (lane * width)
    return _bits(ctx, bits)


def _index(instruction: g.SourceValue) -> int | None:
    index = g.input_value(instruction, -1)
    if g.int_constant(index) is None:
        raise ValueError("X86 vector lane indices must be constant")
    typ = g.value_type(g.input_value(instruction, 0))
    assert isinstance(typ, VectorType)
    number = g.attr(index, "value") & ((1 << g.integer_bits(index)) - 1)
    return number if number < typ.num_elements else None


def _shift(
    ctx: X86ISel,
    block: Block,
    value: g.SourceValue,
    count: int,
    *,
    left: bool = False,
) -> g.SourceValue:
    if not count:
        return value
    return _unary(ctx, block, ins.I_PSLLDQri if left else ins.I_PSRLDQri, value, count)


def _extract(ctx: X86ISel, instruction: g.SourceValue) -> Value | Forward:
    source = g.input_value(instruction, 0)
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    index = _index(instruction)
    block = isel_parent(ctx, instruction)
    value = (
        _bits(ctx, 0)
        if index is None
        else _shift(ctx, block, source, index * element_bits(typ) // 8)
    )
    if typ.element_type in (typ_float, typ_double):
        return value if g.is_selected(value, ctx.function) else Forward(value)
    op = ins.I_MOVPQIto64rr if element_bits(typ) == 64 else ins.I_MOVPDI2DIrr
    return isel._register_move(ctx, block, op, value)


def _insert(ctx: X86ISel, instruction: g.SourceValue) -> Value | Forward:
    source, scalar, _ = g.data_inputs(instruction)
    typ = g.value_type(instruction)
    assert isinstance(typ, VectorType)
    index = _index(instruction)
    if index is None:
        return _bits(ctx, 0)
    width = element_bits(typ)
    block = isel_parent(ctx, instruction)
    value: g.SourceValue = scalar
    if isinstance(typ.element_type, (IntegerType, PointerType)):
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


def _shuffle(ctx: X86ISel, instruction: g.SourceValue) -> Value | Forward:
    a, b = g.data_inputs(instruction)[:2]
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    width = element_bits(typ)
    mask = g.vector_mask(instruction)
    assert mask is not None
    block = isel_parent(ctx, instruction)
    choices = [
        (a if i < typ.num_elements else b, i % typ.num_elements)
        for i in (0 if lane is None else lane for lane in mask)
    ]
    if width == 64 and len(choices) == 2:
        (first, i), (second, j) = choices
        if (
            first is second
            and i == j == 0
            and X86Feature.FeatureSSE3 in ctx.policy.features
        ):
            # A double loaded with movddup is repeated in both lanes already.
            if g.matches(first, generic_ops.I_InsertElement):
                element = g.input_value(first, 1)
                if g.matches(element, generic_ops.I_Load) and isel.splatted_load(
                    ctx, g.operation(element)
                ):
                    return Forward(element)
            # Unlike SHUFPD, not tied to an input that may live on.
            return _unary(ctx, block, ins.I_MOVDDUPrr, first)
        return _binary(ctx, block, ins.I_SHUFPDrri, first, second, i | j << 1)
    if width == 32 and len(choices) == 4:
        immediate = sum(lane << (i * 2) for i, (_, lane) in enumerate(choices))
        if all(value is choices[0][0] for value, _ in choices):
            return _unary(ctx, block, ins.I_PSHUFDri, choices[0][0], immediate)
        if choices[0][0] is choices[1][0] and choices[2][0] is choices[3][0]:
            return _binary(
                ctx, block, ins.I_SHUFPSrri, choices[0][0], choices[2][0], immediate
            )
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


def _sign(ctx: X86ISel, block: Block, value: g.SourceValue, *, absolute: bool) -> Value:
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


def _integer_cast(ctx: X86ISel, instruction: g.SourceValue) -> Value | Forward:
    source = g.input_value(instruction, 0)
    typ, source_type = (g.value_type(instruction), g.value_type(source))
    assert isinstance(typ, VectorType) and isinstance(source_type, VectorType)
    if (
        not isinstance(typ.element_type, IntegerType)
        or not isinstance(source_type.element_type, IntegerType)
        or typ.num_elements != source_type.num_elements
    ):
        raise ValueError("Unsupported X86 vector integer cast")
    vector_bits(source_type)
    width, target_width = element_bits(source_type), element_bits(typ)
    block = isel_parent(ctx, instruction)
    result: g.SourceValue = source
    while width > target_width:
        if width == 64:
            # Gather low dwords from the two qwords into the low half.
            result = _unary(ctx, block, ins.I_PSHUFDri, result, 0x88)
        else:
            # Make each truncated lane a representable signed input to PACKSS.
            # Saturation then preserves every bit, including the new sign bit.
            shift, sign, pack = (
                (ins.I_PSLLDri, ins.I_PSRADri, ins.I_PACKSSDWrr)
                if width == 32
                else (ins.I_PSLLWri, ins.I_PSRAWri, ins.I_PACKSSWBrr)
            )
            result = _unary(ctx, block, shift, result, width // 2)
            result = _unary(ctx, block, sign, result, width // 2)
            result = _binary(ctx, block, pack, result, result)
        width //= 2
    while width < target_width:
        zero = _bits(ctx, 0)
        high = zero
        if g.matches(instruction, generic_ops.I_SExt):
            compare = {8: ins.I_PCMPGTBrr, 16: ins.I_PCMPGTWrr, 32: ins.I_PCMPGTDrr}
            high = _binary(ctx, block, compare[width], zero, result)
        unpack = {8: ins.I_PUNPCKLBWrr, 16: ins.I_PUNPCKLWDrr, 32: ins.I_PUNPCKLDQrr}
        result = _binary(ctx, block, unpack[width], result, high)
        width *= 2
    return result if g.is_selected(result, ctx.function) else Forward(result)


def _multiply(ctx: X86ISel, instruction: g.SourceValue) -> Value:
    block = isel_parent(ctx, instruction)
    a, b = g.data_inputs(instruction)
    even = _binary(ctx, block, ins.I_PMULUDQrr, a, b)
    typ = g.value_type(instruction)
    assert isinstance(typ, VectorType)
    if element_bits(typ) == 64:
        # (a0 + a1*2^32)(b0 + b1*2^32) modulo 2^64 needs the low
        # product plus both cross products; the high-high term disappears.
        high_a = _unary(ctx, block, ins.I_PSRLQri, a, 32)
        high_b = _unary(ctx, block, ins.I_PSRLQri, b, 32)
        ab = _binary(ctx, block, ins.I_PMULUDQrr, a, high_b)
        ba = _binary(ctx, block, ins.I_PMULUDQrr, high_a, b)
        cross = _binary(ctx, block, ins.I_PADDQrr, ab, ba)
        cross = _unary(ctx, block, ins.I_PSLLQri, cross, 32)
        return _binary(ctx, block, ins.I_PADDQrr, even, cross)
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


def _packed_shift(ctx: X86ISel, instruction: g.SourceValue) -> Value:
    typ = g.value_type(instruction)
    assert isinstance(typ, VectorType)
    width = element_bits(typ)
    source, counts = g.data_inputs(instruction)
    if isinstance(g.payload(counts), ConstantAggregateZero):
        count = 0
    elif isinstance(g.payload(counts), ConstantVector) and all(
        g.int_constant(lane) is not None for lane in g.data_inputs(g.payload(counts))
    ):
        amounts = {
            lane_index(g.payload(lane))
            for lane in g.data_inputs(g.payload(counts))
            if g.int_constant(lane) is not None
        }
        if len(amounts) != 1:
            raise ValueError(
                "X86 packed shifts currently require a constant splat count"
            )
        count = amounts.pop()
    else:
        raise ValueError("X86 packed shifts currently require a constant splat count")
    ops: dict[OperationName, dict[int, MIOperationName]] = {
        generic_ops.I_Shl: {16: ins.I_PSLLWri, 32: ins.I_PSLLDri, 64: ins.I_PSLLQri},
        generic_ops.I_LShr: {16: ins.I_PSRLWri, 32: ins.I_PSRLDri, 64: ins.I_PSRLQri},
        generic_ops.I_AShr: {16: ins.I_PSRAWri, 32: ins.I_PSRADri},
    }
    op = ops[g.operation(instruction).name].get(width)
    if op is None:
        raise ValueError("Unsupported X86 packed shift lane width")
    # An oversized LLVM shift is poison; any concrete result is permissible.
    return _unary(ctx, isel_parent(ctx, instruction), op, source, min(count, width))


def _integer_reduce(ctx: X86ISel, call: g.SourceValue, name: str) -> Value:
    if (
        len(g.call_arguments(call)) != 1
        or g.attr(call, "function_type").variable_arguments
    ):
        raise ValueError(f"Invalid vector reduction: {name}")
    source = g.call_arguments(call)[0]
    typ = g.value_type(source)
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        raise ValueError(f"Invalid vector reduction: {name}")
    vector_bits(typ)
    width = element_bits(typ)
    base = name.removeprefix("Nativevector.reduce.").removesuffix(
        f".v{typ.num_elements}i{width}"
    )
    if (
        g.value_type(call) != typ.element_type
        or name != f"Nativevector.reduce.{base}.v{typ.num_elements}i{width}"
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
    result: g.SourceValue = source
    lanes = typ.num_elements
    while lanes > 1:
        lanes //= 2
        result = _binary(
            ctx, block, op, result, _shift(ctx, block, result, lanes * width // 8)
        )
    move = ins.I_MOVPQIto64rr if width == 64 else ins.I_MOVPDI2DIrr
    return isel._register_move(ctx, block, move, result)


def select_constant_divrem(
    ctx: X86ISel,
    instruction: g.SourceValue,
) -> Value:
    """Expand nonzero constant divisors lane-wise using scalar magic division.

    SSE2 has no packed integer divide. Reusing the scalar expansion provides a
    bounded fallback without trapping instructions; packed multiply-high
    sequences can replace this later. The caller forwards the state chain.
    """
    typ = g.value_type(instruction)
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    width = element_bits(typ)
    source, divisors = g.data_inputs(instruction)
    if (
        width not in (32, 64)
        or not isinstance(typ.element_type, IntegerType)
        or (not isinstance(g.payload(divisors), ConstantVector))
        or (
            not all(
                g.int_constant(lane) is not None and g.attr(lane, "value")
                for lane in g.data_inputs(g.payload(divisors))
            )
        )
    ):
        raise ValueError(
            "X86 vector division requires nonzero constant i32/i64 divisors"
        )
    signed = g.matches(instruction, generic_ops.I_SDiv) or g.matches(
        instruction, generic_ops.I_SRem
    )
    block = isel_parent(ctx, instruction)
    extract = ins.I_MOVPQIto64rr if width == 64 else ins.I_MOVPDI2DIrr
    insert = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
    result = _bits(ctx, 0)
    for i, divisor in enumerate(g.data_inputs(g.payload(divisors))):
        assert g.int_constant(divisor) is not None
        scalar = isel._register_move(
            ctx, block, extract, _shift(ctx, block, source, i * width // 8)
        )
        scalar = isel._divide_by_constant(
            ctx,
            block,
            scalar,
            width,
            g.attr(divisor, "value") if signed else lane_index(g.payload(divisor)),
            signed=signed,
            remainder=g.matches(instruction, generic_ops.I_SRem)
            or g.matches(instruction, generic_ops.I_URem),
        )
        lane = isel._register_move(ctx, block, insert, scalar)
        result = _binary(
            ctx,
            block,
            ins.I_ORPSrr,
            result,
            _shift(ctx, block, lane, i * width // 8, left=True),
        )
    return result


def select_intrinsic(ctx: X86ISel, call: Operation, name: str) -> Value | None:
    if any(
        name.startswith(f"Nativevector.reduce.{op}.")
        for op in ("add", "xor", "and", "or")
    ):
        return _integer_reduce(ctx, call, name)
    typ = g.value_type(call)
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    width = element_bits(typ)
    if typ.element_type not in (typ_float, typ_double):
        return None
    suffix = f"v{typ.num_elements}f{width}"
    base = name.removeprefix("llvm.").removesuffix(f".{suffix}")
    if name != f"llvm.{base}.{suffix}" or base not in ("sqrt", "fabs", "fmuladd"):
        return None
    if (
        len(g.call_arguments(call)) != (3 if base == "fmuladd" else 1)
        or any(g.value_type(arg) != typ for arg in g.call_arguments(call))
        or g.attr(call, "function_type").variable_arguments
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
    # fmuladd permits separate rounding; Nativefma does not and is unsupported.
    a, b, c = g.call_arguments(call)
    if X86Feature.FeatureFMA in ctx.policy.features:
        a, b, negated = isel.fmuladd_factors(call)
        op, addend_form, factor_form = FMA_FORMS["PS" if width == 32 else "PD", negated]
        if vector_bits(typ) == 128:
            folded = isel.isel_fmuladd_load(
                ctx,
                block,
                (addend_form, factor_form),
                (a, b, c),
                lambda value: _foldable_load(ctx, value),
            )
            if folded is not None:
                return folded
        operation = new_mi_operation(op, block)
        for spec, value in ((op.OP_src1, a), (op.OP_src2, b), (op.OP_src3, c)):
            isel._isel_reg_op(ctx, operation, spec, value)
        return add_reg_res(operation, op.RES_dst)
    product = _binary(ctx, block, ins.I_MULPSrr if width == 32 else ins.I_MULPDrr, a, b)
    return _binary(
        ctx, block, ins.I_ADDPSrr if width == 32 else ins.I_ADDPDrr, product, c
    )


def _bitcast(ctx: X86ISel, instruction: g.SourceValue) -> Value | Forward:
    source = g.input_value(instruction, 0)
    source_type, target_type = (g.value_type(source), g.value_type(instruction))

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


def _fp_conversion(ctx: X86ISel, instruction: g.SourceValue) -> Value:
    source = g.input_value(instruction, 0)
    typ, source_type = (g.value_type(instruction), g.value_type(source))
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
        g.matches(instruction, generic_ops.I_FPExt)
        and src is typ_float
        and (dst is typ_double)
    ):
        return isel._register_move(ctx, block, ins.I_CVTPS2PDrr, source)
    if (
        g.matches(instruction, generic_ops.I_FPTrunc)
        and src is typ_double
        and (dst is typ_float)
    ):
        return isel._register_move(ctx, block, ins.I_CVTPD2PSrr, source)
    if g.matches(instruction, generic_ops.I_SIToFP) or g.matches(
        instruction, generic_ops.I_UIToFP
    ):
        if src != IntegerType(32) or dst not in (typ_float, typ_double):
            raise ValueError(
                "X86 vector integer-to-float conversion requires i32 lanes"
            )
        convert = ins.I_CVTDQ2PSrr if dst is typ_float else ins.I_CVTDQ2PDrr
        if (
            g.matches(instruction, generic_ops.I_SIToFP)
            or g.attr(instruction, "flags") & FLAG_NNEG
        ):
            return isel._register_move(ctx, block, convert, source)
        if dst is typ_double:
            # Signed conversion is exact. Add 2^32 for lanes whose sign bit is set.
            high = _unary(ctx, block, ins.I_PSRLDri, source, 31)
            low: g.SourceValue = source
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
    if g.matches(instruction, generic_ops.I_FPToSI) or g.matches(
        instruction, generic_ops.I_FPToUI
    ):
        if dst != IntegerType(32) or src not in (typ_float, typ_double):
            raise ValueError(
                "X86 vector float-to-integer conversion requires i32 lanes"
            )
        if g.matches(instruction, generic_ops.I_FPToSI):
            op = ins.I_CVTTPS2DQrr if src is typ_float else ins.I_CVTTPD2DQrr
            return isel._register_move(ctx, block, op, source)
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
    ctx: X86ISel, operand: Value
) -> tuple[Operation, AddressMatch] | None:
    """A load of a whole vector that the one instruction reading it can do.

    SSE requires a 16-byte aligned memory operand; the VEX forms, which AVX
    functions get, do not.
    """
    match = isel._match_load_address_operand(ctx, operand)
    if match is None:
        return None
    if (
        X86Feature.FeatureAVX not in ctx.policy.features
        and g.attr(match[0], "align") < 16
    ):
        return None
    return match


def _fold_load(
    ctx: X86ISel, value: Value | Operation, op: MIOperationName
) -> Value | None:
    """`op` with its second operand read from memory, if a load folds there.

    Only 128-bit vectors: the memory operand reads 16 bytes. Commutative
    operations take a foldable first operand there as well.
    """
    memory_form = PACKED_MEMORY_FORMS.get(op)
    if memory_form is None or vector_bits(g.value_type(value)) != 128:
        return None
    lhs, rhs = g.data_inputs(value)
    match = _foldable_load(ctx, rhs)
    commutative = (
        generic_ops.I_FAdd,
        generic_ops.I_FMul,
        generic_ops.I_Add,
        generic_ops.I_Mul,
        generic_ops.I_And,
        generic_ops.I_Or,
        generic_ops.I_Xor,
    )
    if match is None and g.opcode(value) in commutative:
        match = _foldable_load(ctx, lhs)
        lhs, rhs = rhs, lhs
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


def select_value(ctx: X86ISel, value: g.SourceValue) -> Value | Forward | None:
    if g.matches(value, generic_ops.I_BitCast) and (
        isinstance(g.value_type(value), VectorType)
        or isinstance(g.value_type(g.input_value(value, 0)), VectorType)
    ):
        return _bitcast(ctx, value)
    if g.matches(value, generic_ops.I_ExtractElement):
        return _extract(ctx, value)
    typ = g.value_type(value)
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    if isinstance(
        g.payload(value), (ConstantVector, ConstantAggregateZero)
    ) or g.is_undef_or_poison(value):
        return _constant(ctx, value)
    if g.matches(value, generic_ops.I_Freeze):
        # Undef lanes are materialized as zero, so forwarding is stable.
        return Forward(g.input_value(value, 0))
    if g.matches(value, generic_ops.I_InsertElement):
        return _insert(ctx, value)
    if g.matches(value, generic_ops.I_ShuffleVector):
        return _shuffle(ctx, value)
    if (
        g.matches(value, generic_ops.I_SIToFP)
        or g.matches(value, generic_ops.I_UIToFP)
        or g.matches(value, generic_ops.I_FPToSI)
        or g.matches(value, generic_ops.I_FPToUI)
        or g.matches(value, generic_ops.I_FPExt)
        or g.matches(value, generic_ops.I_FPTrunc)
    ):
        return _fp_conversion(ctx, value)
    if (
        g.matches(value, generic_ops.I_Trunc)
        or g.matches(value, generic_ops.I_ZExt)
        or g.matches(value, generic_ops.I_SExt)
    ):
        return _integer_cast(ctx, value)
    if (
        g.matches(value, generic_ops.I_Shl)
        or g.matches(value, generic_ops.I_LShr)
        or g.matches(value, generic_ops.I_AShr)
    ):
        return _packed_shift(ctx, value)
    if g.matches(value, generic_ops.I_Mul) and element_bits(typ) in (32, 64):
        return _multiply(ctx, value)
    if g.matches(value, generic_ops.I_FNeg):
        return _sign(
            ctx, isel_parent(ctx, value), g.input_value(value, 0), absolute=False
        )
    if (
        g.matches(value, generic_ops.I_SDiv)
        or g.matches(value, generic_ops.I_UDiv)
        or g.matches(value, generic_ops.I_SRem)
        or g.matches(value, generic_ops.I_URem)
    ):
        return None  # Select value and state together in the main selector.
    if g.matches(
        value,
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
        floating = {
            generic_ops.I_FAdd: (ins.I_ADDPSrr, ins.I_ADDPDrr),
            generic_ops.I_FSub: (ins.I_SUBPSrr, ins.I_SUBPDrr),
            generic_ops.I_FMul: (ins.I_MULPSrr, ins.I_MULPDrr),
            generic_ops.I_FDiv: (ins.I_DIVPSrr, ins.I_DIVPDrr),
        }
        bitwise = {
            generic_ops.I_And: ins.I_ANDPSrr,
            generic_ops.I_Or: ins.I_ORPSrr,
            generic_ops.I_Xor: ins.I_XORPSrr,
        }
        integer = {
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
        if g.opcode(value) in floating:
            op = floating[g.operation(value).name][width == 64]
        elif g.opcode(value) in bitwise:
            op = bitwise[g.operation(value).name]
        elif g.opcode(value) in integer:
            op = integer[g.operation(value).name][(8, 16, 32, 64).index(width)]
        elif g.matches(value, generic_ops.I_Mul) and width == 16:
            op = ins.I_PMULLWrr
        else:
            raise ValueError(
                f"Unsupported X86 vector arithmetic: {type(value).__name__}"
            )
        folded = _fold_load(ctx, value, op)
        if folded is not None:
            return folded
        return _binary(
            ctx,
            isel_parent(ctx, value),
            op,
            g.input_value(value, 0),
            g.input_value(value, 1),
        )
    if (
        isinstance(value, BlockArgument)
        or g.matches(value, generic_ops.I_Load)
        or g.matches(value, generic_ops.I_Call)
    ):
        return None  # Shared state/CFG handling in the main selector.
    raise ValueError(f"Unsupported X86 vector operation: {type(value).__name__}")
