"""Register allocation for scheduled functions with whole-register spills."""

from __future__ import annotations

from copy import copy

from analysis.register_pressure import PressureBank
from ir.ir import Operation, Value
from mir.mifunction import (
    DYNAMIC_STACK,
    REGISTERS_ASSIGNED,
    MIFunction,
    operation_function,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    operand_constraints,
    stand_in_type,
)
from mir.mistate import type_state
from mir.registers import RegisterClass, assigned_register
from passes.refusal import RefusedInputError
from regalloc.check import (
    Move,
    SlotLoad,
    SlotStore,
    Transfer,
    ValueFlowHooks,
)
from regalloc.context import NoRegisterError, RegAllocContext
from regalloc.liveness import LivenessInfo, compute_liveness
from regalloc.regalloc import allocate_registers

from .gen import instructions as i
from .gen import registers as r
from .inline_asm import AsmProperties
from .instruction_lists import INLINE_ASM
from .moves import MOVaddr, MOVi32imm, MOVi64imm
from .policy import RESERVED, AArch64Policy
from .stack import (
    STACK_LOAD,
    STACK_STORE,
    StackProperties,
    make_spill_slot,
    reload,
    spill,
)
from .thread_local import TLS_IE, fast_tls


def _copy_class(value: Value) -> RegisterClass | None:
    typ = value.type
    if isinstance(typ, RegisterClassResult):
        return typ.register_class
    if isinstance(typ, FixedRegisterResult):
        for cls in (r.CLS_GPR32, r.CLS_GPR64):
            if typ.register in cls:
                return cls
    return None


def _copy(before: Operation, value: Value, cls: RegisterClass | None) -> Value:
    cls = cls or _copy_class(value)
    if cls is r.CLS_GPR32sp:
        cls = r.CLS_GPR32
    elif cls is r.CLS_GPR64sp:
        cls = r.CLS_GPR64
    function = operation_function(before)
    assert function is not None
    zero = next(
        (
            arg
            for arg in function.entry().arguments
            if assigned_register(arg) is r.R_XZR
        ),
        None,
    )
    # The target of an indirect tail jump has a class of its own, which the
    # copied value's register need not be in.
    source = r.CLS_GPR64 if cls is r.CLS_tcGPR64 else cls
    if (
        cls is None
        or source is None
        or source not in (r.CLS_GPR32, r.CLS_GPR64)
        or zero is None
    ):
        raise RefusedInputError(
            f"@{function.name}: AArch64 copy requires a GPR and incoming XZR"
        )
    typ = value.type
    sub = (
        typ.subregister_index
        if isinstance(typ, (FixedRegisterResult, RegisterClassResult))
        else None
    )
    narrow = cls is r.CLS_GPR32 or sub is r.AArch64SubReg.sub_32
    opcode = i.I_ORRWrs if narrow else i.I_ORRXrs
    op = Operation(opcode, before.block, opcode.properties_type(shift=0))
    add_mi_operand(
        op,
        FixedRegisterOperand(r.R_XZR, r.AArch64SubReg.sub_32 if narrow else None),
        zero,
    )
    read = RegisterClassOperand(source)
    read.subregister_index = sub
    add_mi_operand(op, read, value)
    before.block.operations.insert(before.block.operations.index(before), op)
    result = RegisterClassResult(cls)
    result.subregister_index = sub
    return op.add_result(result)


def _transfer(op: Operation) -> Transfer | None:
    if op.name is STACK_STORE:
        return SlotStore(op.props(StackProperties).slot, 0)
    if op.name is STACK_LOAD:
        slot = op.props(StackProperties).slot
        # The allocator stores nothing to an argument's incoming slot: a load
        # from it recreates the argument, the same slot, the same width.
        if slot.incoming_offset is not None:
            return None
        return SlotLoad(slot, 0)
    if (
        op.name in (i.I_ORRWrs, i.I_ORRXrs)
        and op.props(
            i.ORRWrsProperties if op.name is i.I_ORRWrs else i.ORRXrsProperties
        ).shift
        == 0
        and assigned_register(op.operands[0].value) is r.R_XZR
    ):
        return Move(((1, 0),))
    return None


VALUE_FLOW = ValueFlowHooks(classify=_transfer)


def _rematerialize(before: Operation, value: Value) -> Value:
    """Rebuild a constant, a page, the thread pointer or a fixed address."""
    source = value.owner
    assert isinstance(source, Operation) and isinstance(value.type, RegisterClassResult)
    props = copy(source.props(MIOperationProperties))
    props.operand_constraints = []
    op = Operation(source.name, before.block, props)
    for operand in source.operands:
        assert operand.value.type is type_state
        add_mi_operand(op, type_state, operand.value)
    before.block.operations.insert(before.block.operations.index(before), op)
    result = op.add_result(stand_in_type(value, value.type.register_class))
    if source.name is STACK_LOAD:
        # A stack argument is read from the frame-ready state.
        op.add_result(type_state)
    return result


def _long_recreation(value: Value) -> bool:
    """A page and offset, TLS GOT lookup or multi-instruction constant: kept
    in a register across calls where one is free rather than rebuilt."""
    return value.owner.name in (MOVaddr, MOVi32imm, MOVi64imm, TLS_IE)


def _needs_scratch(function: MIFunction, live: LivenessInfo) -> bool:
    """Reserve X16 if a scaled stack access could run out of range.

    Count every existing object with padding, both argument areas, twelve
    saves and rounding of the local and save areas. One eight-byte spill
    per definition suffices. Each transfer on an edge can also park one
    register and save one slot to break cycles (regalloc/reconcile.py).
    """
    width = 8
    size = 12 * 8 + 2 * 16
    incoming = outgoing = 0
    for slot in function.stack_objects:
        if slot.incoming_offset is not None:
            incoming = max(incoming, slot.incoming_offset + slot.size_bytes)
        elif slot.outgoing_offset is not None:
            outgoing = max(
                outgoing, slot.outgoing_offset + max(slot.size_bytes, slot.alignment)
            )
        else:
            size += slot.size_bytes + slot.alignment - 1 + 7
    size += incoming + outgoing
    for block in function.blocks:
        transfers = len(block.ins) * (len(live[block].live_in) + len(block.arguments))
        size += 8 * (len(block.arguments) + 2 * transfers)
        for op in block:
            size += 8 * len(op.results)
            if op.name in (STACK_LOAD, STACK_STORE):
                width = min(width, op.props(StackProperties).slot.size_bytes)
        if size >= width * 4096:
            return True
    return False


# CSR_Darwin_AArch64_CXX_TLS adds these to the usual C saves. Reserve
# them in the wrapper. All D0-D31 must survive too. Integer code leaves
# them untouched and check_tls_calls allows only the stronger TLV stub.
_FAST_TLS_SAVED = (
    r.R_X1,
    r.R_X2,
    r.R_X3,
    r.R_X4,
    r.R_X5,
    r.R_X6,
    r.R_X7,
    r.R_X8,
    r.R_X10,
    r.R_X11,
    r.R_X12,
    r.R_X13,
    r.R_X14,
)


def _policy_units(function: MIFunction) -> int:
    """The registers no value of `function` may take, whatever its frame."""
    units = 0
    for reg in RESERVED:
        units |= reg.register_units
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if fast_tls(function):
        for reg in _FAST_TLS_SAVED:
            units |= reg.register_units
    if policy.darwin or "reserve-x18" in policy.features:
        units |= r.R_X18.register_units
    return units


def _gpr_banks(units: int) -> tuple[PressureBank, ...]:
    return (
        PressureBank(
            "GPR", tuple(reg for reg in r.CLS_GPR64 if not reg.register_units & units)
        ),
    )


def aarch64_pressure_banks(function: MIFunction) -> tuple[PressureBank, ...]:
    """The allocatable integer registers, W and X views in one slot, for an
    estimate before allocation: X16, which a large frame keeps for its
    accesses (_needs_scratch()), counts as allocatable."""
    return _gpr_banks(_policy_units(function))


def _check_asm_registers(function: MIFunction, reserved: int) -> None:
    """A far reload may use X16 after a fixed input is set. The scratch
    dies at that access, so the asm may still clobber it. LR too can be
    clobbered but has no ordinary register lifetime."""
    for block in function.blocks:
        for op in block:
            if op.name not in INLINE_ASM:
                continue
            fixed = 0
            for operand in operand_constraints(op):
                if isinstance(operand, FixedRegisterOperand):
                    fixed |= operand.expected_register.register_units
            for result in op.results:
                if isinstance(result.type, FixedRegisterResult):
                    fixed |= result.type.register.register_units
            clobbers = op.props(AsmProperties).clobbers
            touched = reserved & (fixed | (clobbers & ~r.R_X16.register_units))
            for reg in (r.R_X16, r.R_X18, r.R_FP, *_FAST_TLS_SAVED):
                if touched & reg.register_units:
                    raise RefusedInputError(
                        f"@{function.name}: reserved inline asm register {reg.asmname}"
                    )
            if fixed & r.R_LR.register_units:
                raise RefusedInputError(
                    f"@{function.name}: reserved inline asm register lr"
                )


def aarch64_allocate_registers(
    function: MIFunction, experiments: frozenset[str] = frozenset()
) -> None:
    units = _policy_units(function)
    modeled = {r.R_SP, r.R_XZR, r.R_FP, r.R_LR}
    live = compute_liveness(modeled, function)
    if function.has_property(DYNAMIC_STACK) or _needs_scratch(function, live):
        units |= r.R_X16.register_units
    _check_asm_registers(function, units)
    ctx = RegAllocContext(
        liveness=live,
        unallocatable_units=units,
        unallocatable_modeled=modeled,
        pressure_banks=_gpr_banks(units),
        rebuild_loop_invariants=False,
        make_copy=_copy,
        copy_register_class=_copy_class,
        classify=_transfer,
        can_commute=lambda _: (),
        make_spill_slot=make_spill_slot,
        spill=spill,
        reload=reload,
        rematerialize=_rematerialize,
        long_recreation=_long_recreation,
        keep_long_recreations=True,
        release_sparse_recipes=True,
        order_call_inputs=True,
        experiments=experiments,
    )
    try:
        allocate_registers(ctx, function)
    except NoRegisterError as error:
        raise RefusedInputError(
            f"@{function.name}: {error.operation.name.name}: {error}"
        ) from None
    function.add_property(REGISTERS_ASSIGNED)
