"""Combine allocated x86 instructions without rescheduling or reallocating.

Run after register allocation and before frame layout. Coalesced 32/64-bit
LEAs become ADD/SUB, or INC/DEC when policy permits, and `movl $0` becomes
MOV32r0, which emission writes as `xorl %r, %r`: shorter, and a zeroing idiom
the CPU resolves without executing it. Both introduce flags and so require
dead EFLAGS. ADD/SUB +/-1 can become INC/DEC if no consumer needs carry.

Register-unit liveness is initialized lazily at the first rewrite that needs
dead EFLAGS, then updated through every preceding instruction. See
_flags_live_at_exits for the conservative block-boundary policy.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import MIOperationName, RegisterClassResult
from mir.registers import assigned_register, step_backward

from .gen.instructions import (
    I_ADD32ri,
    I_ADD32rr,
    I_ADD64ri32,
    I_ADD64rr,
    I_DEC32r,
    I_DEC64r,
    I_INC32r,
    I_INC64r,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32r0,
    I_MOV32ri,
    I_SUB32ri,
    I_SUB64ri32,
)
from .gen.registers import R_EFLAGS
from .mutate import insert_before
from .operands import CCODE, AddressProperties, RelocationType, add_reg_op, add_reg_res
from .policy import X86Policy, function_policy

type Replacement = tuple[MIOperationName, tuple[Value, ...], int | None]


def _incdec(wide: bool, amount: int) -> MIOperationName:
    return (
        (I_INC64r if wide else I_INC32r)
        if amount == 1
        else (I_DEC64r if wide else I_DEC32r)
    )


def _match_lea(operation: Operation, policy: X86Policy) -> Replacement | None:
    if len(operation.results) != 1:
        return None
    address = operation.properties.src
    assert isinstance(address, AddressProperties)
    constant = address.address
    if constant is not None and (
        constant.relocation is not RelocationType.ABSOLUTE
        or constant.symbol_or_stackaddress is not None
    ):
        return None
    amount = constant.offset if constant is not None else 0
    indexes: list[int] = []
    if address.base >= 0:
        indexes.append(address.base)
    if address.index >= 0:
        if address.scale == 0:
            indexes.append(address.index)
        elif address.scale == 1 and address.base == -1:
            indexes.extend((address.index, address.index))
        else:
            return None
    if not indexes or set(indexes) != set(range(len(operation.operands))):
        return None
    sources = tuple(operation.operands[index].value for index in indexes)
    register = assigned_register(operation.results[0])
    if register is None:
        return None
    if assigned_register(sources[0]) is not register:
        if len(sources) != 2 or assigned_register(sources[1]) is not register:
            return None
        sources = sources[::-1]
    wide = operation.name is I_LEA64r
    if len(sources) == 2:
        if amount != 0:
            return None
        return (I_ADD64rr if wide else I_ADD32rr), sources, None
    if amount == 0 or not -(1 << 31) <= amount < (1 << 31):
        return None
    if amount in (-1, 1) and policy.use_inc_dec:
        return _incdec(wide, amount), sources, None
    if -(1 << 31) < amount < 0:
        return (I_SUB64ri32 if wide else I_SUB32ri), sources, -amount
    return (I_ADD64ri32 if wide else I_ADD32ri), sources, amount


def _match_incdec(operation: Operation) -> Replacement | None:
    name = operation.name
    if name not in (I_ADD32ri, I_ADD64ri32, I_SUB32ri, I_SUB64ri32):
        return None
    if len(operation.operands) != 1 or len(operation.results) != 2:
        return None
    # INC/DEC preserve carry. ZF/SF/OF/PF agree with +/-1 arithmetic. AF can
    # also differ for ADD -1 / SUB -1, but no condition below reads it;
    # unknown consumers (e.g. LAHF) and edge uses veto the rewrite.
    for use in operation.results[1].uses:
        if not isinstance(use, OpOperand):
            return None
        condition = getattr(use.owner.properties, "cond", None)
        if not isinstance(condition, CCODE) or condition in (
            CCODE.BELOW,
            CCODE.ABOVE_EQUAL,
            CCODE.BELOW_EQUAL,
            CCODE.ABOVE,
        ):
            return None
    # Selection represents 32-bit negative immediates by their unsigned bits.
    amount = (operation.properties.src2 + (1 << 31)) % (1 << 32) - (1 << 31)
    if name in (I_SUB32ri, I_SUB64ri32):
        amount = -amount
    if amount not in (-1, 1):
        return None
    source = operation.operands[0].value
    register = assigned_register(operation.results[0])
    if register is None or assigned_register(source) is not register:
        return None
    wide = name in (I_ADD64ri32, I_SUB64ri32)
    return _incdec(wide, amount), (source,), None


def _replace(operation: Operation, match: Replacement) -> Operation:
    opcode, sources, immediate = match
    properties = (
        opcode.properties_type()
        if immediate is None
        else opcode.properties_type(src2=immediate)
    )
    replacement = Operation(opcode, None, properties)
    if sources:
        add_reg_op(replacement, opcode.OP_src1, sources[0])
    if len(sources) == 2:
        add_reg_op(replacement, opcode.OP_src2, sources[1])
    result = add_reg_res(replacement, opcode.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = assigned_register(operation.results[0])
    flags = add_reg_res(replacement, opcode.RES_EFLAGS)
    insert_before(operation, replacement)
    replace_uses_with(operation.results[0], result)
    if len(operation.results) == 2:
        replace_uses_with(operation.results[1], flags)
    invalidate_operation(operation)
    return replacement


def _match_zero(operation: Operation) -> Replacement | None:
    """`movl $0, %r`, which MOV32r0 (`xorl %r, %r`) does in fewer bytes."""
    if operation.name is not I_MOV32ri or operation.properties.src != 0:
        return None
    return I_MOV32r0, (), None


def _flags_live_at_exits(function: MIFunction) -> bool:
    # TODO: Compute precise inter-block register-unit liveness. Normally flags
    # are local, but MIR permits cross-block uses. If any exist, conservatively
    # mark EFLAGS live at every exit, including blocks only carrying them through.
    for block in function.blocks:
        values = [*block.arguments, *(r for op in block.operations for r in op.results)]
        for value in values:
            if assigned_register(value) is R_EFLAGS and any(
                not isinstance(use, OpOperand) or use.owner.block is not block
                for use in value.uses
            ):
                return True
    return False


def x86_late_combine(function: MIFunction, policy: X86Policy | None = None) -> None:
    """Simplify allocated arithmetic, preserving schedule and register assignments.

    `policy` defaults to the function's own (function_policy()).
    """
    if policy is None:
        policy = function_policy(function)
    if not function.has_property(SCHEDULED) or not function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("Late combining requires scheduled, allocated MIR")
    flags_live_at_exits: bool | None = None
    for block in function.blocks:
        live_units: int | None = None
        operations = block.operations.copy()
        for index in range(len(operations) - 1, -1, -1):
            operation = operations[index]
            match = None
            needs_dead_flags = False
            if operation.name in (I_LEA64_32r, I_LEA64r):
                match = _match_lea(operation, policy)
                needs_dead_flags = match is not None
            elif operation.name is I_MOV32ri:
                match = _match_zero(operation)
                needs_dead_flags = match is not None
            elif policy.use_inc_dec:
                match = _match_incdec(operation)
            if needs_dead_flags:
                if live_units is None:
                    if flags_live_at_exits is None:
                        flags_live_at_exits = _flags_live_at_exits(function)
                    live_units = R_EFLAGS.register_units if flags_live_at_exits else 0
                    for edge in block.outs:
                        for operand in edge.operands:
                            register = assigned_register(operand.value)
                            if register is not None:
                                live_units |= register.register_units
                    for later in reversed(operations[index + 1 :]):
                        live_units = step_backward(later, live_units)
                if live_units & R_EFLAGS.register_units:
                    match = None
            if match is not None:
                operation = _replace(operation, match)
                operations[index] = operation
            if live_units is not None:
                live_units = step_backward(operation, live_units)
