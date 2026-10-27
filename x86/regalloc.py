from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass
from typing import Literal

from analysis.register_pressure import PressureBank
from ir.ir import Operation, OperationName, OpOperand, Value
from isel.extension import ExtensionKind, KnownExtensions
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    MIOperation,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.register import RegisterClass
from regalloc.check import OperandSource, ValueFlowHooks
from regalloc.class_constraints import constrain_operand_classes
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers
from regalloc.two_phase import allocate_two_phase

from .extension import x86_extension_rule
from .gen import registers
from .gen.registers import CLS_GR64, CLS_VR128, R_EFLAGS, R_EIP, R_RBP, R_RIP, R_RSP
from .mutate import (
    can_commute,
    classify_transfer,
    commutable_operands,
    copy_register_class,
    fold_reload,
    folded_whole_reads,
    is_narrow,
    make_copy,
    make_jump,
    make_spill_slot,
    operand_bits,
    recreated_constants,
    reload,
    rematerialize,
    replacement_operands,
    spill,
    swap,
    value_bits,
)
from .policy import X86Policy, function_policy
from .trap import I_TRAP_KEEP, fold_trap, trap_operands
from .vex import use_vex_moves

RESERVED = (
    R_RSP,
    R_EIP,
    R_RIP,
    # R16-R31 are APX and only exist on very recent cores; the register class
    # comes straight from the LLVM tables and lists them regardless.
    *(getattr(registers, f"R_R{number}") for number in range(16, 32)),
)

# Registers whose live ranges may not overlap. They cannot reasonably be
# copied or spilled, so the scheduler keeps intervening clobbers outside each
# live range.
UNSPILLABLE_REGISTERS = frozenset({R_EFLAGS})


def _fold_reload(
    operation: Operation, index: int, slot: StackObject
) -> tuple[MIOperation, dict[int, int]] | None:
    """A memory form reading operand `index` from `slot`, the trap after a
    noreturn call included (x86/trap.py)."""
    if operation.name is I_TRAP_KEEP:
        return fold_trap(operation, index, slot)
    return fold_reload(operation, index, slot)


def _replacement_operands(
    original: OperationName, operation: Operation
) -> Sequence[tuple[OperandSource, ...]]:
    if operation.name is I_TRAP_KEEP:
        assert isinstance(original, MIOperationName)
        return trap_operands(original, operation)
    return replacement_operands(original, operation)


# For checking allocation's value flow (regalloc/check.py).
VALUE_FLOW_HOOKS = ValueFlowHooks(
    classify_transfer,
    commutable_operands,
    _replacement_operands,
    recreated_constants,
    value_bits,
    operand_bits,
)


def _narrow_to_use_classes(function: MIFunction) -> None:
    """Give a result the class its uses all accept, where that is a subclass
    of its own: an EVEX instruction defines `x.vr128x`, xmm0 to xmm31, and a
    VEX one that reads the result takes only xmm0 to xmm15 (`x.vr128`), as
    LLVM's constrainRegClass() narrows a virtual register to what each of
    its instructions accepts. The allocator picks from the result's class
    and has no copy for a register outside an operand's."""
    for block in function.blocks:
        for operation in block.operations:
            for result in operation.results:
                typ = result.type
                if (
                    not isinstance(typ, RegisterClassResult)
                    or typ.tied_to is not None
                    or typ.subregister_index is not None
                ):
                    continue
                narrowed = _use_class(result.uses, typ.register_class)
                if narrowed is not None:
                    typ.register_class = narrowed


def _use_class(
    uses: Sequence[object], register_class: RegisterClass
) -> RegisterClass | None:
    """The smallest class that operand uses ask for, if it lies within
    `register_class` and within every other class asked for."""
    classes = [register_class]
    for use in uses:
        if not isinstance(use, OpOperand):
            continue
        constraint = operand_constraints(use.owner)[use.number]
        if (
            isinstance(constraint, RegisterClassOperand)
            and constraint.subregister_index is None
            and constraint.outer_class is None
        ):
            classes.append(constraint.register_class)
    smallest = min(classes, key=lambda cls: len(cls.members))
    if smallest is register_class or not all(
        set(smallest.members) <= set(cls.members) for cls in classes
    ):
        return None
    return smallest


@dataclass(slots=True)
class _SpillSlots:
    """make_spill_slot(), with the narrow values whose slot keeps 8 bytes."""

    whole: set[Value]

    def __call__(self, value: Value) -> StackObject:
        if value in self.whole:
            return make_spill_slot(value, whole=True)
        return make_spill_slot(value)


def _widen_sign_extended_arguments(function: MIFunction) -> None:
    """Make a narrow block argument whose register is known to hold its sign
    beyond bit 31 a full register value.

    Combining removes a sign extension of an argument whose incoming values
    all are sign-extended already (x86/extension.py), and the readers then
    take the argument's whole register. The narrow copies, spills and reloads
    of x86/mutate.py would clear its upper half instead. Facts of zeros above
    the value survive them, and any other narrow value's facts lie within 32
    bits: only an argument, the meet of its incoming values, can have a
    32-bit type and a 64-bit sign extension.
    """
    known = KnownExtensions(x86_extension_rule)
    for block in function.blocks:
        for argument in block.arguments:
            typ = argument.type
            if not isinstance(typ, RegisterClassResult) or not is_narrow(argument):
                continue
            if any(
                fact.kind is ExtensionKind.SIGN and fact.bits <= 32 < fact.width
                for fact in known.facts(argument)
            ):
                typ.subregister_index = None


def x86_allocate_registers(
    function: MIFunction,
    policy: X86Policy | None = None,
    allocator: Literal["current", "two-phase"] = "current",
    carry_loop_invariants: bool = True,
    experiments: frozenset[str] = frozenset(),
) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    if policy is None:
        policy = function_policy(function)
    _narrow_to_use_classes(function)
    _widen_sign_extended_arguments(function)
    unallocatable_modeled = {R_RSP}
    if policy.reserve_frame_pointer:
        unallocatable_units |= R_RBP.register_units
        unallocatable_modeled.add(R_RBP)
    # High-byte reads and NOREX addresses (doc/x86_isel.md).
    constrain_operand_classes(
        function, make_copy, copy_register_class, unallocatable_units, 4
    )
    liveness = compute_liveness(unallocatable_modeled, function)
    # What the allocator hands out, to measure a loop's room in.
    pressure_banks = (
        PressureBank(
            "GPR",
            tuple(r for r in CLS_GR64 if not r.register_units & unallocatable_units),
        ),
        PressureBank("XMM", CLS_VR128.members),
    )
    ctx = RegAllocContext(
        liveness=liveness,
        unallocatable_units=unallocatable_units,
        unallocatable_modeled=unallocatable_modeled,
        make_copy=make_copy,
        rematerialize=rematerialize,
        can_commute=can_commute,
        fold_reload=_fold_reload,
        make_spill_slot=_SpillSlots(folded_whole_reads(function)),
        spill=spill,
        reload=reload,
        swap=swap,
        copy_register_class=copy_register_class,
        pressure_banks=pressure_banks,
        carry_loop_invariants=carry_loop_invariants,
        experiments=experiments,
    )
    if allocator == "two-phase":
        allocate_two_phase(ctx, function, make_jump)
    else:
        assert allocator == "current"
        allocate_registers(ctx, function)
    use_vex_moves(function, policy)
    function.add_property(REGISTERS_ASSIGNED)
