"""Combine allocated x86 instructions with bounded local zero-move hoisting.

Run after register allocation and prologue/epilogue lowering. Coalesced 32/64-bit
LEAs become ADD/SUB, or INC/DEC when policy permits, a scaled index alone
becomes SHL, and a plain 64-bit base with no displacement becomes MOV without
changing flags (saving the SIB byte of an RSP base). `movl $0` becomes
MOV32r0, which emission writes as `xorl %r, %r`: shorter, and a zeroing idiom
the CPU resolves without executing it. Both introduce flags and so require
dead EFLAGS. ADD/SUB +/-1 can become INC/DEC if no consumer needs carry,
with a register and with a memory operand (`incl (%rdi)`, a byte less).
Zero moves can move before a local flags definition when their assigned
register is untouched across the move; all other instruction order is kept.
Whole-register GPR copies whose source and destination agree are removed,
and 32-bit ones (`movl %eax, %eax`, which clears the upper half) where the
upper half is known to be zero already (x86/extension_analysis.py) or no reader
looks at it.
An addition of a negation that nothing else reads becomes a subtraction,
as does a LEA that sums one, made in a copy, with another register.
Branch terminators and their ordered successor probabilities stay intact.
A shared base/index LEA folds into nearby local memory users when its source
registers keep their bits through the last address read.
On slow-three-operand tunings, a LEA with a base, index and displacement
can become a simpler LEA and an add when flags are dead.
Repeated constants, vector zeroes and general register immediates, and
repeated copies of a value, reuse a prior materialization of the same
bits in the same assigned register
within a bounded window, following only unique predecessors and stopping
at register writes, clobbers, block arguments, joins or cycles.
Widened SETCC results use a free pre-zeroed register where x86/setcc.py can
prove the added local lifetime safe, retaining SETCC+MOVZX otherwise.
An adjustment of RSP by one slot whose flags nobody reads becomes a push of
an ARBITRARY register (`pushq %rax`) or a pop into a register dead after
it, one byte instead of four; with no register dead the ADD stays.
A multiplication `imul $c, %x, %r` by c = 1 + f * 2**s (f 3, 5 or 9, 2**s
an index scale: 7, 11, 13, 19, 21, 37, 41, 73) whose flags nobody reads
becomes `lea (x,x,f-1), t; lea (x,t,2**s), r`, two cycles against three,
with t being r where r is not x's register, else a caller-saved register
dead after it; with none dead `imul` stays. CPUs with slow LEAs keep it.

Rewrite matchers query EFLAGS liveness after their instruction on demand,
pops that of the registers they may write. Each register query caches
block-exit facts and advances a backward cursor.
"""

from __future__ import annotations

from copy import copy
from dataclasses import fields
from typing import cast

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel.extensions import ExtensionKind
from mir import analyses
from mir.arbitrary import new_arbitrary
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
    operand_constraints,
)
from mir.mistate import StateType, input_state
from mir.registers import Register, assigned_register, step_backward
from mir.stack_model import StackContentsType
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.post_regalloc_liveness import RegisterLivenessQuery

from .backedge_shifts import hoist_hot_backedge_shifts
from .constant_broadcasts import shrink_vector_constant_reads
from .extension_analysis import KnownExtensions, x86_extension_rule
from .flags import reuse_surviving_comparisons, reuse_surviving_memory_comparisons
from .gen.features import X86Feature
from .gen.instructions import (
    I_AVX512_128_SET0,
    I_AVX512_256_SET0,
    I_AVX_SET0,
    I_V_SET0,
    I_ADD8mi,
    I_ADD16mi,
    I_ADD32mi,
    I_ADD32ri,
    I_ADD32rr,
    I_ADD64mi32,
    I_ADD64ri32,
    I_ADD64rr,
    I_DEC8m,
    I_DEC16m,
    I_DEC32m,
    I_DEC32r,
    I_DEC64m,
    I_DEC64r,
    I_IMUL32rri,
    I_IMUL64r,
    I_IMUL64rri32,
    I_INC8m,
    I_INC16m,
    I_INC32m,
    I_INC32r,
    I_INC64m,
    I_INC64r,
    I_LEA32r,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32mr,
    I_MOV32r0,
    I_MOV32ri,
    I_MOV32rm,
    I_MOV32rr,
    I_MOV64mr,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOV64rm,
    I_MOV64rr,
    I_MUL64r,
    I_NEG32r,
    I_NEG64r,
    I_POP64r,
    I_PUSH64r,
    I_SHL32ri,
    I_SHL64ri,
    I_SUB8mi,
    I_SUB16mi,
    I_SUB32mi,
    I_SUB32ri,
    I_SUB32rr,
    I_SUB64mi32,
    I_SUB64ri32,
    I_SUB64rr,
    LEA64rProperties,
    MOV32riProperties,
    MOV64ri32Properties,
    MOV64riProperties,
)
from .gen.registers import (
    CLS_GR64,
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
    R_R13,
    R_RAX,
    R_RBP,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_RSP,
)
from .mutate import insert_before, operand_bits
from .operands import (
    CCODE,
    AddressProperties,
    ConstantAddress,
    ImmediateSource2Properties,
    MemoryDestinationProperties,
    MemorySource1Properties,
    MemorySourceProperties,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    immediate_number,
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
    address = cast(MemorySourceProperties, operation.properties).src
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


def _slow_lea_offset(operation: Operation) -> int | None:
    """A three-input LEA with an encodable immediate and no state operands."""
    address = cast(MemorySourceProperties, operation.properties).src
    constant = address.address
    if (
        len(operation.operands) != 2
        or len(operation.results) != 1
        or address.base < 0
        or address.index < 0
        or address.base == address.index
        or address.segment is not None
        or constant is None
        or constant.relocation is not RelocationType.ABSOLUTE
        or constant.symbol_or_stackaddress is not None
        or constant.offset == 0
        or not -(1 << 31) <= constant.offset < 1 << 31
    ):
        return None
    return constant.offset


def _split_slow_lea(operation: Operation, amount: int, policy: X86Policy) -> None:
    """Rewrite a three-input LEA whose output can reuse its assigned register.

    As in LLVM's X86FixupLEAs, avoid RBP and R13 as the base of the new
    two-register LEA. With a scaled index, keep the displacement on the
    index and add the base separately if the assignment permits it.
    """
    lea = I_LEA64r if operation.name is I_LEA64r else I_LEA64_32r
    wide = lea is I_LEA64r
    address = cast(MemorySourceProperties, operation.properties).src
    base = operation.operands[address.base].value
    index = operation.operands[address.index].value
    dest = assigned_register(operation.results[0])
    base_reg = assigned_register(base)
    index_reg = assigned_register(index)
    assert dest is not None
    if base_reg is None or index_reg is None:
        return  # An uncommitted ARBITRARY has no register to choose by.
    scale = address.scale
    add_base = False
    if scale == 0 and base_reg is index_reg:
        # x + x + amount uses a single scaled term.
        prefix_base, scale = None, 1
        displacement = address.address
        suffix = None
    else:
        prefix_base, displacement = base, None
        if base_reg in (R_RBP, R_R13):
            if scale == 0 and index_reg not in (R_RBP, R_R13):
                prefix_base, index = index, base
            elif wide and dest is not base_reg:
                prefix_base, displacement = None, address.address
                add_base = True
            else:
                return
        if add_base:
            suffix = I_ADD64rr
        elif policy.use_inc_dec and amount in (-1, 1):
            suffix = _incdec(wide, amount)
        else:
            suffix = I_ADD64ri32 if wide else I_ADD32ri

    prefix = Operation(lea, INVALID_BLOCK, lea.properties_type())
    add_address_op(prefix, lea.OP_src, displacement, prefix_base, index, scale)
    result = add_reg_res(prefix, lea.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = dest
    insert_before(operation, prefix)
    if suffix is None:
        replace_uses_with(operation.results[0], result)
        invalidate_operation(operation)
    elif add_base:
        _replace(operation, (suffix, (result, base), None))
    else:
        immediate = amount if suffix in (I_ADD64ri32, I_ADD32ri) else None
        _replace(operation, (suffix, (result,), immediate))


def _carry_unread(flags: Value) -> bool:
    """Whether the readers of an addition's or subtraction's `flags` get the
    same from INC/DEC, which preserve carry. ZF/SF/OF/PF agree with +/-1
    arithmetic. AF can also differ for ADD -1 / SUB -1, but no condition
    below reads it; unknown consumers (e.g. LAHF) and edge uses veto the
    rewrite."""
    for use in flags.uses:
        if not isinstance(use, OpOperand):
            return False
        condition = getattr(use.owner.properties, "cond", None)
        if not isinstance(condition, CCODE) or condition in (
            CCODE.BELOW,
            CCODE.ABOVE_EQUAL,
            CCODE.BELOW_EQUAL,
            CCODE.ABOVE,
        ):
            return False
    return True


# An addition to memory or a subtraction from it, with the INC and DEC that
# replace it for +1 and -1 and the bits of its immediate.
_MEMORY_INCDEC = {
    I_ADD8mi: (I_INC8m, I_DEC8m, 8),
    I_ADD16mi: (I_INC16m, I_DEC16m, 16),
    I_ADD32mi: (I_INC32m, I_DEC32m, 32),
    I_ADD64mi32: (I_INC64m, I_DEC64m, 32),
    I_SUB8mi: (I_DEC8m, I_INC8m, 8),
    I_SUB16mi: (I_DEC16m, I_INC16m, 16),
    I_SUB32mi: (I_DEC32m, I_INC32m, 32),
    I_SUB64mi32: (I_DEC64m, I_INC64m, 32),
}


def _memory_incdec(operation: Operation) -> Operation:
    """`incl mem` for `addl $1, mem`, one byte less; the operation as it is
    now."""
    forms = _MEMORY_INCDEC.get(cast(MIOperationName, operation.name))
    if forms is None or len(operation.results) != 2:
        return operation
    increment, decrement, bits = forms
    if not _carry_unread(operation.results[1]):
        return operation
    # Selection represents negative immediates by their unsigned bits too.
    half = 1 << (bits - 1)
    immediate = immediate_number(
        cast(ImmediateSource2Properties, operation.properties).src2
    )
    if immediate is None:
        return operation
    amount = (immediate + half) % (1 << bits) - half
    if amount not in (-1, 1):
        return operation
    opcode = increment if amount == 1 else decrement
    replacement = Operation(opcode, INVALID_BLOCK, opcode.properties_type())
    # The state and the registers of the address, in the same places.
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        assert constraint is not None
        add_mi_operand(replacement, copy(constraint)).set(operand.value)
    old = cast(MemorySource1Properties, operation.properties).src1
    new = cast(MemorySource1Properties, replacement.properties).src1
    new.address = copy(old.address)
    new.base = old.base
    new.index = old.index
    new.scale = old.scale
    new.segment = old.segment
    state = add_state_res(replacement, opcode.RES_state)
    flags = add_reg_res(replacement, opcode.RES_EFLAGS)
    insert_before(operation, replacement)
    replace_uses_with(operation.results[0], state)
    replace_uses_with(operation.results[1], flags)
    invalidate_operation(operation)
    return replacement


def _match_incdec(operation: Operation) -> Replacement | None:
    name = operation.name
    if name not in (I_ADD32ri, I_ADD64ri32, I_SUB32ri, I_SUB64ri32):
        return None
    if len(operation.operands) != 1 or len(operation.results) != 2:
        return None
    if not _carry_unread(operation.results[1]):
        return None
    # Selection represents 32-bit negative immediates by their unsigned bits.
    immediate = immediate_number(
        cast(ImmediateSource2Properties, operation.properties).src2
    )
    if immediate is None:
        return None
    amount = (immediate + (1 << 31)) % (1 << 32) - (1 << 31)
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
    return replacement


# An addition of a negation, and the subtraction that replaces both.
_NEGATED_ADDS = {
    I_ADD64rr: (I_NEG64r, I_SUB64rr),
    I_ADD32rr: (I_NEG32r, I_SUB32rr),
}


def _negation(value: Value, name: MIOperationName, block: Block) -> Operation | None:
    """The NEG in `block` that defines `value` for one reader, and whose
    flags nobody reads."""
    negation = value.owner
    if (
        not isinstance(negation, Operation)
        or negation.name is not name
        or negation.block is not block
        or len(value.uses) != 1
        or negation.results[1].uses
    ):
        return None
    return negation


def _keeps_register(source: Value, start: Operation, end: Operation) -> bool:
    """Whether nothing between `start` and `end` in their block writes the
    register of `source`."""
    register = assigned_register(source)
    if register is None:
        return False
    operations = start.block.operations
    for between in operations[operations.index(start) + 1 : operations.index(end)]:
        written = clobbered_register_units(between)
        for result in between.results:
            assigned = assigned_register(result)
            if assigned is not None:
                written |= assigned.register_units
        if written & register.register_units:
            return False
    return True


def _subtraction(
    operation: Operation, subtract: MIOperationName, minuend: Value, source: Value
) -> None:
    """Replace `operation`, an addition, with `minuend - source` in its
    register."""
    replacement = Operation(subtract, INVALID_BLOCK, subtract.properties_type())
    add_reg_op(replacement, subtract.OP_src1, minuend)
    add_reg_op(replacement, subtract.OP_src2, source)
    result = add_reg_res(replacement, subtract.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = assigned_register(operation.results[0])
    add_reg_res(replacement, subtract.RES_EFLAGS)
    insert_before(operation, replacement)
    replace_uses_with(operation.results[0], result)
    invalidate_operation(operation)


def _copied_negation(
    value: Value, operation: Operation, extensions: KnownExtensions
) -> tuple[Operation, Operation, Value] | None:
    """The NEG64r of `value` in `mov %x, %r; neg %r` that only `operation`
    reads, the copy, and `%x`, where `%x` keeps its register up to
    `operation`, which writes another one. The copy may be `movl` where the
    upper half of `%x` is zero (`extensions`)."""
    negation = _negation(value, I_NEG64r, operation.block)
    if negation is None:
        return None
    copy = negation.operands[0].value.owner
    if (
        not isinstance(copy, Operation)
        or copy.name not in (I_MOV64rr, I_MOV32rr)
        or copy.block is not operation.block
        or len(copy.results[0].uses) != 1
    ):
        return None
    source = copy.operands[0].value
    if copy.name is I_MOV32rr and not extensions.is_extended(
        source, 32, ExtensionKind.ZERO, 64
    ):
        return None
    if assigned_register(source) is assigned_register(
        operation.results[0]
    ) or not _keeps_register(source, copy, operation):
        return None
    return negation, copy, source


def _subtract_copied(
    operation: Operation,
    minuend: Value,
    found: tuple[Operation, Operation, Value],
) -> None:
    """Replace `operation`, which adds the negation of `found` to `minuend`,
    with `mov %minuend, %d; sub %x, %d` in its register `%d`."""
    negation, copy, source = found
    register = assigned_register(operation.results[0])
    if assigned_register(minuend) is not register:
        move = Operation(I_MOV64rr, INVALID_BLOCK, I_MOV64rr.properties_type())
        add_reg_op(move, I_MOV64rr.OP_src, minuend)
        minuend = add_reg_res(move, I_MOV64rr.RES_dst)
        assert isinstance(minuend.type, RegisterClassResult)
        minuend.type._register = register
        insert_before(operation, move)
    _subtraction(operation, I_SUB64rr, minuend, source)
    invalidate_operation(negation)
    invalidate_operation(copy)


def _negated_lea(operation: Operation) -> tuple[Value, Value] | None:
    """The two summands of `lea (%b, %i), %d`, a 64-bit sum of two registers
    with no displacement, or None."""
    if operation.name is not I_LEA64r or len(operation.operands) != 2:
        return None
    address = operation.props(LEA64rProperties).src
    assert isinstance(address, AddressProperties)
    if (
        address.address is not None
        or address.segment is not None
        or address.scale != 0
        or {address.base, address.index} != {0, 1}
    ):
        return None
    return operation.operands[0].value, operation.operands[1].value


def _fold_negation(
    operation: Operation,
    extensions: KnownExtensions,
    flags_liveness: RegisterLivenessQuery,
) -> bool:
    """An addition of a negation that nothing else reads, where neither
    reads flags, is a subtraction, as GEPs that step back by an amount
    select (zstd's bit-stream reloads, `ptr -= bitsConsumed >> 3`):

    - `neg %r; add %r, %d` is `sub %r, %d`. The register keeps the value
      before the negation until the SUB, for exactly as long as it held
      the negation.
    - `mov %x, %r; neg %r; add %b, %r` is `mov %b, %r; sub %x, %r` at the
      ADD, where nothing in between writes the register of `%x`. The copy
      may be `movl` where the upper half of `%x` is zero (`extensions`).
    - `mov %x, %r; neg %r; lea (%b, %r), %d` likewise is `mov %b, %d;
      sub %x, %d`, or `sub %x, %d` alone where `%b` is in `%d`, when the
      flags are dead after the LEA: the allocator gave the negation a
      register of its own, which it may where the sum is a join's argument
      it homes elsewhere.

    No assignment changes. Selection keeps the LEA, which ties no register:
    a SUB selected there instead made the allocator copy and spill around
    it."""
    summands = _negated_lea(operation)
    if summands is not None:
        first, second = summands
        found = _copied_negation(first, operation, extensions)
        if found is None:
            first, second = second, first
            found = _copied_negation(first, operation, extensions)
        if found is None or flags_liveness.live_after(operation):
            return False
        _subtract_copied(operation, second, found)
        return True
    forms = _NEGATED_ADDS.get(operation.name)
    if forms is None or operation.results[1].uses:
        return False
    negation_name, subtract = forms
    block = operation.block
    negation = _negation(operation.operands[1].value, negation_name, block)
    if negation is not None:
        source = negation.operands[0].value
        # An uncommitted ARBITRARY has no register.
        assert assigned_register(source) in (
            None,
            assigned_register(negation.results[0]),
        )
        _subtraction(operation, subtract, operation.operands[0].value, source)
        invalidate_operation(negation)
        return True
    if operation.name is not I_ADD64rr:
        return False
    found = _copied_negation(operation.operands[0].value, operation, extensions)
    if found is None:
        return False
    _subtract_copied(operation, operation.operands[1].value, found)
    return True


def _match_zero(
    operation: Operation, flags_liveness: RegisterLivenessQuery
) -> Replacement | None:
    """`movl $0, %r`, which MOV32r0 (`xorl %r, %r`) does in fewer bytes."""
    if operation.name is not I_MOV32ri or operation.props(MOV32riProperties).src != 0:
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


def _slot_adjustment(operation: Operation) -> int:
    """By how much `operation` moves the frame's stack pointer if it is by
    one slot: `subq $8, %rsp` or `addq $8, %rsp`, which thread state and
    whose flags nobody reads, or the `leaq -8(%rsp), %rsp` or `leaq
    8(%rsp), %rsp` of a frame set up where flags are live
    (x86/prologue_epilogue.py); 0 for anything else."""
    if operation.name in (I_ADD64ri32, I_SUB64ri32):
        if len(operation.results) != 3:
            return 0
        if (
            cast(ImmediateSource2Properties, operation.properties).src2 != SLOT_SIZE
            or operation.results[1].uses
        ):
            return 0
        size = SLOT_SIZE if operation.name is I_ADD64ri32 else -SLOT_SIZE
    elif operation.name is I_LEA64r:
        address = operation.props(LEA64rProperties).src
        constant = address.address
        if (
            len(operation.results) != 2
            or len(operation.operands) != 2
            or address.base != 0
            or address.index != -1
            or address.segment is not None
            or not isinstance(constant, ConstantAddress)
            or constant.relocation is not RelocationType.ABSOLUTE
            or constant.symbol_or_stackaddress is not None
            or abs(constant.offset) != SLOT_SIZE
        ):
            return 0
        size = constant.offset
    else:
        return 0
    if (
        assigned_register(operation.results[0]) is R_RSP
        and assigned_register(operation.operands[0].value) is R_RSP
    ):
        return size
    return 0


def _replace_adjustment(
    adjustment: Operation, replacement: Operation, stack_pointer: Value, state: Value
) -> None:
    insert_before(adjustment, replacement)
    replace_uses_with(adjustment.results[0], stack_pointer)
    replace_uses_with(adjustment.results[-1], state)
    invalidate_operation(adjustment)


def _push_slot(sub: Operation) -> None:
    """Allocate the slot with a push of bits nobody reads; emission names
    the first register of the class, `pushq %rax`, as LLVM does."""
    push = Operation(I_PUSH64r, INVALID_BLOCK, I_PUSH64r.properties_type())
    add_state_op(push, I_PUSH64r.OP_state, sub.operands[1].value)
    add_reg_op(push, I_PUSH64r.OP_RSP, sub.operands[0].value)
    add_reg_op(push, I_PUSH64r.OP_reg, new_arbitrary(sub.block, CLS_GR64, before=sub))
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


# Factors 1 + f * 2**s, f a LEA factor (3, 5, 9) and 2**s an index scale,
# with the index shifts of their two LEAs: `lea (x,x,f-1), t` and `lea
# (x,t,2**s), r`. 25 (1 + 3 * 8) is 5 * 5 to selection and never reaches
# here as `imul`.
_SUM_FACTORS = {
    1 + (factor << shift): ((factor - 1).bit_length() - 1, shift)
    for factor in (3, 5, 9)
    for shift in (1, 2, 3)
}


def _sum_factor(operation: Operation, policy: X86Policy) -> tuple[int, int] | None:
    """The index shifts of the two LEAs that compute `imul $c, %x, %r` for a
    factor c of `_SUM_FACTORS`, if its flags are unread and the CPU's LEAs
    are fast (LLVM's TuningSlowLEA)."""
    if operation.name not in (I_IMUL64rri32, I_IMUL32rri):
        return None
    if X86Feature.TuningSlowLEA in policy.features or operation.results[1].uses:
        return None
    factor = immediate_number(
        cast(ImmediateSource2Properties, operation.properties).src2
    )
    return None if factor is None else _SUM_FACTORS.get(factor)


def _split_multiply(
    operation: Operation, shifts: tuple[int, int], scratch: Register
) -> None:
    """Replace `imul $c, %x, %r` by `lea (x,x,f-1), scratch` and `lea
    (x,scratch,2**s), r`."""
    lea = I_LEA64r if operation.name is I_IMUL64rri32 else I_LEA64_32r
    source = operation.operands[0].value
    value = source
    registers = (scratch, assigned_register(operation.results[0]))
    for shift, register in zip(shifts, registers, strict=True):
        step = Operation(lea, INVALID_BLOCK, lea.properties_type())
        add_address_op(step, lea.OP_src, None, source, value, shift)
        value = add_reg_res(step, lea.RES_dst)
        assert isinstance(value.type, RegisterClassResult)
        value.type._register = register
        insert_before(operation, step)
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)


def _multiply_scratch(
    operation: Operation, liveness: RegisterLivenessQuery
) -> Register | None:
    """A register for the first LEA of `_split_multiply()` that holds
    nothing the LEAs or later code read: a caller-saved one dead after
    `imul $c, %x, %x`, as `_pop_slot()` takes."""
    source = assigned_register(operation.operands[0].value)
    assert source is not None
    live = liveness.live_after(operation)
    return next(
        (
            register
            for register in POP_REGISTERS
            if not register.register_units & (live | source.register_units)
        ),
        None,
    )


def _place_multiply_constant(operation: Operation) -> None:
    """Put an already local, dying MOVABS in RAX instead of copying x there.

    Full signed and unsigned products are symmetric, including their high
    halves and defined flags. Exclusive uses avoid extra rematerialization;
    the original variable's physical register must survive until the multiply.
    """
    if operation.name not in (I_IMUL64r, I_MUL64r) or len(operation.operands) != 2:
        return
    copied, constant = (operand.value for operand in operation.operands)
    move, immediate = copied.owner, constant.owner
    if (
        not isinstance(move, Operation)
        or move.name is not I_MOV64rr
        or len(move.operands) != 1
        or len(move.results) != 1
        or len(copied.uses) != 1
        or not isinstance(immediate, Operation)
        or immediate.name is not I_MOV64ri
        or immediate.operands
        or len(immediate.results) != 1
        or len(constant.uses) != 1
        or move.block is not operation.block
        or immediate.block is not operation.block
    ):
        return
    variable = move.operands[0].value
    register = assigned_register(variable)
    if register is None:
        return  # An uncommitted ARBITRARY.
    if register.register_units & R_RAX.register_units:
        return  # Materializing the constant would overwrite the variable.
    operations = operation.block.operations
    end = operations.index(operation)
    start = max(0, end - 8)
    window = operations[start:end]
    if move not in window or immediate not in window:
        return
    if window.index(immediate) < window.index(move):
        return  # An earlier MOVABS could overwrite a still-live old RAX.
    # Removing the copy and retargeting MOVABS may expose x's old register.
    # Ignore those two writes, but reject every other overlapping definition.
    for between in window[window.index(move) + 1 :]:
        if between is immediate:
            continue
        written = clobbered_register_units(between)
        for result in between.results:
            assigned = assigned_register(result)
            if assigned is not None:
                written |= assigned.register_units
        if written & register.register_units:
            return
    assert isinstance(constant.type, RegisterClassResult)
    constant.type._register = R_RAX
    operation.operands[0].set(constant)
    operation.operands[1].set(variable)
    invalidate_operation(move)


# Vector zeroing pseudos; AVX-512's are what allocation rematerializes in
# xmm16 to xmm31 (x86/evex.py).
_VECTOR_ZEROS = (I_V_SET0, I_AVX_SET0, I_AVX512_128_SET0, I_AVX512_256_SET0)
_MASK32 = (1 << 32) - 1
_MASK64 = (1 << 64) - 1


def _constant_contents(operation: Operation) -> tuple[object, int] | None:
    """What a constant materialization leaves in its register: a kind and
    the bits, equal for instructions that leave the same contents in
    registers of the same view, None for anything else. MOV32r0, which
    late combining makes of `movl $0`, holds what that held."""
    name = operation.name
    if name in _VECTOR_ZEROS:
        return name, 0
    if name is I_MOV32r0:
        return I_MOV32ri, 0
    if name is I_MOV32ri:
        source = operation.props(MOV32riProperties).src
        return (I_MOV32ri, source & _MASK32) if isinstance(source, int) else None
    if name is I_MOV64ri32:
        source = operation.props(MOV64ri32Properties).src
        return (name, source & _MASK64) if isinstance(source, int) else None
    if name is I_MOV64ri:
        source = operation.props(MOV64riProperties).src
        return (name, source & _MASK64) if isinstance(source, int) else None
    return None


def _repeated_contents(operation: Operation) -> tuple[object, object] | None:
    """What `operation` leaves in its register, for finding an earlier
    instruction that left the same: a constant (_constant_contents()), or
    a copy of a value. A copy into a register that still holds the copied
    value is repeated where hoisting edge moves put the same copy in front
    of two branches one after the other."""
    contents = _constant_contents(operation)
    if contents is not None:
        return contents
    if operation.name in (I_MOV64rr, I_MOV32rr) and len(operation.operands) == 1:
        return operation.name, operation.operands[0].value
    return None


def _same_view(a: Value, b: Value) -> bool:
    a_type, b_type = a.type, b.type
    return (
        isinstance(a_type, RegisterClassResult)
        and isinstance(b_type, RegisterClassResult)
        and a_type.register_class is b_type.register_class
        and a_type.subregister_index is b_type.subregister_index
    )


def _previous_constant(operation: Operation, entry: Block) -> Value | None:
    """A dominating materialization of the same constant, or copy of the
    same value, whose assigned register still holds it here. The copied
    value is still in its own register, as `operation` reads it there.

    Block arguments are writes on edges, including copies implicit in the
    edge transfer. Stop there rather than inferring their incoming values.
    A unique-predecessor walk cannot cross a join or a loop's entry.
    """
    contents = _repeated_contents(operation)
    if contents is None or any(result.uses for result in operation.results[1:]):
        # A flags result someone reads must stay.
        return None
    result = operation.results[0]
    register = assigned_register(result)
    assert register is not None
    block = operation.block
    end = block.operations.index(operation)
    seen: set[Block] = set()
    budget = 64
    while block not in seen and budget:
        seen.add(block)
        for previous in reversed(block.operations[max(0, end - budget) : end]):
            if (
                previous.results
                and assigned_register(previous.results[0]) is register
                and _repeated_contents(previous) == contents
                and (
                    operation.name in _VECTOR_ZEROS
                    or _same_view(previous.results[0], result)
                )
            ):
                return previous.results[0]
            written = clobbered_register_units(previous)
            for value in previous.results:
                assigned = assigned_register(value)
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
    """Fold a shared sum into memory readers, or doubling into two LEAs.

    Source registers must retain their bits through the last reader. This
    proves that extending the assigned source lifetimes cannot cross a write.
    Limit both users and the scan, and leave other address forms unchanged.
    """
    if operation.name is not I_LEA64r or not 2 <= len(operation.results[0].uses) <= 8:
        return False
    address = operation.props(LEA64rProperties).src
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
    if base_register is None or index_register is None:
        # An uncommitted ARBITRARY: each of the users would read other bits.
        return False
    units = base_register.register_units | index_register.register_units
    users: dict[Operation, AddressProperties] = {}
    for use in operation.results[0].uses:
        if not isinstance(use, OpOperand) or use.owner.block is not operation.block:
            return False
        user = use.owner
        if user in users:
            return False
        # Two displacement LEAs can each read x+x directly. Their SIB
        # bytes cost less than keeping the shared doubling instruction.
        # Do not generalize this to arbitrary fanout, narrowing or frame
        # anchors, where bytes or dependencies could increase.
        if user.name in (I_LEA32r, I_LEA64_32r, I_LEA64r) and (
            user.name is not I_LEA64r
            or len(user.results) != 1
            or len(user.operands) != 1
            or len(operation.results) != 1
            or len(operation.operands) != len({address.base, address.index})
            or len(operation.results[0].uses) != 2
            or base is not index
            or address.scale != 0
            or any(
                not isinstance(other, OpOperand) or other.owner.name is not I_LEA64r
                for other in operation.results[0].uses
            )
        ):
            return False
        for field in fields(user.props(MIOperationProperties)):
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


def _identity_copy(operation: Operation, extensions: KnownExtensions) -> bool:
    """Whether `operation` copies a register onto itself and changes none of
    its bits that are read: a `movl` clears the upper half, which matters
    unless it is zero already or every reader reads 32 bits or fewer. A
    reader through a block argument counts as whole, so the facts of values
    behind it stay what they were."""
    if operation.name not in (I_MOV64rr, I_MOV32rr):
        return False
    if len(operation.operands) != 1:
        return False  # Keep explicit frame/state dependencies on a copy.
    source = operation.operands[0].value
    if assigned_register(operation.results[0]) is not assigned_register(source):
        return False
    if operation.name is I_MOV64rr:
        return True
    return all(
        isinstance(use, OpOperand) and operand_bits(use.owner, use.number) is not None
        for use in operation.results[0].uses
    ) or extensions.is_extended(source, 32, ExtensionKind.ZERO, 64)


def _fold_unchanged_private_reload(
    operation: Operation, extensions: KnownExtensions
) -> None:
    """Remove a contents-SSA reload back into its still-unchanged register.

    SETCC pre-zeroing can move a temporary out of the register whose value
    allocation preserved with this spill/reload pair. Keep the spill: later
    paths may still need its version. A dword reload also clears the upper
    half, so require that fact already or only narrow readers.
    """
    if operation.name not in (I_MOV32rm, I_MOV64rm) or len(operation.results) != 2:
        return
    if (
        sum(isinstance(operand.value.type, StateType) for operand in operation.operands)
        != 1
    ):
        return  # Retain additional ABI/frame ordering dependencies.
    versions = [
        operand.value
        for operand in operation.operands
        if isinstance(operand.value.type, StackContentsType)
    ]
    if len(versions) != 1:
        return
    store = versions[0].owner
    if (
        not isinstance(store, Operation)
        or store.name is not (I_MOV32mr if operation.name is I_MOV32rm else I_MOV64mr)
        or store.block is not operation.block
    ):
        return
    operations = operation.block.operations
    distance = operations.index(operation) - operations.index(store)
    if not 0 < distance <= 64:
        return
    load_address = cast(MemorySourceProperties, operation.properties).src
    store_address = cast(MemoryDestinationProperties, store.properties).dst
    if (
        load_address.address != store_address.address
        or load_address.scale != store_address.scale
        or load_address.segment is not store_address.segment
    ):
        return
    for a, b in (
        (load_address.base, store_address.base),
        (load_address.index, store_address.index),
    ):
        if (a < 0) != (b < 0) or (
            a >= 0 and operation.operands[a].value is not store.operands[b].value
        ):
            return
    source = store.operands[1].value
    result = operation.results[1]
    if assigned_register(source) is not assigned_register(result):
        return
    if not _keeps_register(source, store, operation):
        return
    if operation.name is I_MOV32rm and not (
        all(
            isinstance(use, OpOperand)
            and operand_bits(use.owner, use.number) is not None
            for use in result.uses
        )
        or extensions.is_extended(source, 32, ExtensionKind.ZERO, 64)
    ):
        return
    replace_uses_with(result, source)
    replace_uses_with(operation.results[0], input_state(operation))
    invalidate_operation(operation)


def _fold_round_trip_copy(operation: Operation) -> None:
    """Drop a whole-register copy back to an unchanged original register.

    Tail duplication can expose an edge permutation immediately followed by
    its inverse. The intermediate copy may disappear too when no other use
    needs it. Partial-register writes and calls are checked by their complete
    written-register units in _keeps_register().
    """
    if operation.name is not I_MOV64rr or len(operation.operands) != 1:
        return
    previous = operation.operands[0].value.owner
    if (
        not isinstance(previous, Operation)
        or previous.name is not I_MOV64rr
        or len(previous.operands) != 1
        or previous.block is not operation.block
    ):
        return
    original = previous.operands[0].value
    if assigned_register(operation.results[0]) is not assigned_register(original):
        return
    if not _keeps_register(original, previous, operation):
        return
    replace_uses_with(operation.results[0], original)
    invalidate_operation(operation)
    if not previous.results[0].uses:
        invalidate_operation(previous)


def _copy_lea(operation: Operation) -> Operation:
    """A plain 64-bit base with zero displacement is a flag-preserving copy.

    In particular MOV avoids LEA's SIB byte for an RSP base. Preserve frame
    dependencies; keep state-producing anchors and other address forms intact.
    """
    if operation.name is not I_LEA64r or len(operation.results) != 1:
        return operation
    address = operation.props(LEA64rProperties).src
    if address.base < 0 or address.index != -1 or address.segment is not None:
        return operation
    constraints = operand_constraints(operation)
    if any(
        not isinstance(constraint, StateType)
        for index, constraint in enumerate(constraints)
        if index != address.base
    ):
        return operation
    constant = address.address
    if constant is not None and (
        constant.offset != 0
        or constant.symbol_or_stackaddress is not None
        or constant.relocation is not RelocationType.ABSOLUTE
    ):
        return operation
    replacement = Operation(I_MOV64rr, INVALID_BLOCK, I_MOV64rr.properties_type())
    add_reg_op(replacement, I_MOV64rr.OP_src, operation.operands[address.base].value)
    for index, operand in enumerate(operation.operands):
        if index != address.base:
            constraint = constraints[index]
            assert isinstance(constraint, StateType)
            add_mi_operand(replacement, constraint, operand.value)
    result = add_reg_res(replacement, I_MOV64rr.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = assigned_register(operation.results[0])
    insert_before(operation, replacement)
    replace_uses_with(operation.results[0], result)
    invalidate_operation(operation)
    return replacement


@managed_pass
def x86_late_combine(
    function: MIFunction,
    policy: X86Policy | None = None,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Simplify allocated arithmetic, preserving dependencies and assignments.

    `policy` defaults to the function's own (function_policy()).
    """
    analyses.preserve_flow(am)
    if policy is None:
        policy = function_policy(function)
    if not function.has_property(SCHEDULED) or not function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("Late combining requires scheduled, allocated MIR")
    reuse_surviving_memory_comparisons(function)
    fixup_setcc(function)
    reuse_surviving_comparisons(function)
    for block in function.blocks:
        for operation in block.operations.copy():
            if operation.block is block:
                _fold_round_trip_copy(operation)
    # Removing a reload extends the original register's lifetime backwards.
    # Do this before constructing cached physical-register liveness queries.
    reload_extensions = KnownExtensions(x86_extension_rule, infer_argument_cycles=True)
    for block in function.blocks:
        for operation in reversed(block.operations.copy()):
            if operation.block is block:
                _fold_unchanged_private_reload(operation, reload_extensions)
    hoist_hot_backedge_shifts(function, am)
    for block in function.blocks:
        for operation in block.operations.copy():
            _place_multiply_constant(operation)
    # Rewrites preserve EFLAGS liveness at boundaries and the query cursor:
    # new definitions only appear where flags are dead, and existing flag
    # consumers keep their inputs. The cursor sees replacements as it advances.
    flags_liveness = RegisterLivenessQuery(function, frozenset({R_EFLAGS}))
    # A pop only defines a register more: cached facts stay true, if
    # conservative, and the cursor steps across it.
    pop_liveness: RegisterLivenessQuery | None = None
    # Removing an identity copy leaves its readers a value with the same
    # facts, so they stay true.
    # Allocation fixed copy locations and spill widths. Cyclic facts can now
    # remove identity copies without widening values preserved across calls.
    extensions = KnownExtensions(x86_extension_rule, infer_argument_cycles=True)
    # Apply length-growing splits after the liveness walk so the backward
    # cursor does not need to rescan the block after each insertion.
    slow_leas: list[tuple[Operation, int]] = []
    split_slow_leas = (
        X86Feature.TuningSlow3OpsLEA in policy.features
        and X86Feature.TuningSlowLEA not in policy.features
    )
    for block in function.blocks:
        for operation in reversed(block.operations.copy()):
            if operation.block is not block:
                continue  # A negation _fold_negation() removed.
            operation = _copy_lea(operation)
            if _repeated_contents(operation) is not None:
                previous = _previous_constant(operation, function.entry())
                if previous is not None:
                    replace_uses_with(operation.results[0], previous)
                    invalidate_operation(operation)
                    continue
            adjustment = _slot_adjustment(operation)
            if adjustment:
                if adjustment < 0:
                    _push_slot(operation)
                    continue
                if pop_liveness is None:
                    pop_liveness = RegisterLivenessQuery(
                        function, frozenset(POP_REGISTERS)
                    )
                _pop_slot(operation, pop_liveness)
                continue
            if _identity_copy(operation, extensions):
                replace_uses_with(operation.results[0], operation.operands[0].value)
                invalidate_operation(operation)
                continue
            shifts = _sum_factor(operation, policy)
            if shifts is not None:
                scratch = assigned_register(operation.results[0])
                assert scratch is not None
                source = assigned_register(operation.operands[0].value)
                if source is None:
                    # An uncommitted ARBITRARY, which the LEAs would read
                    # more than once.
                    continue
                if scratch.register_units & source.register_units:
                    if pop_liveness is None:
                        pop_liveness = RegisterLivenessQuery(
                            function, frozenset(POP_REGISTERS)
                        )
                    scratch = _multiply_scratch(operation, pop_liveness)
                if scratch is not None:
                    _split_multiply(operation, shifts, scratch)
                continue
            match = None
            if operation.name in (I_LEA64_32r, I_LEA64r):
                if _fold_shared_lea(operation):
                    continue
                match = _match_lea(operation, policy, flags_liveness)
                if (
                    match is None
                    and split_slow_leas
                    and (offset := _slow_lea_offset(operation)) is not None
                    and not flags_liveness.live_after(operation)
                ):
                    slow_leas.append((operation, offset))
            elif operation.name is I_MOV32ri:
                match = _match_zero(operation, flags_liveness)
            elif policy.use_inc_dec:
                match = _match_incdec(operation)
                operation = _memory_incdec(operation)
            if match is not None:
                operation = _replace(operation, match)
            _fold_negation(operation, extensions, flags_liveness)
    for operation, offset in slow_leas:
        if operation.block is not INVALID_BLOCK:
            _split_slow_lea(operation, offset, policy)
    shrink_vector_constant_reads(function, policy)
