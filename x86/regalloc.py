from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field
from functools import partial
from typing import cast

from analysis.register_pressure import PressureBank
from ir.ir import Block, BlockEdgeOperand, Operation, OperationName, OpOperand, Value
from isel.extensions import ExtensionKind
from mir import analyses
from mir.definition_order import sort_incoming_edges
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperation,
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
    stand_in_type,
)
from mir.mistack import StackObject
from mir.registers import Register, RegisterClass
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.check import OperandSource, ValueFlowHooks
from regalloc.class_constraints import constrain_operand_classes
from regalloc.context import NoRegisterError, RegAllocContext
from regalloc.frame_layout import Reference, References
from regalloc.liveness import compute_liveness
from regalloc.regalloc import allocate_registers

from .dialect import X86_DIALECT
from .evex import (
    admit_extended_registers,
    evex_forms,
    is_wide_argument,
    recreated_low,
    widen_evex_classes,
    wider_result,
)
from .extension_analysis import KnownExtensions, x86_extension_rule
from .frame import stack_references
from .gen import registers
from .gen.features import X86Feature
from .gen.instructions import I_LEA64r, I_MOV64ri, I_MOV64rm
from .gen.registers import (
    CLS_GR64,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    R_EFLAGS,
    R_EIP,
    R_RBP,
    R_RIP,
    R_RSP,
    X86SubReg,
)
from .inline_asm import INLINE_ASM, InlineAsmProperties, InlineAsmRegistersError
from .mutate import (
    can_commute,
    classify_transfer,
    commutable_operands,
    constant_read,
    copy_register_class,
    fold_constant,
    fold_reload,
    folded_whole_reads,
    folds_reload,
    is_constant_pool_load,
    is_narrow,
    make_copy,
    make_spill_slot,
    narrow_reads,
    operand_bits,
    recreated_constants,
    register_constant,
    reload,
    rematerialize,
    replacement_operands,
    spill,
    spill_constant,
    swap,
    value_bits,
)
from .operands import MemorySourceProperties, RelocationType
from .policy import X86Policy, function_policy
from .trap import KEEPING, TrapProperties, fold_trap, trap_operands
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


def _slot_references(function: MIFunction) -> References:
    """Frame layout's references, and the slots read by the traps that keep
    the caller's values (x86/trap.py), which frame layout has from stack
    contents reconstruction instead. A trap ends its block, so its reads come
    last among the block's, as the allocator takes them."""
    references = list(stack_references(function))
    for block in function.blocks:
        if not block.operations:
            continue
        terminator = block.terminator()
        if terminator.name in KEEPING:
            references.extend(
                (terminator, slot, Reference.ACCESS)
                for slot in terminator.props(TrapProperties).slots
            )
    return references


def _copy_cheaper(value: Value) -> bool:
    """A 64-bit immediate: `movabs` takes ten bytes, a copy three."""
    owner = value.owner
    return isinstance(owner, Operation) and owner.name is I_MOV64ri


def _long_recreation(value: Value) -> bool:
    """The address of a symbol: seven bytes RIP-relative, or a load from
    the GOT."""
    owner = value.owner
    if not isinstance(owner, Operation) or owner.name not in (I_LEA64r, I_MOV64rm):
        return False
    address = cast(MemorySourceProperties, owner.properties).src.address
    if address is None or not isinstance(address.symbol_or_stackaddress, str):
        return False
    if owner.name is I_LEA64r:
        return address.relocation is RelocationType.RIPREL
    return address.relocation is RelocationType.GOTPCREL


def _fold_reload(
    operation: Operation,
    index: int,
    slot: StackObject,
    dying: frozenset[int],
    living_on: frozenset[Register],
) -> tuple[MIOperation, dict[int, int]] | None:
    """A memory form reading operand `index` from `slot`, the trap after a
    noreturn call included (x86/trap.py)."""
    if operation.name in KEEPING:
        return fold_trap(operation, index, slot)
    return fold_reload(operation, index, slot, dying, living_on)


def _replacement_operands(
    original: OperationName, operation: Operation
) -> Sequence[tuple[OperandSource, ...]]:
    if operation.name in KEEPING:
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
    constant_read,
    register_constant,
)


def _narrow_to_use_classes(
    function: MIFunction, forms: dict[MIOperationName, MIOperationName]
) -> None:
    """Give a value the class its uses all accept, where that is a subclass of
    its own: an EVEX instruction defines `x.vr128x`, xmm0 to xmm31, and a VEX
    one that reads the result takes only xmm0 to xmm15 (`x.vr128`), as LLVM's
    constrainRegClass() narrows a virtual register to what each of its
    instructions accepts. An edge passes the value in its argument's class. A
    result tied to an operand narrows the operand with it, which may narrow the
    value the operand reads in turn, and a block argument that may be in xmm16
    to xmm31 the values its edges pass. Such an argument is also as narrow as
    a value an edge can recreate in xmm0 to xmm15 only (recreated_low());
    what it copies or reloads has an EVEX form of `forms`, whatever class
    the value itself is in. The allocator picks from the value's class and
    has no copy for a register outside an operand's."""
    pending = [
        value
        for block in function.blocks
        for value in (
            *filter(is_wide_argument, block.arguments),
            *(result for op in block.operations for result in op.results),
        )
    ]
    while pending:
        value = pending.pop()
        typ = value.type
        if (
            not isinstance(typ, RegisterClassResult)
            or typ.subregister_index is not None
        ):
            continue
        owner = value.owner
        incoming: list[Value] = []
        if isinstance(owner, Block) and is_wide_argument(value):
            incoming = [edge.operands[value.number].value for edge in owner.ins]
        bounds = [low for v in incoming if (low := recreated_low(v, forms))]
        narrowed = _use_class(value.uses, typ.register_class, bounds)
        if narrowed is None:
            continue
        typ.register_class = narrowed
        pending.extend(incoming)
        pending.extend(
            argument
            for use in value.uses
            if isinstance(use, BlockEdgeOperand)
            and is_wide_argument(argument := use.owner.dest.arguments[use.number])
        )
        if isinstance(owner, Block):
            continue
        if typ.tied_to is None:
            continue
        operation = value.owner
        assert isinstance(operation, Operation)
        constraint = operand_constraints(operation)[typ.tied_to]
        if (
            isinstance(constraint, RegisterClassOperand)
            and constraint.register_class is not narrowed
            and set(narrowed.members) <= set(constraint.register_class.members)
        ):
            constraint.register_class = narrowed
            pending.append(operation.operands[typ.tied_to].value)


def _use_class(
    uses: Sequence[object],
    register_class: RegisterClass,
    bounds: Sequence[RegisterClass] = (),
) -> RegisterClass | None:
    """The smallest class that operand uses ask for or `bounds` names, if it
    lies within `register_class` and within every other of them."""
    classes = [register_class, *bounds]
    for use in uses:
        if isinstance(use, BlockEdgeOperand):
            argument = use.owner.dest.arguments[use.number]
            typ = argument.type
            if isinstance(typ, RegisterClassResult) and typ.subregister_index is None:
                classes.append(typ.register_class)
            continue
        if not isinstance(use, OpOperand):
            continue
        constraint = operand_constraints(use.owner)[use.number]
        if (
            isinstance(constraint, RegisterClassOperand)
            and constraint.subregister_index is None
            and constraint.outer_class is None
        ):
            classes.append(constraint.register_class)
        elif (
            isinstance(constraint, RegisterClassOperand)
            and constraint.outer_class is None
            and constraint.register_class in (CLS_VR128, CLS_VR256)
        ):
            # A part of a value in xmm0 to xmm15, such as VPINSRQ's source
            # in a YMM register.
            classes.append(constraint.register_class)
    smallest = min(classes, key=lambda cls: len(cls.members))
    if smallest is register_class or not all(
        set(smallest.members) <= set(cls.members) for cls in classes
    ):
        return None
    return smallest


@dataclass(slots=True)
class _NarrowMoves:
    """make_copy(), swap(), make_spill_slot() and stand-in types of a
    function: the values read only narrow move as narrow values, and what
    the allocator adds to hold one is a narrow value (narrow_reads()); the
    narrow values in `whole` keep slots of 8 bytes (folded_whole_reads())."""

    narrow: set[Value]
    whole: set[Value]
    wide_masks: bool = True
    slot_classes: dict[StackObject, RegisterClass] = field(default_factory=dict)

    def make_copy(
        self,
        before: MIOperation,
        value: Value,
        register_class: RegisterClass | None = None,
    ) -> Value:
        return make_copy(
            before,
            value,
            value in self.narrow,
            register_class,
            wide_masks=self.wide_masks,
        )

    def swap(
        self, before: Operation, first: Value, second: Value
    ) -> tuple[Value, Value] | None:
        return swap(
            before,
            first,
            second,
            self._is_narrow(first) and self._is_narrow(second),
        )

    def make_spill_slot(self, value: Value) -> StackObject:
        slot = make_spill_slot(
            value, value in self.whole, value in self.narrow, wide_masks=self.wide_masks
        )
        register_class = copy_register_class(value)
        if register_class is not None:
            self.slot_classes[slot] = register_class
        return slot

    def reload(self, before: Operation, slot: StackObject) -> Value:
        """reload() in the class of the values the slot holds: xmm16 to
        xmm31 for those that may be there (x86/evex.py)."""
        return reload(before, slot, self.slot_classes.get(slot))

    def stand_in_type(
        self, value: Value, register_class: RegisterClass
    ) -> RegisterClassResult:
        result = stand_in_type(value, register_class)
        if value in self.narrow:
            result.subregister_index = X86SubReg.sub_32bit
        return result

    def _is_narrow(self, value: Value) -> bool:
        return value in self.narrow or is_narrow(value)


def _narrow_arguments(function: MIFunction) -> set[Value]:
    """Make the block arguments that are read only narrow (narrow_reads())
    narrow values, which their readers, copies and slots then treat as such,
    and return the results of operations that are, whose types say what
    their instructions write."""
    narrow = narrow_reads(function)
    for value in list(narrow):
        if isinstance(value.owner, Block):
            typ = value.type
            assert isinstance(typ, (RegisterClassResult, FixedRegisterResult))
            typ.subregister_index = X86SubReg.sub_32bit
            narrow.remove(value)
    return narrow


def _widen_sign_extended_arguments(function: MIFunction) -> None:
    """Make a narrow block argument whose register is known to hold its sign
    beyond bit 31 a full register value.

    Combining removes a sign extension of an argument whose incoming values
    all are sign-extended already (x86/extension_analysis.py), and the readers then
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


# The free xmm0 to xmm15 kept for values that VEX instructions read, which
# cannot be in xmm16 to xmm31 (x86/evex.py), once a value that may be in
# either takes its register. Four keep libquantum's quantum_swaptheleads
# from spilling around its vextracti128 and change few other functions;
# taking xmm16 to xmm31 first everywhere costs an EVEX prefix byte or two
# in every instruction that names one.
_LOW_VECTOR_RESERVE = 4


def _cheaper_registers(
    policy: X86Policy,
) -> dict[RegisterClass, tuple[RegisterClass, int]]:
    """Under AVX-512, take xmm0 to xmm15 first for values of the EVEX
    classes, which VEX encodes in fewer bytes, until _LOW_VECTOR_RESERVE are
    left, then xmm16 to xmm31 (RegAllocContext.cheaper_registers)."""
    if not evex_forms(policy.features):
        return {}
    return {
        CLS_VR128X: (CLS_VR128, _LOW_VECTOR_RESERVE),
        CLS_VR256X: (CLS_VR256, _LOW_VECTOR_RESERVE),
    }


@managed_pass
def x86_allocate_registers(
    function: MIFunction,
    policy: X86Policy | None = None,
    carry_loop_invariants: bool = True,
    experiments: frozenset[str] = frozenset(),
    check_liveness: bool = False,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    if policy is None:
        policy = function_policy(function)
    # Of edges that run equally often, a join takes the first.
    sort_incoming_edges(function.blocks)
    widen_evex_classes(function, policy)
    forms = evex_forms(policy.features)
    _narrow_to_use_classes(function, forms)
    _widen_sign_extended_arguments(function)
    moves = _NarrowMoves(
        _narrow_arguments(function),
        folded_whole_reads(function),
        wide_masks=X86Feature.FeatureBWI in policy.features,
    )
    unallocatable_modeled = {R_RSP}
    if policy.reserve_frame_pointer:
        unallocatable_units |= R_RBP.register_units
        unallocatable_modeled.add(R_RBP)
    # High-byte reads and NOREX addresses (doc/x86_isel.md).
    constrain_operand_classes(
        function, moves.make_copy, copy_register_class, unallocatable_units, 4
    )
    # What the allocator hands out, to measure a loop's room in.
    pressure_banks = (
        PressureBank(
            "GPR",
            tuple(r for r in CLS_GR64 if not r.register_units & unallocatable_units),
        ),
        PressureBank(
            "XMM",
            (CLS_VR128X if evex_forms(policy.features) else CLS_VR128).members,
        ),
    )
    ctx = RegAllocContext(
        liveness=compute_liveness(unallocatable_modeled, function),
        unallocatable_units=unallocatable_units,
        unallocatable_modeled=unallocatable_modeled,
        make_copy=moves.make_copy,
        rematerialize=rematerialize,
        can_commute=can_commute,
        fold_reload=_fold_reload,
        folds_reload=folds_reload,
        fold_constant=fold_constant,
        is_constant_pool_load=is_constant_pool_load,
        make_spill_slot=moves.make_spill_slot,
        spill=spill,
        reload=moves.reload,
        spill_constant=spill_constant,
        swap=moves.swap,
        stand_in_type=moves.stand_in_type,
        classify=classify_transfer,
        stack_references=_slot_references,
        copy_register_class=copy_register_class,
        copy_cheaper=_copy_cheaper,
        wider_result=partial(wider_result, forms=forms),
        long_recreation=_long_recreation,
        pressure_banks=pressure_banks,
        cheaper_registers=_cheaper_registers(policy),
        carry_loop_invariants=carry_loop_invariants,
        experiments=experiments,
        dialect=X86_DIALECT,
    )
    try:
        allocate_registers(ctx, function, am=am, check_liveness=check_liveness)
    except NoRegisterError as error:
        # Only inline assembly can ask for more registers than there are,
        # as llc reports it; anything else is the allocator's failure.
        operation = error.operation
        if operation.name not in INLINE_ASM:
            raise
        template = operation.props(InlineAsmProperties).template
        raise InlineAsmRegistersError(
            f"@{function.name}: inline assembly requires more registers than "
            f"available: {template!r}"
        ) from error
    use_vex_moves(function, policy)
    admit_extended_registers(function, policy)
    function.add_property(REGISTERS_ASSIGNED)
    # Allocation clears old entries before rebuilding after edge splits.
    analyses.preserve_flow(am)
