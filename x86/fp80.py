"""Internal extended-precision arithmetic with balanced x87 sequences.

SSA values keep their 80 significant bits in XMM registers. Each arithmetic
pseudo uses a private frame scratch area and leaves the x87 stack empty.
This avoids introducing stack-register allocation or losing long-double
precision. The external long-double ABI and explicit fp80 memory accesses
are not yet supported. Ordinary LLVM FP environment rules apply.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

from ir.ir import BlockArgument, Value
from isel import generic as g
from isel import generic_ops
from isel.isel import Forward, isel_parent
from llvm_ir.constants import ConstantFP
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_double, typ_float, typ_x86_fp80
from mir.mifunction import MIFunction
from mir.mioperation import (
    ControlFlowShape,
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    mioperation_name,
    new_mi_operation,
)
from mir.mistack import StackObject, frame_setup
from target.registers import RegisterClass
from x86 import _isel_vectors as vectors
from x86 import isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.gen.registers import CLS_GR32, CLS_GR64, CLS_VR128, R_EFLAGS
from x86.isel_context import X86ISel
from x86.operands import (
    AddressOperand,
    AddressProperties,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
)
from x86.policy import X86Policy


@dataclass(slots=True, unsafe_hash=True)
class ScratchProperties(MIOperationProperties):
    a: AddressProperties = field(default_factory=AddressProperties)
    b: AddressProperties = field(default_factory=AddressProperties)
    cw: AddressProperties = field(default_factory=AddressProperties)
    trunc_cw: AddressProperties = field(default_factory=AddressProperties)


def _opcode(
    name: str,
    assembly: str,
    source: RegisterClass = CLS_VR128,
    destination: RegisterClass = CLS_VR128,
    *,
    binary: bool = False,
    flags: bool = False,
) -> MIOperationName:
    specs: dict[str, MIOperandSpec] = {
        "OP_state": ReadState(None, 0),
        "OP_src1": ReadRegister("src1", 1, source),
        "OP_a": AddressOperand("a", 128),
        "OP_b": AddressOperand("b", 128),
        "OP_cw": AddressOperand("cw", 16),
        "OP_trunc_cw": AddressOperand("trunc_cw", 16),
    }
    if binary:
        specs["OP_src2"] = ReadRegister("src2", 2, CLS_VR128)
    specs["RES_dst"] = WriteRegister("dst", 0, destination)
    if flags:
        specs["RES_EFLAGS"] = WriteRegister(None, 1, R_EFLAGS)
    return mioperation_name(
        name,
        assembly,
        ScratchProperties,
        (),
        control_flow=ControlFlowShape.NONE,
        **specs,
    )


_BINARY = {
    kind: _opcode(
        f"X87_{mnemonic.upper()}80",
        (
            "movups\t$src1, $a\n\tmovups\t$src2, $b\n\tfldt\t$b\n\tfldt\t$a\n"
            f"\t{mnemonic}\t%st(1), %st\n\tfstp\t%st(1)\n\tfstpt\t$a\n"
            "\tmovups\t$a, $dst"
        ),
        binary=True,
    )
    for kind, mnemonic in (
        (generic_ops.I_FAdd, "fadd"),
        (generic_ops.I_FSub, "fsub"),
        (generic_ops.I_FMul, "fmul"),
        (generic_ops.I_FDiv, "fdiv"),
    )
}
# Materialize the comparison inside the pseudo. Its private scratch accesses
# pin it to the frame; exported EFLAGS could otherwise require rematerializing
# this state-dependent operation in another block.
_COMPARE = {
    pred: _opcode(
        f"X87_CMP80_{pred.name}",
        (
            "movups\t$src1, $a\n\tmovups\t$src2, $b\n\tfldt\t$b\n\tfldt\t$a\n"
            "\tfucomip\t%st(1), %st\n\tfstp\t%st(0)\n"
            f"\tset{condition}\t$a\n\tmovzbl\t$a, $dst"
        )
        + (
            f"\n\tmovl\t$0, $b\n\tset{parity}\t$b\n\t{combine}l\t$b, $dst"
            if parity
            else ""
        ),
        destination=CLS_GR32,
        binary=True,
        flags=True,
    )
    for pred, condition, parity, combine in (
        (Predicate.OEQ, "e", "np", "and"),
        (Predicate.UNE, "ne", "p", "or"),
        (Predicate.UEQ, "e", "", ""),
        (Predicate.ONE, "ne", "", ""),
        (Predicate.OGT, "a", "", ""),
        (Predicate.OLT, "a", "", ""),
        (Predicate.OGE, "ae", "", ""),
        (Predicate.OLE, "ae", "", ""),
        (Predicate.ULT, "b", "", ""),
        (Predicate.UGT, "b", "", ""),
        (Predicate.ULE, "be", "", ""),
        (Predicate.UGE, "be", "", ""),
        (Predicate.ORD, "np", "", ""),
        (Predicate.UNO, "p", "", ""),
    )
}
_EXTEND = {
    typ: _opcode(
        f"X87_EXT{bits}80",
        f"movups\t$src1, $a\n\tfld{suffix}\t$a\n\tfstpt\t$b\n\tmovups\t$b, $dst",
    )
    for typ, bits, suffix in ((typ_float, 32, "s"), (typ_double, 64, "l"))
}
_TRUNCATE = {
    typ: _opcode(
        f"X87_TRUNC80{bits}",
        f"movups\t$src1, $a\n\tfldt\t$a\n\tfstp{suffix}\t$b\n\tmovups\t$b, $dst",
    )
    for typ, bits, suffix in ((typ_float, 32, "s"), (typ_double, 64, "l"))
}
_FROM_INT = {
    bits: _opcode(
        f"X87_SI{bits}TO80",
        f"mov{move}\t$src1, $a\n\tfild{suffix}\t$a\n\tfstpt\t$b\n\tmovups\t$b, $dst",
        source=cls,
    )
    for bits, cls, move, suffix in ((32, CLS_GR32, "l", "l"), (64, CLS_GR64, "q", "ll"))
}
_TO_INT = {
    bits: _opcode(
        f"X87_80TOSI{bits}",
        "movups\t$src1, $a\n\t"
        "fnstcw\t$cw\n\tfnstcw\t$trunc_cw\n\torw\t$3072, $trunc_cw\n\t"
        "fldcw\t$trunc_cw\n\tfldt\t$a\n\t"
        f"fistp{suffix}\t$b\n\tfldcw\t$cw\n\tmov{move}\t$b, $dst",
        destination=cls,
        flags=True,
    )
    for bits, cls, move, suffix in ((32, CLS_GR32, "l", "l"), (64, CLS_GR64, "q", "ll"))
}
OPCODES = (
    *_BINARY.values(),
    *_COMPARE.values(),
    *_EXTEND.values(),
    *_TRUNCATE.values(),
    *_FROM_INT.values(),
    *_TO_INT.values(),
)


def require_features(function: MIFunction, policy: X86Policy) -> None:
    """The scratch-based internal representation needs x87 and SSE2."""
    required = X86Feature.FeatureX87 | X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    if any(
        g.value_type(value) is typ_x86_fp80
        for block in function
        for instruction in block
        for value in (instruction, *g.data_inputs(instruction))
    ):
        raise ValueError(f"@{function.name}: internal fp80 requires x87 and SSE2")


def _select(
    ctx: X86ISel,
    anchor: g.SourceValue,
    opcode: MIOperationName,
    operands: Sequence[g.SourceValue],
) -> Value:
    operation = new_mi_operation(opcode, isel_parent(ctx, anchor))
    add_state_op(operation, opcode.OP_state, frame_setup(ctx.function))
    for spec, value in zip(
        (opcode.OP_src1, opcode.OP_src2) if len(operands) == 2 else (opcode.OP_src1,),
        operands,
        strict=True,
    ):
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
    if opcode in (*_TO_INT.values(), *_COMPARE.values()):
        add_reg_res(operation, opcode.RES_EFLAGS)
    return result


def compare(ctx: X86ISel, instruction: g.SourceValue) -> Value:
    lhs, rhs = g.data_inputs(instruction)
    if g.attr(instruction, "pred") in isel._FCMP_SWAPPED:
        lhs, rhs = rhs, lhs
    return _select(ctx, instruction, _COMPARE[g.attr(instruction, "pred")], [lhs, rhs])


def select_value(ctx: X86ISel, value: g.SourceValue) -> Value | Forward | None:
    if (
        g.matches(value, generic_ops.I_FCmp)
        and g.value_type(g.input_value(value, 0)) is typ_x86_fp80
    ):
        if g.attr(value, "pred") in (
            Predicate.FCMP_FALSE,
            Predicate.FCMP_TRUE,
        ):
            return isel._isel_int_constant(
                ctx, int(g.attr(value, "pred") is Predicate.FCMP_TRUE), 32
            )
        return compare(ctx, value)
    if g.value_type(value) is typ_x86_fp80:
        if isinstance(g.payload(value), ConstantFP):
            return vectors._bits(ctx, g.attr(value, "bits"))
        if g.is_undef_or_poison(value):
            return vectors._bits(ctx, 0)
        if g.matches(value, generic_ops.I_Freeze):
            return Forward(g.input_value(value, 0))
        if g.opcode(value) in _BINARY:
            assert g.defining_op(value) is not None
            return _select(
                ctx, value, _BINARY[g.operation(value).name], g.data_inputs(value)
            )
        if (
            g.matches(value, generic_ops.I_FPExt)
            and g.value_type(g.input_value(value, 0)) in _EXTEND
        ):
            return _select(
                ctx,
                value,
                _EXTEND[g.value_type(g.input_value(value, 0))],
                g.data_inputs(value),
            )
        if g.matches(value, generic_ops.I_SIToFP):
            source = g.value_type(g.input_value(value, 0))
            if isinstance(source, IntegerType) and source.bits in _FROM_INT:
                return _select(ctx, value, _FROM_INT[source.bits], g.data_inputs(value))
        if g.matches(value, generic_ops.I_FNeg):
            return vectors._binary(
                ctx,
                isel_parent(ctx, value),
                ins.I_XORPSrr,
                g.input_value(value, 0),
                vectors._bits(ctx, 1 << 79),
            )
        if g.matches(value, generic_ops.I_Select):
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
        if isinstance(value, BlockArgument) or (
            g.matches(value, generic_ops.I_Call)
            and g.attr(g.input_value(value, 0), "name") == "Nativefmuladd.f80"
        ):
            return None
        raise ValueError(f"Unsupported internal fp80 operation: {type(value).__name__}")
    if (
        g.matches(value, generic_ops.I_FPTrunc)
        or g.matches(value, generic_ops.I_FPToSI)
    ) and g.value_type(g.input_value(value, 0)) is typ_x86_fp80:
        if g.matches(value, generic_ops.I_FPTrunc) and g.value_type(value) in _TRUNCATE:
            return _select(
                ctx, value, _TRUNCATE[g.value_type(value)], g.data_inputs(value)
            )
        if (
            isinstance(g.value_type(value), IntegerType)
            and g.integer_bits(value) in _TO_INT
        ):
            return _select(
                ctx, value, _TO_INT[g.integer_bits(value)], g.data_inputs(value)
            )
        raise ValueError("Unsupported fp80 conversion")
    return None
