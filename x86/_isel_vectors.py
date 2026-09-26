"""SSE2 selection for fixed vectors of 32, 64, or 128 bits.

The low bits of an XMM value hold the LLVM lanes in memory order. Unused high
bits are unspecified. Memory accesses use exactly the LLVM size, even when the
register is larger. Lane indices must be constants; general shuffles have a
shift/mask fallback, with single-instruction paths for common 32/64-bit cases.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel.isel import Forward, ISelContext, isel_parent, new_mi_operation
from llvm_ir import instructions as llvm
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_double, typ_float
from llvm_ir.values import Value as LLVMValue
from mir.mioperation import MIOperationName
from x86 import isel
from x86.gen import instructions as ins
from x86.vector import element_bits, lane_index, vector_bits


def _unary(
    ctx: ISelContext,
    block: Block,
    op: MIOperationName,
    value: Value | LLVMValue,
    immediate: int | None = None,
) -> Value:
    properties = None if immediate is None else op.properties_type(src2=immediate)
    operation = new_mi_operation(op, block, properties)
    spec = op.OP_src if op in (ins.I_SQRTPSr, ins.I_SQRTPDr) else op.OP_src1
    if isinstance(value, LLVMValue):
        isel._isel_reg_op(ctx, operation, spec, value)
    else:
        isel.add_reg_op(operation, spec, value)
    return isel.add_reg_res(operation, op.RES_dst)


def _binary(
    ctx: ISelContext,
    block: Block,
    op: MIOperationName,
    a: Value | LLVMValue,
    b: Value | LLVMValue,
    immediate: int | None = None,
) -> Value:
    properties = None if immediate is None else op.properties_type(src3=immediate)
    operation = new_mi_operation(op, block, properties)
    for spec, value in ((op.OP_src1, a), (op.OP_src2, b)):
        if isinstance(value, LLVMValue):
            isel._isel_reg_op(ctx, operation, spec, value)
        else:
            isel.add_reg_op(operation, spec, value)
    return isel.add_reg_res(operation, op.RES_dst)


def _bits(ctx: ISelContext, bits: int) -> Value:
    """Materialize all 128 bits without a constant pool or ISA beyond SSE2."""
    lo, hi = bits & ((1 << 64) - 1), bits >> 64
    low = isel._register_move(
        ctx, ctx.entry, ins.I_MOV64toPQIrr, isel._isel_constant(ctx, lo, 64)
    )
    if not hi:
        return low  # MOVQ from a GPR zeros the upper 64 bits.
    high = (
        low
        if lo == hi
        else isel._register_move(
            ctx, ctx.entry, ins.I_MOV64toPQIrr, isel._isel_constant(ctx, hi, 64)
        )
    )
    return _binary(ctx, ctx.entry, ins.I_PUNPCKLQDQrr, low, high)


def _constant(ctx: ISelContext, value: LLVMValue) -> Value:
    typ = value.type
    assert isinstance(typ, VectorType)
    if isinstance(value, (ConstantAggregateZero, UndefValue)):
        return _bits(ctx, 0)
    assert isinstance(value, ConstantVector)
    if isinstance(typ.element_type, PointerType):
        # Select each address normally so symbols retain their relocations.
        lanes = [
            isel._register_move(ctx, ctx.entry, ins.I_MOV64toPQIrr, element)
            for element in value.operands
        ]
        return (
            lanes[0]
            if len(lanes) == 1
            else _binary(ctx, ctx.entry, ins.I_PUNPCKLQDQrr, lanes[0], lanes[1])
        )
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
    return _bits(ctx, bits)


def _index(instruction: llvm.ExtractElement | llvm.InsertElement) -> int | None:
    index = instruction.operands[-1]
    if not isinstance(index, ConstantInt):
        raise ValueError("X86 vector lane indices must be constant")
    typ = instruction.operands[0].type
    assert isinstance(typ, VectorType)
    number = lane_index(index)
    return number if number < typ.num_elements else None


def _shift(
    ctx: ISelContext,
    block: Block,
    value: LLVMValue | Value,
    count: int,
    *,
    left: bool = False,
) -> LLVMValue | Value:
    if not count:
        return value
    return _unary(ctx, block, ins.I_PSLLDQri if left else ins.I_PSRLDQri, value, count)


def _extract(ctx: ISelContext, instruction: llvm.ExtractElement) -> Value | Forward:
    source = instruction.operands[0]
    typ = source.type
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
        return Forward(value) if isinstance(value, LLVMValue) else value
    op = ins.I_MOVPQIto64rr if element_bits(typ) == 64 else ins.I_MOVPDI2DIrr
    return isel._register_move(ctx, block, op, value)


def _insert(ctx: ISelContext, instruction: llvm.InsertElement) -> Value:
    source, scalar, _ = instruction.operands
    typ = instruction.type
    assert isinstance(typ, VectorType)
    index = _index(instruction)
    if index is None:
        return _bits(ctx, 0)
    width = element_bits(typ)
    block = isel_parent(ctx, instruction)
    value: Value | LLVMValue = scalar
    if isinstance(typ.element_type, (IntegerType, PointerType)):
        op = ins.I_MOV64toPQIrr if width == 64 else ins.I_MOVDI2PDIrr
        value = isel._register_move(ctx, block, op, scalar)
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
    if isinstance(source, UndefValue):
        assert isinstance(inserted, Value)
        return inserted
    kept = _binary(
        ctx,
        block,
        ins.I_ANDPSrr,
        source,
        _bits(ctx, ((1 << 128) - 1) ^ (mask << (index * width))),
    )
    return _binary(ctx, block, ins.I_ORPSrr, kept, inserted)


def _shuffle(ctx: ISelContext, instruction: llvm.ShuffleVector) -> Value:
    a, b = instruction.operands[:2]
    typ = a.type
    assert isinstance(typ, VectorType)
    vector_bits(typ)
    width = element_bits(typ)
    mask = instruction.mask()
    assert mask is not None
    block = isel_parent(ctx, instruction)
    choices = [
        (a if i < typ.num_elements else b, i % typ.num_elements)
        for i in (0 if lane is None else lane for lane in mask)
    ]
    if width == 64 and len(choices) == 2:
        (first, i), (second, j) = choices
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


def _sign(ctx: ISelContext, block: Block, value: LLVMValue, *, absolute: bool) -> Value:
    typ = value.type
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


def select_intrinsic(ctx: ISelContext, call: llvm.Call, name: str) -> Value | None:
    typ = call.type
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
        len(call.arguments) != (3 if base == "fmuladd" else 1)
        or any(arg.type != typ for arg in call.arguments)
        or call.function_type.variable_arguments
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    block = isel_parent(ctx, call)
    if base == "fabs":
        return _sign(ctx, block, call.arguments[0], absolute=True)
    if base == "sqrt":
        return _unary(
            ctx,
            block,
            ins.I_SQRTPSr if width == 32 else ins.I_SQRTPDr,
            call.arguments[0],
        )
    # fmuladd permits separate rounding; llvm.fma does not and is unsupported.
    a, b, c = call.arguments
    product = _binary(ctx, block, ins.I_MULPSrr if width == 32 else ins.I_MULPDrr, a, b)
    return _binary(
        ctx, block, ins.I_ADDPSrr if width == 32 else ins.I_ADDPDrr, product, c
    )


def select_value(ctx: ISelContext, value: LLVMValue) -> Value | Forward | None:
    if isinstance(value, llvm.ExtractElement):
        return _extract(ctx, value)
    typ = value.type
    if not isinstance(typ, VectorType):
        return None
    vector_bits(typ)
    if isinstance(value, (ConstantVector, ConstantAggregateZero, UndefValue)):
        return _constant(ctx, value)
    if isinstance(value, llvm.Freeze):
        # Undef lanes are materialized as zero, so forwarding is stable.
        return Forward(value.operands[0])
    if isinstance(value, llvm.InsertElement):
        return _insert(ctx, value)
    if isinstance(value, llvm.ShuffleVector):
        return _shuffle(ctx, value)
    if isinstance(value, (llvm.SIToFP, llvm.UIToFP)):
        source = value.operands[0]
        if source.type != VectorType(IntegerType(32), 2) or typ != VectorType(
            typ_double, 2
        ):
            raise ValueError("Unsupported X86 vector integer-to-float conversion")
        if isinstance(value, llvm.UIToFP) and not value.flags & llvm.FLAG_NNEG:
            raise ValueError("X86 vector uitofp currently requires nneg")
        # Every signed i32 is exactly representable in double. The nneg promise
        # makes unsigned conversion equivalent on its non-poison inputs.
        return isel._register_move(
            ctx, isel_parent(ctx, value), ins.I_CVTDQ2PDrr, source
        )
    if isinstance(value, llvm.BitCast):
        source = value.operands[0]
        if isinstance(source.type, VectorType) and vector_bits(
            source.type
        ) == vector_bits(typ):
            return Forward(source)
        raise ValueError("X86 vector bitcasts currently require two vector types")
    if isinstance(value, llvm.FNeg):
        return _sign(ctx, isel_parent(ctx, value), value.operands[0], absolute=False)
    if isinstance(value, llvm.BinOp):
        width = element_bits(typ)
        floating = {
            llvm.FAdd: (ins.I_ADDPSrr, ins.I_ADDPDrr),
            llvm.FSub: (ins.I_SUBPSrr, ins.I_SUBPDrr),
            llvm.FMul: (ins.I_MULPSrr, ins.I_MULPDrr),
            llvm.FDiv: (ins.I_DIVPSrr, ins.I_DIVPDrr),
        }
        bitwise = {
            llvm.And: ins.I_ANDPSrr,
            llvm.Or: ins.I_ORPSrr,
            llvm.Xor: ins.I_XORPSrr,
        }
        integer = {
            llvm.Add: (ins.I_PADDBrr, ins.I_PADDWrr, ins.I_PADDDrr, ins.I_PADDQrr),
            llvm.Sub: (ins.I_PSUBBrr, ins.I_PSUBWrr, ins.I_PSUBDrr, ins.I_PSUBQrr),
        }
        if type(value) in floating:
            op = floating[type(value)][width == 64]
        elif type(value) in bitwise:
            op = bitwise[type(value)]
        elif type(value) in integer:
            op = integer[type(value)][(8, 16, 32, 64).index(width)]
        elif isinstance(value, llvm.Mul) and width == 16:
            op = ins.I_PMULLWrr
        else:
            raise ValueError(
                f"Unsupported X86 vector arithmetic: {type(value).__name__}"
            )
        return _binary(
            ctx, isel_parent(ctx, value), op, value.operands[0], value.operands[1]
        )
    if isinstance(value, (llvm.Phi, llvm.Load, llvm.Call)):
        return None  # Shared state/CFG handling in the main selector.
    raise ValueError(f"Unsupported X86 vector operation: {type(value).__name__}")
