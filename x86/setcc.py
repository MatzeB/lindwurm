"""Widen allocated SETCC results using a free, pre-zeroed register.

Run before late arithmetic combining. Keep SETCC+MOVZX when no register can
hold the zero across the local flags definition. A tied full-width pseudo
models the preserved zero bits; emission writes only its low byte. No new
flag lifetime crosses an existing flags consumer. See doc/x86_flags.md.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    clobbered_register_units,
    mioperation_name,
    operand_constraints,
)
from mir.registers import assigned_register
from regalloc.post_regalloc_liveness import RegisterLivenessQuery
from target.registers import Register

from .gen.instructions import (
    I_MOV32r0,
    I_MOV64rr,
    I_MOVZX32rr8,
    I_SETCCr,
    SETCCrProperties,
)
from .gen.registers import CLS_GR32, CLS_GR64, R_EFLAGS, R_RBP
from .mutate import insert_before
from .operands import CCodeOperand, add_reg_op, add_reg_res
from .regalloc import RESERVED

I_SETCC32r = mioperation_name(
    "SETCC32r",
    "set${cond}\t$dst",
    SETCCrProperties,
    (),
    OP_zero=ReadRegister(None, 0, CLS_GR32),
    OP_EFLAGS=ReadRegister(None, 1, R_EFLAGS),
    OP_cond=CCodeOperand("cond"),
    RES_dst=WriteRegister("dst", 0, CLS_GR32, tied_to=0),
)


def _touches(operation: Operation, ignored: Value) -> int:
    units = clobbered_register_units(operation)
    for value in (*operation.results, *(o.value for o in operation.operands)):
        if value is ignored:
            continue
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    return units


def _rename_candidates(value: Value, candidates: list[Register]) -> list[Register]:
    assert isinstance(value.owner, Operation)
    for use in value.uses:
        if not isinstance(use, OpOperand) or use.owner.block is not value.owner.block:
            return []
        if use.owner.name is I_MOV64rr and assigned_register(
            use.owner.results[0]
        ) is assigned_register(value):
            # Late combining will remove this identity copy. Renaming its
            # source would instead retain a real move and cancel the saving.
            return []
        constraint = operand_constraints(use.owner)[use.number]
        if isinstance(constraint, FixedRegisterOperand):
            candidates = [r for r in candidates if r is constraint.expected_register]
        elif isinstance(constraint, RegisterClassOperand):
            if constraint.tied_to is not None:
                return []
            candidates = [r for r in candidates if r in constraint.register_class]
        else:
            return []
    return candidates


def _fixup(extension: Operation, liveness: RegisterLivenessQuery) -> bool:
    byte = extension.operands[0].value
    if not isinstance(byte.owner, Operation) or byte.owner.name is not I_SETCCr:
        return False
    setcc = byte.owner
    block = extension.block
    if setcc.block is not block or len(byte.uses) != 1:
        return False
    flags = setcc.operands[0].value
    if not isinstance(flags.owner, Operation) or flags.owner.block is not block:
        return False
    producer = flags.owner
    if any(assigned_register(o.value) is R_EFLAGS for o in producer.operands):
        return False
    result = extension.results[0]
    destination = assigned_register(result)
    assert destination is not None
    operations = block.operations
    start, end = operations.index(producer), operations.index(extension)
    touched = 0
    for operation in operations[start:end]:
        if operation is not setcc:
            touched |= _touches(operation, result)
    # Keeping the allocated destination preserves even cross-block uses. Its
    # earlier contents must be dead throughout the newly extended lifetime.
    register = destination if not touched & destination.register_units else None
    if register is None:
        candidates = _rename_candidates(
            result, [r for r in CLS_GR64 if r not in (*RESERVED, R_RBP)]
        )
        if not candidates or not result.uses:
            return False
        end = max(
            operations.index(use.owner)
            for use in result.uses
            if isinstance(use, OpOperand)
        )
        liveness.reset_cursor()
        touched |= liveness.live_after(operations[end])
        for operation in operations[start : end + 1]:
            if operation is not setcc and operation is not extension:
                touched |= _touches(operation, result)
        register = next((r for r in candidates if not r.register_units & touched), None)
    if register is None:
        return False
    zero = Operation(I_MOV32r0, INVALID_BLOCK, I_MOV32r0.properties_type())
    zero_result = add_reg_res(zero, I_MOV32r0.RES_dst)
    assert isinstance(zero_result.type, RegisterClassResult)
    zero_result.type._register = register
    add_reg_res(zero, I_MOV32r0.RES_EFLAGS)
    insert_before(producer, zero)
    wide = Operation(
        I_SETCC32r, INVALID_BLOCK, SETCCrProperties(cond=setcc.properties.cond)
    )
    add_reg_op(wide, I_SETCC32r.OP_zero, zero_result)
    add_reg_op(wide, I_SETCC32r.OP_EFLAGS, flags)
    wide_result = add_reg_res(wide, I_SETCC32r.RES_dst)
    assert isinstance(wide_result.type, RegisterClassResult)
    wide_result.type._register = register
    insert_before(setcc, wide)
    replace_uses_with(result, wide_result)
    invalidate_operation(extension)
    invalidate_operation(setcc)
    return True


def fixup_setcc(function: MIFunction) -> None:
    """Remove byte zero extensions when a local, flags-safe zero fits."""
    liveness = RegisterLivenessQuery(function, frozenset(CLS_GR64))
    for block in function:
        for operation in reversed(block.operations.copy()):
            if operation.name is I_MOVZX32rr8:
                _fixup(operation, liveness)
