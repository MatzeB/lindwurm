"""Select internal extended-precision arithmetic with balanced x87 sequences.

SSA values keep their 80 significant bits in XMM registers. Pseudo-instruction
and scratch definitions live in x86/fp80.py, independently of selection.
The external long-double ABI and explicit fp80 memory accesses remain unsupported.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.isel import Forward, isel_parent
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_x86_fp80
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, new_mi_operation
from mir.mistack import StackObject, frame_setup
from mir.mistate import type_state
from x86 import fp80 as opcodes
from x86 import isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.isel import _isel_vectors as vectors
from x86.isel.isel_context import X86ISel
from x86.operands import add_address_op, add_reg_op, add_reg_res, add_state_op
from x86.policy import X86Policy


def require_features(function: MIFunction, policy: X86Policy) -> None:
    """The scratch-based internal representation needs x87 and SSE2."""
    required = X86Feature.FeatureX87 | X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    if any(
        g.value_type(value) is typ_x86_fp80
        for block in function
        for instruction in block
        for value in (*instruction.results, *(o.value for o in instruction.operands))
        if value.type is not type_state
    ):
        raise ValueError(f"@{function.name}: internal fp80 requires x87 and SSE2")


def _select(
    ctx: X86ISel,
    anchor: Operation,
    opcode: MIOperationName,
    operands: Sequence[Value],
) -> Value:
    operation = new_mi_operation(opcode, isel_parent(ctx, anchor))
    add_state_op(operation, opcode.OP_state, frame_setup(ctx.function))
    for spec, value in zip(
        (opcode.OP_src1, opcode.OP_src2) if len(operands) == 2 else (opcode.OP_src1,),
        operands,
        strict=True,
    ):
        if g.is_selected(value, ctx.function):
            add_reg_op(operation, spec, value)
        else:
            isel._isel_reg_op(ctx, operation, spec, value)
    if ctx.fp80_scratch is None:
        ctx.fp80_scratch = StackObject(
            48, 16, name="fp80.scratch", does_not_escape=True
        )
    for spec, offset in (
        (opcode.OP_a, 0),
        (opcode.OP_b, 16),
        (opcode.OP_cw, 32),
        (opcode.OP_trunc_cw, 34),
    ):
        add_address_op(
            operation,
            spec,
            isel._stack_address(ctx.fp80_scratch, offset),
            None,
            None,
            0,
        )
    result = add_reg_res(operation, opcode.RES_dst)
    if opcode in (
        *opcodes.TO_INT.values(),
        *opcodes.COMPARE.values(),
        opcodes.FROM_UINT64,
        *opcodes.TO_UINT64.values(),
    ):
        add_reg_res(operation, opcode.RES_EFLAGS)
    return result


def compare(ctx: X86ISel, instruction: Operation) -> Value:
    lhs, rhs = g.data_inputs(instruction)
    if g.attr(instruction, "pred") in isel._FCMP_SWAPPED:
        lhs, rhs = rhs, lhs
    return _select(
        ctx, instruction, opcodes.COMPARE[g.attr(instruction, "pred")], [lhs, rhs]
    )


def select_value(ctx: X86ISel, value: Operation) -> Value | Forward | None:
    if (
        value.name is generic_ops.I_FCmp
        and g.value_type(value.operands[0].value) is typ_x86_fp80
    ):
        if g.attr(value, "pred") in (
            Predicate.FCMP_FALSE,
            Predicate.FCMP_TRUE,
        ):
            return isel._isel_int_constant(
                ctx, int(g.attr(value, "pred") is Predicate.FCMP_TRUE), 32
            )
        return compare(ctx, value)
    if g.value_type(value.results[0]) is typ_x86_fp80:
        if g.is_undef_or_poison(value.results[0]):
            return vectors._bits(ctx, 0)
        if value.name is generic_ops.I_Freeze:
            return Forward(value.operands[0].value)
        if value.name in opcodes.BINARY:
            return _select(
                ctx,
                value,
                opcodes.BINARY[value.name],
                g.data_inputs(value),
            )
        if (
            value.name is generic_ops.I_FPExt
            and g.value_type(value.operands[0].value) in opcodes.EXTEND
        ):
            return _select(
                ctx,
                value,
                opcodes.EXTEND[g.value_type(value.operands[0].value)],
                g.data_inputs(value),
            )
        if value.name in (generic_ops.I_SIToFP, generic_ops.I_UIToFP):
            source = g.value_type(value.operands[0].value)
            if isinstance(source, IntegerType) and 1 <= source.bits <= 64:
                unsigned = value.name is generic_ops.I_UIToFP
                operand = value.operands[0].value
                carrier = 32 if source.bits < 32 else 64
                if source.bits != 32 and source.bits < carrier:
                    operand = isel._isel_extended(
                        ctx,
                        isel_parent(ctx, value),
                        operand,
                        source.bits,
                        carrier,
                        signed=not unsigned,
                    )
                elif unsigned and source.bits == 32:
                    operand = isel._register_move(
                        ctx, isel_parent(ctx, value), ins.I_MOV32rr, operand
                    )
                opcode = (
                    opcodes.FROM_UINT64
                    if unsigned and source.bits == 64
                    else opcodes.FROM_INT[
                        64
                        if source.bits > 32 or (unsigned and source.bits == 32)
                        else 32
                    ]
                )
                return _select(ctx, value, opcode, [operand])
        if value.name is generic_ops.I_FNeg:
            return vectors._binary(
                ctx,
                isel_parent(ctx, value),
                ins.I_XORPSrr,
                value.operands[0].value,
                vectors._bits(ctx, 1 << 79),
            )
        if value.name is generic_ops.I_Select:
            block = isel_parent(ctx, value)
            cond, lhs, rhs = g.data_inputs(value)
            code, flags = isel._isel_condition(ctx, cond, block)
            bit = isel._setcc(ctx, block, flags, code)
            neg = new_mi_operation(ins.I_NEG32r, block)
            add_reg_op(neg, ins.I_NEG32r.OP_src1, bit)
            mask = add_reg_res(neg, ins.I_NEG32r.RES_dst)
            add_reg_res(neg, ins.I_NEG32r.RES_EFLAGS)
            mask = isel._register_move(ctx, block, ins.I_MOVDI2PDIrr, mask)
            mask = vectors._unary(ctx, block, ins.I_PSHUFDri, mask, 0)
            yes = vectors._binary(ctx, block, ins.I_ANDPSrr, mask, lhs)
            no = vectors._binary(ctx, block, ins.I_ANDNPSrr, mask, rhs)
            return vectors._binary(ctx, block, ins.I_ORPSrr, yes, no)
        if (
            value.name is generic_ops.I_Call
            and g.attr(value.operands[0].value, "name") == "Nativefmuladd.f80"
        ):
            return None
        raise ValueError(f"Unsupported internal fp80 operation: {type(value).__name__}")
    if (
        value.name
        in (generic_ops.I_FPTrunc, generic_ops.I_FPToSI, generic_ops.I_FPToUI)
        and g.value_type(value.operands[0].value) is typ_x86_fp80
    ):
        if (
            value.name is generic_ops.I_FPTrunc
            and g.value_type(value.results[0]) in opcodes.TRUNCATE
        ):
            return _select(
                ctx,
                value,
                opcodes.TRUNCATE[g.value_type(value.results[0])],
                g.data_inputs(value),
            )
        if isinstance(g.value_type(value.results[0]), IntegerType) and (
            1 <= (bits := g.integer_bits(value.results[0])) <= 64
        ):
            truncate = X86Feature.FeatureSSE3 in ctx.policy.features
            unsigned = value.name is generic_ops.I_FPToUI
            if unsigned and bits == 64:
                opcode = opcodes.TO_UINT64[truncate]
            else:
                width = 64 if bits > 32 or (unsigned and bits == 32) else 32
                opcode = (
                    opcodes.TO_INT_TRUNCATE[width]
                    if truncate
                    else opcodes.TO_INT[width]
                )
            return _select(
                ctx,
                value,
                opcode,
                g.data_inputs(value),
            )
        raise ValueError("Unsupported fp80 conversion")
    return None
