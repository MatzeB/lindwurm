"""The x86 hooks of scheduler/false_dependencies.py.

The SSE conversions and square roots into a scalar write the low lanes of
their XMM register and keep the rest: `cvtsi2sd %rax, %xmm1` waits for the
last value of %xmm1, although nothing reads the upper half. LLVM lists them
in `X86InstrInfo::hasPartialRegUpdate()`, and so does
`PARTIAL_REGISTER_UPDATES` in x86/instruction_lists.py: the conversions from integers
(`cvtsi2ss`/`cvtsi2sd`, 32 and 64 bits), between single and double
precision, `sqrtss`/`sqrtsd`, `rcpss`, `rsqrtss` and `roundss`/`roundsd`,
from registers and from memory. An instruction whose source is its own
destination depends on it anyway and is left alone.

The preferred distance is LLVM's default `-partial-reg-update-clearance`,
64 instructions. The break is `V_SET0`, written `xorps %x, %x`, which the
processor recognizes as independent of %x and executes without a unit.

Scalar VEX conversions, from registers or memory, may instead have an
ARBITRARY upper-lane source.
After allocation and layout, pick a physical source with a true dependency
or the greatest clearance (128 instructions preferred). A recent source
gets a zero only if it is dead: live values must survive an undefined read.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Operation
from mir.arbitrary import is_arbitrary
from mir.mifunction import BLOCKS_LAYOUTED, REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    operand_constraints,
)
from mir.registers import assigned_register
from regalloc.liveness import LivenessInfo, compute_liveness, liveness_step_backward
from scheduler.false_dependencies import (
    break_false_dependencies,
    distance_to_last_write,
)
from target.registers import Register, RegisterUnits

from .gen import instructions as ins
from .gen.registers import CLS_VR128
from .instruction_lists import (
    PARTIAL_REGISTER_UPDATES,
    VEX_FP_UNARY,
    VEX_INT_CONVERSIONS,
    VEX_INT_MEMORY_CONVERSIONS,
)
from .mutate import insert_before
from .operands import add_reg_res

PARTIAL_REGISTER_UPDATE_CLEARANCE = 64
UNDEF_REGISTER_CLEARANCE = 128
_UNDEF_SOURCE_INSTRUCTIONS = frozenset(
    (
        *VEX_INT_CONVERSIONS.values(),
        *VEX_INT_MEMORY_CONVERSIONS.values(),
        *VEX_FP_UNARY.values(),
    )
)


def _partial_update(operation: Operation) -> tuple[Register, int] | None:
    name = operation.name
    if name not in PARTIAL_REGISTER_UPDATES:
        return None
    assert isinstance(name, MIOperationName)
    spec = name.RES_dst
    assert isinstance(spec, WriteRegister)
    register = assigned_register(operation.results[spec.result_index])
    if register is None:
        return None
    for operand in operation.operands:
        source = assigned_register(operand.value)
        if source is not None and source.register_units & register.register_units:
            return None
    return register, PARTIAL_REGISTER_UPDATE_CLEARANCE


def _zero(operation: Operation, register: Register) -> None:
    zero = Operation(ins.I_V_SET0, INVALID_BLOCK, ins.I_V_SET0.properties_type())
    result = add_reg_res(zero, ins.I_V_SET0.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    assert register in CLS_VR128
    result.type._register = register
    insert_before(operation, zero)


def _pick_undef_source(function: MIFunction, operation: Operation) -> Register | None:
    """Reuse a true dependency or maximize an undef source's clearance.

    Prefer the destination on ties. Return a recent chosen register for a
    possible break; the caller must check liveness before overwriting it.
    """
    name = operation.name
    if name not in _UNDEF_SOURCE_INSTRUCTIONS:
        return None
    assert isinstance(name, MIOperationName)
    source = name.OP_src1
    assert isinstance(source, ReadRegister)
    index = source.operand_index
    if not is_arbitrary(operation.operands[index].value):
        return None
    constraints = operand_constraints(operation)
    constraint = constraints[index]
    if (
        not isinstance(constraint, RegisterClassOperand)
        or constraint.tied_to is not None
    ):
        return None
    destination = name.RES_dst
    assert isinstance(destination, WriteRegister)
    register = assigned_register(operation.results[destination.result_index])
    assert register is not None and register in constraint.register_class
    for operand in operation.operands:
        actual = assigned_register(operand.value)
        if actual is not None and actual in constraint.register_class:
            constraints[index] = FixedRegisterOperand(actual)
            return None
    candidates = (
        register,
        *(r for r in constraint.register_class if r is not register),
    )
    best_distance = -1
    for candidate in candidates:
        distance = distance_to_last_write(
            function, operation, candidate.register_units, UNDEF_REGISTER_CLEARANCE
        )
        if distance > best_distance:
            register, best_distance = candidate, distance
        if distance >= UNDEF_REGISTER_CLEARANCE:
            break
    constraints[index] = FixedRegisterOperand(register)
    return register if best_distance < UNDEF_REGISTER_CLEARANCE else None


def _live_units_before(operation: Operation, liveness: LivenessInfo) -> RegisterUnits:
    live = liveness[operation.block].live_out.copy()
    for candidate in reversed(operation.block.operations):
        liveness_step_backward(set(), candidate, live)
        if candidate is operation:
            break
    units = 0
    for value in live:
        register = assigned_register(value)
        if register is not None:
            units |= register.register_units
    return units


def x86_break_false_dependencies(function: MIFunction) -> None:
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(BLOCKS_LAYOUTED)
    liveness: LivenessInfo | None = None
    for block in function.blocks:
        for operation in list(block.operations):
            register = _pick_undef_source(function, operation)
            if register is not None:
                if liveness is None:
                    liveness = compute_liveness(set(), function)
                if (
                    not _live_units_before(operation, liveness)
                    & register.register_units
                ):
                    _zero(operation, register)
    break_false_dependencies(function, _partial_update, _zero)
