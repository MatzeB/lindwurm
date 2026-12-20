"""Widen allocated SETCC results using a free, pre-zeroed register.

Run before late arithmetic combining. Keep SETCC+MOVZX when no register can
hold the zero across the local flags definition. The extension is in the
SETCC's block or in a block whose only predecessor that is. A tied full-width pseudo
models the preserved zero bits; emission writes only its low byte. No new
flag lifetime crosses an existing flags consumer. See doc/x86_flags.md.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir import analyses
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    clobbered_register_units,
    mioperation_name,
    operand_constraints,
)
from mir.registers import Register, assigned_register
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.post_regalloc_liveness import RegisterLivenessQuery

from .gen.instructions import (
    I_MOV32r0,
    I_MOV64rr,
    I_MOVZX32rr8,
    I_SETCCr,
    SETCCrProperties,
)
from .gen.registers import CLS_GR32, CLS_GR64, R_EFLAGS, R_RBP, X86SubReg
from .mutate import insert_before
from .operands import CCodeOperand, add_reg_op, add_reg_res
from .regalloc import RESERVED

I_SETCC32r = mioperation_name(
    "SETCC32r",
    "set${cond}\t$dst",
    SETCCrProperties,
    (),
    namespace="x86",
    text_name="SETCC32r",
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
    block = setcc.block
    if len(byte.uses) != 1:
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
    if extension.block is not block:
        return _fixup_across(extension, setcc, producer, destination)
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
    _widen(extension, setcc, producer, register)
    return True


def _fixup_across(
    extension: Operation, setcc: Operation, producer: Operation, register: Register
) -> bool:
    """Widen a SETCC whose one zero extension lies in the block after it.

    Placement sinks the extension of a condition that only the back edge
    needs into that edge's block, as in a loop stepping a pointer by a
    comparison. The SETCC alone would then write the low byte of a register
    whose previous value, often the loop's last result, it waits for. Like
    LLVM's X86FixupSetCC, which finds the extension through the use list,
    the zero goes in front of the flags definition, into the register the
    extension already has. The extension's block must have the SETCC's as
    its only predecessor, so that the register's other parts stay untouched
    on the way exactly when nothing in the two block ends touches them.
    """
    block = setcc.block
    successor = extension.block
    if len(successor.ins) != 1 or successor.ins[0].source is not block:
        return False
    constraint = operand_constraints(extension)[0]
    if (
        assigned_register(setcc.results[0]) is not register
        or not isinstance(constraint, RegisterClassOperand)
        or constraint.subregister_index != X86SubReg.sub_8bit
    ):
        # The extension reads the low byte of its own register.
        return False
    result = extension.results[0]
    operations = block.operations
    touched = 0
    for operation in operations[operations.index(producer) :]:
        if operation is not setcc:
            touched |= _touches(operation, result)
    for argument in successor.arguments:
        argument_register = assigned_register(argument)
        if argument_register is not None:
            touched |= argument_register.register_units
    for operation in successor.operations[: successor.operations.index(extension)]:
        touched |= _touches(operation, result)
    if touched & register.register_units:
        return False
    _widen(extension, setcc, producer, register)
    return True


def _widen(
    extension: Operation, setcc: Operation, producer: Operation, register: Register
) -> None:
    """Replace SETCC and its extension by a zero in front of `producer` and a
    tied SETCC32r writing `register`."""
    flags = setcc.operands[0].value
    result = extension.results[0]
    zero = Operation(I_MOV32r0, INVALID_BLOCK, I_MOV32r0.properties_type())
    zero_result = add_reg_res(zero, I_MOV32r0.RES_dst)
    assert isinstance(zero_result.type, RegisterClassResult)
    zero_result.type._register = register
    add_reg_res(zero, I_MOV32r0.RES_EFLAGS)
    insert_before(producer, zero)
    wide = Operation(
        I_SETCC32r,
        INVALID_BLOCK,
        SETCCrProperties(cond=setcc.props(SETCCrProperties).cond),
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


def fixup_setcc(function: MIFunction) -> None:
    """Remove byte zero extensions when a local, flags-safe zero fits."""
    liveness = RegisterLivenessQuery(function, frozenset(CLS_GR64))
    for block in function:
        for operation in reversed(block.operations.copy()):
            if operation.name is I_MOVZX32rr8:
                _fixup(operation, liveness)


@managed_pass
def widen_setcc(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> bool:
    """After scheduling and before allocation, let each SETCC whose byte is
    only zero-extended write a register zeroed for it instead, as LLVM's
    X86FixupSetCC does before allocation: the `xor` goes right in front of
    the comparison, where EFLAGS is dead since flag lifetimes do not overlap,
    and allocation picks a register that is free across the comparison where
    `fixup_setcc` finds none after the fact. Placement and CSE have run, so
    no zero is shared or hoisted, which would cost a copy for the tie."""
    analyses.preserve_flow(am)
    changed = False
    for block in function:
        for extension in tuple(block.operations):
            if extension.name is not I_MOVZX32rr8:
                continue
            byte = extension.operands[0].value
            setcc = byte.owner
            if (
                not isinstance(setcc, Operation)
                or setcc.name is not I_SETCCr
                or setcc.block is not block
                or len(byte.uses) != 1
            ):
                continue
            flags = setcc.operands[0].value
            producer = flags.owner
            if (
                not isinstance(producer, Operation)
                or producer.block is not block
                or any(_reads_flags(o) for o in producer.operands)
                or _fixed_registers(producer)
                or any(_fixed_use(use) for use in extension.results[0].uses)
                or any(
                    not isinstance(use, OpOperand) or use.owner.block is not block
                    for use in extension.results[0].uses
                )
            ):
                # A register fixed at the comparison or for the result, such
                # as the return value's, often is the one the comparison
                # reads: the zero would go elsewhere and cost a copy. So does
                # a result that leaves the block, which allocation tends to
                # assign for its users there rather than for the zero. The
                # late fixup takes these where a register turns out free.
                continue
            zero = Operation(I_MOV32r0, INVALID_BLOCK, I_MOV32r0.properties_type())
            zero_result = add_reg_res(zero, I_MOV32r0.RES_dst)
            add_reg_res(zero, I_MOV32r0.RES_EFLAGS)
            insert_before(producer, zero)
            wide = Operation(
                I_SETCC32r,
                INVALID_BLOCK,
                SETCCrProperties(cond=setcc.props(SETCCrProperties).cond),
            )
            add_reg_op(wide, I_SETCC32r.OP_zero, zero_result)
            add_reg_op(wide, I_SETCC32r.OP_EFLAGS, flags)
            wide_result = add_reg_res(wide, I_SETCC32r.RES_dst)
            insert_before(setcc, wide)
            replace_uses_with(extension.results[0], wide_result)
            invalidate_operation(extension)
            invalidate_operation(setcc)
            changed = True
    return changed


def _fixed_registers(operation: Operation) -> bool:
    """Whether an operation reads or writes a fixed register besides flags,
    as `mul` and `div` do."""
    for constraint in operand_constraints(operation):
        if (
            isinstance(constraint, FixedRegisterOperand)
            and constraint.expected_register is not R_EFLAGS
        ):
            return True
    return any(
        isinstance(result.type, FixedRegisterResult)
        and result.type.register is not R_EFLAGS
        for result in operation.results
    )


def _fixed_use(use: object) -> bool:
    """Whether a use wants its value in a fixed register: an operand so
    constrained, or an edge to such a block argument (a return value)."""
    if isinstance(use, OpOperand):
        return isinstance(
            operand_constraints(use.owner)[use.number], FixedRegisterOperand
        )
    if isinstance(use, BlockEdgeOperand):
        argument = use.owner.dest.arguments[use.number]
        return isinstance(argument.type, FixedRegisterResult)
    return False


def _reads_flags(operand: OpOperand) -> bool:
    """Whether an operand is a flags value: the producer must not read the
    flags the zeroing clobbers."""
    constraint = operand_constraints(operand.owner)[operand.number]
    return (
        isinstance(constraint, FixedRegisterOperand)
        and constraint.expected_register is R_EFLAGS
    )
