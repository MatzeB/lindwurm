"""Register allocation for scheduled functions with whole-register spills."""

from __future__ import annotations

from copy import copy
from dataclasses import dataclass, field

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
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    operand_constraints,
    stand_in_type,
)
from mir.mistack import StackObject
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

from .calls import uses_fp
from .frame import stack_references
from .gen import instructions as i
from .gen import registers as r
from .inline_asm import AsmProperties
from .instruction_lists import (
    FP_COPIES,
    FP_SPILLS,
    INLINE_ASM,
    STACK_ACCESSES,
    STACK_LOADS,
    STACK_STORES,
)
from .moves import MOVaddr, MOVimm, move_immediate_length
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

_COPY_CLASSES = (r.CLS_GPR32, r.CLS_GPR64, *FP_COPIES)


def _copy_class(value: Value) -> RegisterClass | None:
    typ = value.type
    if isinstance(typ, RegisterClassResult):
        # Inline asm's x asks for V0 to V15 only where it is read; a copy,
        # a reload or a move into a named V register may use any of them.
        if typ.register_class is r.CLS_FPR128_lo:
            return r.CLS_FPR128
        return typ.register_class
    if isinstance(typ, FixedRegisterResult):
        for cls in _COPY_CLASSES:
            if typ.register in cls:
                return cls
    return None


def _copy(before: Operation, value: Value, cls: RegisterClass | None) -> Value:
    cls = cls or _copy_class(value)
    if cls is r.CLS_GPR32sp:
        cls = r.CLS_GPR32
    elif cls is r.CLS_GPR64sp:
        cls = r.CLS_GPR64
    if cls is not None and cls in FP_COPIES:
        opcode = FP_COPIES[cls]
        op = Operation(opcode, before.block, MIOperationProperties())
        # A copy into V0 to V15 reads its source from any V register.
        source = r.CLS_FPR128 if cls is r.CLS_FPR128_lo else cls
        add_mi_operand(op, RegisterClassOperand(source), value)
        if opcode is i.I_ORRv16i8:
            add_mi_operand(op, RegisterClassOperand(source), value)
        before.block.operations.insert(before.block.operations.index(before), op)
        return op.add_result(RegisterClassResult(cls))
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
    if op.name in (i.I_FMOVHr, i.I_FMOVSr, i.I_FMOVDr) or (
        op.name is i.I_ORRv16i8 and op.operands[0].value is op.operands[1].value
    ):
        return Move(((0, 0),))
    if op.name in STACK_STORES:
        return SlotStore(op.props(StackProperties).slot, 0)
    if op.name in STACK_LOADS:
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
        # A 32-bit copy keeps the low half alone. As a narrow move it also
        # stands for an original copy of the same value, which
        # `hoist_edge_moves` may merge with an inserted one.
        return Move(((1, 0),), 32 if op.name is i.I_ORRWrs else None)
    return None


def _value_bits(value: Value) -> int | None:
    """How many low bits of its register `value` is; None for all."""
    constraint = value.type
    if (
        isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        and constraint.subregister_index == r.AArch64SubReg.sub_32
    ):
        return 32
    return None


def _operand_bits(operation: Operation, index: int) -> int | None:
    """How many low bits of its register operand `index` reads; None for
    all."""
    constraint = operand_constraints(operation)[index]
    if (
        isinstance(constraint, (RegisterClassOperand, FixedRegisterOperand))
        and constraint.subregister_index == r.AArch64SubReg.sub_32
        and not (
            isinstance(constraint, RegisterClassOperand) and constraint.outer_class
        )
    ):
        return 32
    return None


VALUE_FLOW = ValueFlowHooks(
    classify=_transfer, value_bits=_value_bits, operand_bits=_operand_bits
)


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
    if source.name in STACK_LOADS:
        # A stack argument is read from the frame-ready state.
        op.add_result(type_state)
    return result


def _long_recreation(value: Value) -> bool:
    """A page and offset, TLS GOT lookup or multi-instruction constant: kept
    in a register across calls where one is free rather than rebuilt."""
    owner = value.owner
    if isinstance(owner, Operation) and owner.name in MOVimm:
        return move_immediate_length(owner) > 1
    return owner.name in (MOVaddr, TLS_IE)


def _far_argument(slot: StackObject) -> bool:
    """An argument slot whose offset is no multiple of its size, which only
    the unscaled form reaches, from -256 to 255 (aarch64/frame.py
    far_offset()): an incoming one sits beyond the frame, whose size is not
    known yet, an outgoing one at its own offset. Darwin packs a Q part of
    an unnamed block at eight, a part of a block of a small type at its
    type's alignment."""
    width = slot.size_bytes
    if width not in (2, 4, 8, 16):
        return False
    if slot.incoming_offset is not None:
        return slot.incoming_offset % width != 0
    if slot.outgoing_offset is not None:
        return slot.outgoing_offset % width != 0 and slot.outgoing_offset > 255
    return False


def _needs_scratch(function: MIFunction, live: LivenessInfo, fp: bool = False) -> bool:
    """Reserve X16 if a scaled stack access could run out of range.

    Count every existing object with padding, both argument areas, twelve
    integer saves and rounding of the local and save areas. With the FP
    bank include eight D saves and allow a padded Q spill per definition.
    Each transfer on an edge can also park one
    register and save one slot to break cycles (regalloc/reconcile.py).
    """
    # With FP, allow D8-D15 saves and a Q spill (including padding)
    # per definition. Even the smallest S spill must remain in reach.
    width = 4 if fp else 8
    bound = 32 if fp else 8
    size = (20 if fp else 12) * 8 + 2 * 16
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
    if any(_far_argument(slot) for slot in function.stack_objects):
        return True
    for block in function.blocks:
        transfers = len(block.ins) * (len(live[block].live_in) + len(block.arguments))
        size += bound * (len(block.arguments) + 2 * transfers)
        for op in block:
            size += bound * len(op.results)
            if op.name in STACK_ACCESSES:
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
        units |= r.FP_UNITS
        for reg in _FAST_TLS_SAVED:
            units |= reg.register_units
    if policy.darwin or "reserve-x18" in policy.features:
        units |= r.R_X18.register_units
    return units


def _banks(units: int, fp: bool) -> tuple[PressureBank, ...]:
    banks = (
        PressureBank(
            "GPR", tuple(reg for reg in r.CLS_GPR64 if not reg.register_units & units)
        ),
    )
    if fp:
        banks += (
            PressureBank(
                "FPR",
                tuple(reg for reg in r.CLS_FPR128 if not reg.register_units & units),
            ),
        )
    return banks


def aarch64_pressure_banks(function: MIFunction) -> tuple[PressureBank, ...]:
    """Count W/X and S/D/Q as one slot per number in their respective banks.
    X16 counts as available until _needs_scratch() proves otherwise."""
    return _banks(_policy_units(function), uses_fp(function))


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
            if touched & r.FP_UNITS:
                raise RefusedInputError(
                    f"@{function.name}: FP clobber in cxx_fast_tlscc"
                )
            for reg in (r.R_X16, r.R_X18, r.R_FP, *_FAST_TLS_SAVED):
                if touched & reg.register_units:
                    raise RefusedInputError(
                        f"@{function.name}: reserved inline asm register {reg.asmname}"
                    )
            if fixed & r.R_LR.register_units:
                raise RefusedInputError(
                    f"@{function.name}: reserved inline asm register lr"
                )


@dataclass(slots=True)
class _Spills:
    """Remember the register file until reload. D and X slots have equal size."""

    forms: dict[StackObject, tuple[MIOperationName, MIOperationName]] = field(
        default_factory=dict
    )

    def slot(self, value: Value) -> StackObject:
        cls = _copy_class(value)
        if cls is None or cls not in FP_SPILLS:
            return make_spill_slot(value)
        slot = make_spill_slot(value, cls.size_bits // 8)
        self.forms[slot] = FP_SPILLS[cls]
        return slot

    def store(self, before: Operation, value: Value, slot: StackObject) -> Value:
        return spill(
            before, value, slot, self.forms.get(slot, (STACK_LOAD, STACK_STORE))[1]
        )

    def load(self, before: Operation, slot: StackObject) -> Value:
        return reload(before, slot, self.forms.get(slot, (STACK_LOAD, STACK_STORE))[0])


def aarch64_allocate_registers(
    function: MIFunction, experiments: frozenset[str] = frozenset()
) -> None:
    units = _policy_units(function)
    modeled = {r.R_SP, r.R_XZR, r.R_FP, r.R_LR}
    fp = uses_fp(function)
    slots = _Spills() if fp else None
    live = compute_liveness(modeled, function)
    if function.has_property(DYNAMIC_STACK) or _needs_scratch(function, live, fp):
        units |= r.R_X16.register_units
    _check_asm_registers(function, units)
    ctx = RegAllocContext(
        liveness=live,
        unallocatable_units=units,
        unallocatable_modeled=modeled,
        pressure_banks=_banks(units, fp),
        rebuild_loop_invariants=False,
        make_copy=_copy,
        copy_register_class=_copy_class,
        classify=_transfer,
        stack_references=stack_references,
        can_commute=lambda _: (),
        make_spill_slot=slots.slot if slots else make_spill_slot,
        spill=slots.store if slots else spill,
        reload=slots.load if slots else reload,
        rematerialize=_rematerialize,
        long_recreation=_long_recreation,
        keep_long_recreations=True,
        spare_join_arrivals=True,
        light_join_constants=True,
        side_exit_homes=True,
        release_sparse_recipes=True,
        order_call_inputs=True,
        call_room_recipes=True,
        edge_recipes=True,
        experiments=experiments,
    )
    try:
        allocate_registers(ctx, function)
    except NoRegisterError as error:
        raise RefusedInputError(
            f"@{function.name}: {error.operation.name.name}: {error}"
        ) from None
    function.add_property(REGISTERS_ASSIGNED)
