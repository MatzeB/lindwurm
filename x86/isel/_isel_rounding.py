"""Select `llvm.get.rounding` and `llvm.set.rounding`, for
x86/isel/_isel_intrinsics.py.

The rounding mode lives twice, in the x87 control word (bits 10 and 11) and
in MXCSR (bits 13 and 14), both read and written only through memory. The
forms are LLVM's (X86TargetLowering::LowerGET_ROUNDING and
LowerSET_ROUNDING):

- `get.rounding` stores the x87 control word with FNSTCW and maps its
  rounding control to FLT_ROUNDS: `(0x2d >> ((cw >> 9) & 6)) & 3`.
- `set.rounding` computes the rounding control from FLT_ROUNDS,
  `(0xc9 << (2 * mode + 4)) & 0xc00`, a constant for a constant mode, and
  puts it into the control word (FNSTCW, FLDCW) and, shifted by three,
  into MXCSR (STMXCSR, LDMXCSR).

Each goes through a two- or four-byte stack slot of its own, and all of
them thread the call's state, like the stores they are: the environment is
not modeled as registers (x86/llvmtables/make_instruction_defs.py). The
ordinary floating-point instructions assume the default environment, which
is why a `strictfp` function may not use them (doc/x86_isel.md).
"""

from __future__ import annotations

from typing import cast

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.isel import Forward, isel_map_state, isel_map_value, isel_parent
from llvm_ir.types import IntegerType
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    ReadRegister,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject

from .. import isel
from ..gen import instructions as insn
from ..gen.registers import R_RCX, X86SubReg
from ..operands import (
    ConstantAddress,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_res,
)
from .isel_context import X86ISel

# FLT_ROUNDS by x87 rounding control, two bits per value of `(cw >> 9) & 6`.
_FLT_ROUNDS = 0x2D
# The x87 rounding control by FLT_ROUNDS, two bits each, at bit 2 * mode + 4
# shifted to bit 10.
_ROUNDING_CONTROL = 0xC9
_CONTROL_MASK = 0xC00
# MXCSR keeps the same two bits three places further up.
_MXCSR_SHIFT = 3


def select_rounding(
    ctx: X86ISel, llvm_call: Operation, name: str
) -> tuple[Value | Forward, Value | None]:
    function_type = g.call_properties(llvm_call).function_type
    arguments = g.call_arguments(llvm_call)
    access = isel._MemoryAccess(ctx, llvm_call)
    block = isel_parent(ctx, llvm_call)
    if name == "llvm.get.rounding":
        if function_type.return_type != IntegerType(32) or arguments:
            raise ValueError(f"Invalid {name}")
        word = _control_word(access, StackObject(2, 2, name="rounding"))
        shifted = _immediate(block, insn.I_SHR32ri, word, 9)
        index = _immediate(block, insn.I_AND32ri, shifted, 6)
        table = isel._isel_int_constant(ctx, _FLT_ROUNDS, 32)
        mode = _immediate(
            block, insn.I_AND32ri, _shift(block, insn.I_SHR32rCL, table, index), 3
        )
        isel_map_value(ctx, llvm_call, mode)
        result = mode
    elif name == "llvm.set.rounding":
        if len(arguments) != 1 or g.value_type(arguments[0]) != IntegerType(32):
            raise ValueError(f"Invalid {name}")
        _set_rounding(ctx, access, block, arguments[0])
        result = None
    else:
        raise ValueError(f"Invalid {name}")
    assert access.state is not None
    isel_map_state(ctx, llvm_call, access.state)
    return access.state, result


def _set_rounding(
    ctx: X86ISel, access: isel._MemoryAccess, block: Block, mode_value: Value
) -> None:
    constant = g.int_constant(mode_value)
    control: int | Value
    if constant is not None:
        mode = g.operation(mode_value).props(ops.IConstProperties).value
        if not 0 <= mode <= 3:
            raise ValueError(f"llvm.set.rounding to the unknown mode {mode}")
        control = (_ROUNDING_CONTROL << (2 * mode + 4)) & _CONTROL_MASK
    else:
        # LEA of 2 * mode + 4 as the count.
        mode = isel._isel_value_now(ctx, mode_value)
        assert mode is not None
        lea = new_mi_operation(insn.I_LEA64_32r, block)
        add_address_op(
            lea,
            insn.I_LEA64_32r.OP_src,
            ConstantAddress(4),
            None,
            mode,
            1,
        )
        count = add_reg_res(lea, insn.I_LEA64_32r.RES_dst)
        table = isel._isel_int_constant(ctx, _ROUNDING_CONTROL, 32)
        shifted = _shift(block, insn.I_SHL32rCL, table, count)
        control = _immediate(block, insn.I_AND32ri, shifted, _CONTROL_MASK)

    slot = StackObject(4, 4, name="rounding")
    word = _control_word(access, slot)
    cleared = _immediate(block, insn.I_AND32ri, word, ~_CONTROL_MASK)
    access.store(insn.I_MOV16mr, slot, 0, _merge(block, cleared, control, 0))
    load = access.begin(insn.I_FLDCW16m)
    access.address(load, insn.I_FLDCW16m.OP_dst, slot, 0)
    access.state = add_state_res(load, insn.I_FLDCW16m.RES_state)

    store = access.begin(insn.I_STMXCSR)
    access.address(store, insn.I_STMXCSR.OP_dst, slot, 0)
    access.state = add_state_res(store, insn.I_STMXCSR.RES_state)
    status = access.load(insn.I_MOV32rm, slot, 0)
    cleared = _immediate(
        block, insn.I_AND32ri, status, ~(_CONTROL_MASK << _MXCSR_SHIFT)
    )
    access.store(insn.I_MOV32mr, slot, 0, _merge(block, cleared, control, _MXCSR_SHIFT))
    load = access.begin(insn.I_LDMXCSR)
    access.address(load, insn.I_LDMXCSR.OP_src, slot, 0)
    access.state = add_state_res(load, insn.I_LDMXCSR.RES_state)


def _control_word(access: isel._MemoryAccess, slot: StackObject) -> Value:
    """The x87 control word, zero-extended to 32 bits."""
    store = access.begin(insn.I_FNSTCW16m)
    access.address(store, insn.I_FNSTCW16m.OP_dst, slot, 0)
    access.state = add_state_res(store, insn.I_FNSTCW16m.RES_state)
    return access.load(insn.I_MOVZX32rm16, slot, 0)


def _merge(block: Block, cleared: Value, control: int | Value, shift: int) -> Value:
    """`cleared` with the rounding control put in `shift` bits up."""
    if isinstance(control, int):
        if not control:
            return cleared
        return _immediate(block, insn.I_OR32ri, cleared, control << shift)
    if shift:
        control = _immediate(block, insn.I_SHL32ri, control, shift)
    operation = new_mi_operation(insn.I_OR32rr, block)
    add_reg_op(operation, insn.I_OR32rr.OP_src1, cleared)
    add_reg_op(operation, insn.I_OR32rr.OP_src2, control)
    result = add_reg_res(operation, insn.I_OR32rr.RES_dst)
    add_reg_res(operation, insn.I_OR32rr.RES_EFLAGS)
    return result


def _immediate(
    block: Block, op: MIOperationName, value: Value, immediate: int
) -> Value:
    operation = new_mi_operation(op, block, op.properties_type(src2=immediate))
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _shift(block: Block, op: MIOperationName, value: Value, count: Value) -> Value:
    """`value` shifted by `count`, which goes into CL."""
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_CL, count)
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    cl = operand_constraints(operation)[cast(ReadRegister, op.OP_CL).operand_index]
    assert isinstance(cl, FixedRegisterOperand)
    cl.expected_register = R_RCX
    cl.subregister_index = X86SubReg.sub_8bit
    return result
