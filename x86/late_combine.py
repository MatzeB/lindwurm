"""Combine allocated x86 instructions with bounded local zero-move hoisting.

Run after register allocation and prologue/epilogue lowering. Coalesced 32/64-bit
LEAs become ADD/SUB, or INC/DEC when policy permits, a scaled index alone
becomes SHL, and `movl $0` becomes
MOV32r0, which emission writes as `xorl %r, %r`: shorter, and a zeroing idiom
the CPU resolves without executing it. Both introduce flags and so require
dead EFLAGS. ADD/SUB +/-1 can become INC/DEC if no consumer needs carry.
Zero moves can move before a local flags definition when their assigned
register is untouched across the move; all other instruction order is kept.
Whole-register GPR copies whose source and destination agree are removed.
Branch terminators and their ordered successor probabilities stay intact.
A shared base/index LEA folds into nearby local memory users when its source
registers keep their bits through the last address read.
Repeated vector zeroes reuse a prior zero in the same assigned register
within a bounded window, following only unique predecessors and stopping
at register writes, clobbers, block arguments, joins or cycles.
Widened SETCC results use a free pre-zeroed register where x86/setcc.py can
prove the added local lifetime safe, retaining SETCC+MOVZX otherwise.
An adjustment of RSP by one slot whose flags nobody reads becomes a push of
an ARBITRARY register (`pushq %rax`) or a pop into a register dead after
it, one byte instead of four; with no register dead the ADD stays.

Rewrite matchers query EFLAGS liveness after their instruction on demand,
pops that of the registers they may write. Each register query caches
block-exit facts and advances a backward cursor.
"""

from __future__ import annotations

from dataclasses import fields

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.arbitrary import arbitrary_value
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
)
from mir.registers import assigned_register, step_backward
from regalloc.post_regalloc_liveness import RegisterLivenessQuery

from .gen.instructions import (
    I_AVX_SET0,
    I_V_SET0,
    I_ADD32ri,
    I_ADD32rr,
    I_ADD64ri32,
    I_ADD64rr,
    I_DEC32r,
    I_DEC64r,
    I_INC32r,
    I_INC64r,
    I_LEA32r,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32r0,
    I_MOV32ri,
    I_MOV64rr,
    I_POP64r,
    I_PUSH64r,
    I_SHL32ri,
    I_SHL64ri,
    I_SUB32ri,
    I_SUB64ri32,
)
from .gen.registers import (
    CLS_GR64,
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
    R_RAX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_RSP,
)
from .mutate import insert_before
from .operands import (
    CCODE,
    AddressProperties,
    RelocationType,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from .policy import X86Policy, function_policy
from .setcc import fixup_setcc

type Replacement = tuple[MIOperationName, tuple[Value, ...], int | None]

SLOT_SIZE = 8

# The registers a pop may write: those of LLVM's findDeadCallerSavedReg()
# (GR64_TC) in its order, then R10, which a static chain may need but
# liveness shows when it does.
POP_REGISTERS = (R_RAX, R_RCX, R_RDX, R_RSI, R_RDI, R_R8, R_R9, R_R11, R_R10)


def _incdec(wide: bool, amount: int) -> MIOperationName:
    return (
        (I_INC64r if wide else I_INC32r)
        if amount == 1
        else (I_DEC64r if wide else I_DEC32r)
    )


def _match_lea(
    operation: Operation, policy: X86Policy, flags_liveness: RegisterLivenessQuery
) -> Replacement | None:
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
        elif address.base == -1 and amount == 0:
            return _match_scale(operation, address.index, address.scale, flags_liveness)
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
        if amount != 0 or flags_liveness.live_after(operation):
            return None
        return (I_ADD64rr if wide else I_ADD32rr), sources, None
    if amount == 0 or not -(1 << 31) <= amount < (1 << 31):
        return None
    if flags_liveness.live_after(operation):
        return None
    if amount in (-1, 1) and policy.use_inc_dec:
        return _incdec(wide, amount), sources, None
    if -(1 << 31) < amount < 0:
        return (I_SUB64ri32 if wide else I_SUB32ri), sources, -amount
    return (I_ADD64ri32 if wide else I_ADD32ri), sources, amount


def _match_scale(
    operation: Operation,
    index: int,
    shift: int,
    flags_liveness: RegisterLivenessQuery,
) -> Replacement | None:
    """`lea (,%r,4)` into its own index register is `shl $2, %r`."""
    if len(operation.operands) != 1 or index != 0:
        return None
    source = operation.operands[0].value
    register = assigned_register(operation.results[0])
    if register is None or assigned_register(source) is not register:
        return None
    if flags_liveness.live_after(operation):
        return None
    return (I_SHL64ri if operation.name is I_LEA64r else I_SHL32ri), (source,), shift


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


def _replace(operation: Operation, match: Replacement) -> None:
    opcode, sources, immediate = match
    properties = (
        opcode.properties_type()
        if immediate is None
        else opcode.properties_type(src2=immediate)
    )
    replacement = Operation(opcode, INVALID_BLOCK, properties)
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


def _match_zero(
    operation: Operation, flags_liveness: RegisterLivenessQuery
) -> Replacement | None:
    """`movl $0, %r`, which MOV32r0 (`xorl %r, %r`) does in fewer bytes."""
    if operation.name is not I_MOV32ri or operation.properties.src != 0:
        return None
    live = flags_liveness.live_after(operation)
    if live:
        register = assigned_register(operation.results[0])
        assert register is not None
        operations = operation.block.operations
        end = operations.index(operation)
        # Moving the constant extends its physical-register lifetime. No
        # crossed instruction may read, write, or clobber that register.
        # Stop at the nearest point with dead incoming flags, within a
        # bounded local window; flags live into the block cannot be erased.
        for index in range(end - 1, max(-1, end - 33), -1):
            previous = operations[index]
            touched = clobbered_register_units(previous)
            for value in (*previous.results, *(o.value for o in previous.operands)):
                assigned = assigned_register(value)
                if assigned is not None:
                    touched |= assigned.register_units
            if touched & register.register_units:
                return None
            live = step_backward(previous, live) & R_EFLAGS.register_units
            if not live:
                operations.pop(end)
                operations.insert(index, operation)
                flags_liveness.reset_cursor()
                break
        else:
            return None
    return I_MOV32r0, (), None


def _is_slot_adjustment(operation: Operation) -> bool:
    """`subq $8, %rsp` or `addq $8, %rsp` of the frame, which threads state,
    whose flags nobody reads."""
    if operation.name not in (I_ADD64ri32, I_SUB64ri32):
        return False
    if len(operation.results) != 3:
        return False
    if operation.properties.src2 != SLOT_SIZE or operation.results[1].uses:
        return False
    return (
        assigned_register(operation.results[0]) is R_RSP
        and assigned_register(operation.operands[0].value) is R_RSP
    )


def _replace_adjustment(
    adjustment: Operation, replacement: Operation, stack_pointer: Value, state: Value
) -> None:
    insert_before(adjustment, replacement)
    replace_uses_with(adjustment.results[0], stack_pointer)
    replace_uses_with(adjustment.results[2], state)
    invalidate_operation(adjustment)


def _push_slot(function: MIFunction, sub: Operation) -> None:
    """Allocate the slot with a push of bits nobody reads; emission names
    the first register of the class, `pushq %rax`, as LLVM does."""
    push = Operation(I_PUSH64r, INVALID_BLOCK, I_PUSH64r.properties_type())
    add_state_op(push, I_PUSH64r.OP_state, sub.operands[1].value)
    add_reg_op(push, I_PUSH64r.OP_RSP, sub.operands[0].value)
    add_reg_op(push, I_PUSH64r.OP_reg, arbitrary_value(function, CLS_GR64))
    state = add_state_res(push, I_PUSH64r.RES_state)
    stack_pointer = add_reg_res(push, I_PUSH64r.RES_RSP)
    _replace_adjustment(sub, push, stack_pointer, state)


def _pop_slot(add: Operation, liveness: RegisterLivenessQuery) -> None:
    """Release the slot with a pop into a register dead after `add`."""
    live = liveness.live_after(add)
    register = next((r for r in POP_REGISTERS if not r.register_units & live), None)
    if register is None:
        return
    pop = Operation(I_POP64r, INVALID_BLOCK, I_POP64r.properties_type())
    add_state_op(pop, I_POP64r.OP_state, add.operands[1].value)
    add_reg_op(pop, I_POP64r.OP_RSP, add.operands[0].value)
    state = add_state_res(pop, I_POP64r.RES_state)
    value = add_reg_res(pop, I_POP64r.RES_reg)
    assert isinstance(value.type, RegisterClassResult)
    value.type._register = register
    stack_pointer = add_reg_res(pop, I_POP64r.RES_RSP)
    _replace_adjustment(add, pop, stack_pointer, state)


def _previous_vector_zero(operation: Operation, entry: Block) -> Value | None:
    """A dominating zero whose assigned register is still zero here.

    Block arguments are writes on edges, including copies implicit in the
    edge transfer. Stop there rather than inferring their incoming values.
    A unique-predecessor walk cannot cross a join or a loop's entry.
    """
    register = assigned_register(operation.results[0])
    assert register is not None
    block = operation.block
    end = block.operations.index(operation)
    seen: set[Block] = set()
    budget = 64
    while block not in seen and budget:
        seen.add(block)
        for previous in reversed(block.operations[max(0, end - budget) : end]):
            if (
                previous.name is operation.name
                and assigned_register(previous.results[0]) is register
            ):
                return previous.results[0]
            written = clobbered_register_units(previous)
            for result in previous.results:
                assigned = assigned_register(result)
                if assigned is not None:
                    written |= assigned.register_units
            if written & register.register_units:
                return None
            budget -= 1
            if not budget:
                return None
        for argument in block.arguments:
            assigned = assigned_register(argument)
            if (
                assigned is not None
                and assigned.register_units & register.register_units
            ):
                return None
        if block is entry or len(block.ins) != 1:
            return None
        block = block.ins[0].source
        end = len(block.operations)
    return None


def _fold_shared_lea(operation: Operation) -> bool:
    """Fold a local shared base/index sum into its nearby memory readers.

    Source registers must retain their bits through the last reader. This
    proves that extending the assigned source lifetimes cannot cross a write.
    Limit both users and the scan, and leave other address forms unchanged.
    """
    if operation.name is not I_LEA64r or not 2 <= len(operation.results[0].uses) <= 8:
        return False
    address = operation.properties.src
    if address.base < 0 or address.index < 0 or address.segment is not None:
        return False
    if address.address is not None and (
        address.address.offset != 0
        or address.address.symbol_or_stackaddress is not None
        or address.address.relocation is not RelocationType.ABSOLUTE
    ):
        return False
    base = operation.operands[address.base].value
    index = operation.operands[address.index].value
    base_register = assigned_register(base)
    index_register = assigned_register(index)
    assert base_register is not None and index_register is not None
    units = base_register.register_units | index_register.register_units
    users: dict[Operation, AddressProperties] = {}
    for use in operation.results[0].uses:
        if not isinstance(use, OpOperand) or use.owner.block is not operation.block:
            return False
        user = use.owner
        if user in users:
            return False
        if user.name in (I_LEA32r, I_LEA64_32r, I_LEA64r):
            return False
        for field in fields(user.properties):
            memory = getattr(user.properties, field.name)
            if (
                type(memory) is AddressProperties
                and memory.base == use.number
                and memory.index < 0
            ):
                users[user] = memory
                break
        else:
            return False
    remaining = set(users)
    start = operation.block.operations.index(operation) + 1
    for following in operation.block.operations[start : start + 64]:
        remaining.discard(following)
        if not remaining:
            break
        written = clobbered_register_units(following)
        for result in following.results:
            register = assigned_register(result)
            if register is not None:
                written |= register.register_units
        if written & units:
            return False
    else:
        return False
    for user, memory in users.items():
        user.operands[memory.base].set(base)
        memory.index = add_mi_operand(
            user, RegisterClassOperand(CLS_GR64), index
        ).number
        memory.scale = address.scale
    invalidate_operation(operation)
    return True


def x86_late_combine(function: MIFunction, policy: X86Policy | None = None) -> None:
    """Simplify allocated arithmetic, preserving dependencies and assignments.

    `policy` defaults to the function's own (function_policy()).
    """
    if policy is None:
        policy = function_policy(function)
    if not function.has_property(SCHEDULED) or not function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("Late combining requires scheduled, allocated MIR")
    fixup_setcc(function)
    # Rewrites preserve EFLAGS liveness at boundaries and the query cursor:
    # new definitions only appear where flags are dead, and existing flag
    # consumers keep their inputs. The cursor sees replacements as it advances.
    flags_liveness = RegisterLivenessQuery(function, frozenset({R_EFLAGS}))
    # A pop only defines a register more: cached facts stay true, if
    # conservative, and the cursor steps across it.
    pop_liveness: RegisterLivenessQuery | None = None
    for block in function.blocks:
        for operation in reversed(block.operations.copy()):
            if operation.name in (I_V_SET0, I_AVX_SET0):
                previous = _previous_vector_zero(operation, function.entry())
                if previous is not None:
                    replace_uses_with(operation.results[0], previous)
                    invalidate_operation(operation)
                    continue
            if _is_slot_adjustment(operation):
                if operation.name is I_SUB64ri32:
                    _push_slot(function, operation)
                    continue
                if pop_liveness is None:
                    pop_liveness = RegisterLivenessQuery(
                        function, frozenset(POP_REGISTERS)
                    )
                _pop_slot(operation, pop_liveness)
                continue
            if operation.name is I_MOV64rr and assigned_register(
                operation.results[0]
            ) is assigned_register(operation.operands[0].value):
                replace_uses_with(operation.results[0], operation.operands[0].value)
                invalidate_operation(operation)
                continue
            match = None
            if operation.name in (I_LEA64_32r, I_LEA64r):
                if _fold_shared_lea(operation):
                    continue
                match = _match_lea(operation, policy, flags_liveness)
            elif operation.name is I_MOV32ri:
                match = _match_zero(operation, flags_liveness)
            elif policy.use_inc_dec:
                match = _match_incdec(operation)
            if match is not None:
                _replace(operation, match)
