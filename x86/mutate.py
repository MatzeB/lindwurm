from __future__ import annotations

from copy import copy
from dataclasses import fields, replace
from typing import cast

from graph.loops import Loop, compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation
from mir.arbitrary import is_arbitrary
from mir.mifunction import DYNAMIC_STACK, MIFunction
from mir.mioperation import (
    AntiDependencyState,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    MIOperationProperties,
    OperandConstraintType,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    WriteState,
    add_mi_operand,
    clobbered_register_units,
    new_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject, frame_setup, is_frame_ready
from mir.mistate import type_state
from mir.registers import Register, RegisterClass
from mir.stack_model import StackModel
from mir.traits import UNSCHEDULED
from regalloc.check import (
    ConstantRead,
    Move,
    OperandSource,
    SlotConstant,
    SlotLoad,
    SlotRead,
    SlotStore,
    Transfer,
)
from regalloc.class_constraints import subclass_of
from regalloc.context import CommutationInfo

from .evex import EVEX_CONSTANT_ORIGINS
from .gen.instructions import (
    FMA_ENCODINGS,
    I_JCC_1,
    I_JMP_1,
    I_ADD32rm,
    I_ADD64rm,
    I_CALL64r,
    I_CMP8mi,
    I_CMP16mi,
    I_CMP32mi,
    I_CMP64mi32,
    I_CRC32r64m8,
    I_CRC32r64m64,
    I_CRC32r64r8,
    I_CRC32r64r64,
    I_KMOVQkk,
    I_KMOVQkm,
    I_KMOVQmk,
    I_KMOVWkk,
    I_KMOVWkm,
    I_KMOVWmk,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV32mi,
    I_MOV32mr,
    I_MOV32r0,
    I_MOV32r1,
    I_MOV32r_1,
    I_MOV32ri,
    I_MOV32rm,
    I_MOV32rr,
    I_MOV64mi32,
    I_MOV64mr,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOV64rm,
    I_MOV64rr,
    I_MOVAPSrr,
    I_MOVSDrm,
    I_MOVSSrm,
    I_MOVUPSmr,
    I_MOVUPSrm,
    I_TEST8rr,
    I_TEST16rr,
    I_TEST32rr,
    I_TEST64rr,
    I_VMOVAPSrr,
    I_VMOVAPSYrr,
    I_VMOVAPSZrr,
    I_VMOVSDrm,
    I_VMOVSSrm,
    I_VMOVUPSmr,
    I_VMOVUPSrm,
    I_VMOVUPSYmr,
    I_VMOVUPSYrm,
    I_VMOVUPSZmr,
    I_VMOVUPSZrm,
    I_XCHG32rr,
    I_XCHG64rr,
    MOV32riProperties,
)
from .gen.registers import (
    CLS_GR64,
    CLS_VK1,
    CLS_VK1WM,
    CLS_VK2,
    CLS_VK2WM,
    CLS_VK4,
    CLS_VK4WM,
    CLS_VK8,
    CLS_VK8WM,
    CLS_VK16,
    CLS_VK16WM,
    CLS_VK32,
    CLS_VK32WM,
    CLS_VK64,
    CLS_VK64WM,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
    CLS_VR512_0_15,
    R_EFLAGS,
    R_RSP,
    X86SubReg,
)
from .inline_asm import AsmOperand, AsmOperandKind, InlineAsmProperties
from .instruction_lists import (
    COMPARISONS,
    CONDITIONAL_MOVES,
    FMA_COMMUTED,
    FMA_SWAPPED_FACTORS,
    NATURALLY_COMMUTATIVE,
    RELOAD_FOLDS,
)
from .operands import (
    CCODE,
    CCODE_INVERTED,
    AddressOperand,
    AddressProperties,
    ConditionProperties,
    ConstantAddress,
    ImmediateSourceProperties,
    MemorySourceProperties,
    RelocationType,
    Segment,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    ccode_needs_parity,
    immediate_number,
    select_hints,
)
from .placement import clone_properties
from .policy import function_policy


def invert_ccode(ccode: CCODE) -> CCODE:
    result = CCODE_INVERTED.get(ccode)
    assert result is not None
    return result


def negate_ccode(ccode: CCODE) -> CCODE:
    return CCODE(ccode.value ^ CCODE.NEGATED.value)


def _condition_users(value: Value) -> list[Operation] | None:
    """The users of the flags `value`, if every one of them tests a condition
    it names in a `cond` property: a branch, a conditional move or a SETcc."""
    users: list[Operation] = []
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return None
        if not isinstance(getattr(use.owner.properties, "cond", None), CCODE):
            return None
        users.append(use.owner)
    return users


def can_invert_ccode_uses(value: Value) -> bool:
    """Whether `invert_ccode_uses()` can adapt every user of `value`: each has
    to test a condition that has a counterpart for swapped operands. The sign
    flag alone, for one, has none. Only a branch can test one that needs the
    parity flag besides: `ucomis` with its operands swapped turns an ordered
    greater, a single test, into an ordered less, which needs two."""
    users = _condition_users(value)
    return users is not None and all(
        cast(ConditionProperties, user.properties).cond in CCODE_INVERTED
        and (
            user.name is I_JCC_1
            or not ccode_needs_parity(
                CCODE_INVERTED[cast(ConditionProperties, user.properties).cond]
            )
        )
        for user in users
    )


def invert_ccode_uses(value: Value) -> None:
    """Invert ccode: Make it so that inverting ccode + swapping left/right
    inputs of cmp instruction return the same result."""
    users = _condition_users(value)
    if users is None:
        raise Exception(f"invert_ccode_uses failed: {value} has unsupported uses")
    for user in users:
        cast(ConditionProperties, user.properties).cond = invert_ccode(
            cast(ConditionProperties, user.properties).cond
        )


def _commutation(ops: frozenset[MIOperationName]) -> tuple[int, int]:
    """The operand positions of `src1` and `src2`, the same in all of `ops`."""
    positions = {
        (
            cast(ReadRegister, op.OP_src1).operand_index,
            cast(ReadRegister, op.OP_src2).operand_index,
        )
        for op in ops
    }
    assert len(positions) == 1, positions
    return positions.pop()


_NATURAL_COMMUTATION = CommutationInfo(*_commutation(NATURALLY_COMMUTATIVE))


class CommutateCMov(CommutationInfo):
    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        properties = cast(ConditionProperties, operation.properties)
        properties.cond = negate_ccode(properties.cond)
        # The probabilities follow the sources.
        hints = select_hints(operation.properties)
        if hints is not None and hints.probabilities is not None:
            hints.probabilities = hints.probabilities[::-1]


_COMMUTATE_CMOV = CommutateCMov(*_commutation(CONDITIONAL_MOVES))


class CommutateCmp(CommutationInfo):
    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        name = operation.name
        assert isinstance(name, MIOperationName)
        spec = cast(WriteRegister, name.RES_EFLAGS)
        invert_ccode_uses(operation.results[spec.result_index])


_COMMUTATE_CMP = CommutateCmp(*_commutation(COMPARISONS))


class CommutateFMA(CommutationInfo):
    """Retie a register 213/231 or memory 132/231 form, preserving the
    product, addend, state chain and memory operand."""

    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        name = operation.name
        assert isinstance(name, MIOperationName)
        target = FMA_COMMUTED[name]
        if name.properties_type is not target.properties_type:
            # Memory forms have distinct generated property classes with the
            # same fields. Retain their address and the allocator's current
            # operand-constraint list while changing that class.
            properties = target.properties_type()
            assert isinstance(operation.properties, MIOperationProperties)
            for field in fields(operation.properties):
                setattr(
                    properties, field.name, getattr(operation.properties, field.name)
                )
            operation.properties = properties
        operation.name = target


def _fma_commutations() -> dict[MIOperationName, tuple[CommutationInfo, ...]]:
    result: dict[MIOperationName, tuple[CommutationInfo, ...]] = {}
    for op in FMA_SWAPPED_FACTORS | FMA_COMMUTED.keys():
        first = cast(ReadRegister, op.OP_src1)
        dst = cast(WriteRegister, op.RES_dst)
        assert dst.tied_to == first.operand_index
        swaps: list[CommutationInfo] = []
        if op in FMA_SWAPPED_FACTORS:
            second = cast(ReadRegister, op.OP_src2)
            swaps.append(CommutationInfo(first.operand_index, second.operand_index))
        if op in FMA_COMMUTED:
            other = op.OP_src3
            if not isinstance(other, ReadRegister):
                other = op.OP_src2
            assert isinstance(other, ReadRegister)
            target = FMA_COMMUTED[op]
            assert issubclass(op.properties_type, MIOperationProperties)
            assert issubclass(target.properties_type, MIOperationProperties)
            assert tuple(field.name for field in fields(op.properties_type)) == tuple(
                field.name for field in fields(target.properties_type)
            )
            assert op.operands_results == target.operands_results
            swaps.append(CommutateFMA(first.operand_index, other.operand_index))
        result[op] = tuple(swaps)
    return result


_FMA_COMMUTATIONS = _fma_commutations()


def can_commute(operation: Operation) -> tuple[CommutationInfo, ...]:
    """The operand swaps `operation` allows, the most natural first."""
    op = operation.name
    if op in NATURALLY_COMMUTATIVE:
        return (_NATURAL_COMMUTATION,)
    if op in CONDITIONAL_MOVES:
        return (_COMMUTATE_CMOV,)
    if op in COMPARISONS:
        # Only where every flags user has a condition for swapped operands.
        assert isinstance(op, MIOperationName)
        spec = cast(WriteRegister, op.RES_EFLAGS)
        if can_invert_ccode_uses(operation.results[spec.result_index]):
            return (_COMMUTATE_CMP,)
        return ()
    if op in _FMA_COMMUTATIONS:
        assert isinstance(op, MIOperationName)
        return _FMA_COMMUTATIONS[op]
    # TODO: SubXX without value user, LEA
    return ()


def insert_before(before: Operation, insert: Operation) -> None:
    block = before.block
    assert block is not INVALID_BLOCK

    assert insert.block is INVALID_BLOCK
    insert.block = block
    # TODO: this is inefficient! Need linked list instead of array
    # to maintain instructions in block or lazy insertion, ...
    index = block.operations.index(before)
    assert index >= 0
    block.operations.insert(index, insert)


def make_jump(block: Block) -> MIOperation:
    return new_mi_operation(I_JMP_1, block)


# The classes of AVX-512's mask registers k0 to k7, by the lanes they hold,
# and those of k1 to k7, which can be write masks.
_MASK_CLASSES = frozenset(
    (
        CLS_VK1,
        CLS_VK2,
        CLS_VK4,
        CLS_VK8,
        CLS_VK16,
        CLS_VK32,
        CLS_VK64,
        CLS_VK1WM,
        CLS_VK2WM,
        CLS_VK4WM,
        CLS_VK8WM,
        CLS_VK16WM,
        CLS_VK32WM,
        CLS_VK64WM,
    )
)


def _is_mask(value: Value) -> bool:
    """Whether `value` is in an AVX-512 mask register."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register in CLS_VK64
    return (
        isinstance(constraint, RegisterClassResult)
        and constraint.register_class in _MASK_CLASSES
    )


def _vector_bytes(value: Value) -> int:
    """The bytes of the vector register holding `value`: 16 for an XMM, 32
    for a YMM, 64 for a ZMM, 0 for a general purpose register."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        if constraint.register in CLS_VR512:
            return 64
        if constraint.register in CLS_VR256X:
            return 32
        return 16 if constraint.register in CLS_VR128X else 0
    assert isinstance(constraint, RegisterClassResult)
    register_class = constraint.register_class
    if register_class in _MASK_CLASSES:
        return 0
    assert register_class in _MOVED_CLASSES or all(
        register in CLS_GR64 for register in register_class
    ), register_class.name
    if register_class in (CLS_VR512, CLS_VR512_0_15):
        return 64
    if register_class in (CLS_VR256, CLS_VR256X):
        return 32
    return 16 if register_class in (CLS_VR128, CLS_VR128X) else 0


# The classes of the values make_copy(), spill() and reload() move; those of
# xmm16 to xmm31 under AVX-512 (x86/evex.py) move with VEX opcodes in those
# classes, which take their EVEX forms where a register needs it. ZMM values
# move with the EVEX opcodes of all 32.
_MOVED_CLASSES = (
    CLS_GR64,
    CLS_VR128,
    CLS_VR256,
    CLS_VR128X,
    CLS_VR256X,
    CLS_VR512,
    CLS_VR512_0_15,
)
_EXTENDED_CLASSES = frozenset({CLS_VR128X, CLS_VR256X})


def _extended_class(value: Value) -> RegisterClass | None:
    """The class of `value` if it reaches xmm16 to xmm31."""
    constraint = value.type
    if (
        isinstance(constraint, RegisterClassResult)
        and constraint.register_class in _EXTENDED_CLASSES
    ):
        return constraint.register_class
    return None


def _widen_moved(operation: MIOperation, register_class: RegisterClass | None) -> None:
    """Let a move's register operands and results take `register_class`."""
    if register_class is None:
        return
    for constraint in operand_constraints(operation):
        if isinstance(constraint, RegisterClassOperand):
            constraint.register_class = register_class
    for result in operation.results:
        if isinstance(result.type, RegisterClassResult):
            result.type.register_class = register_class


# The subregisters of a general purpose value within its low 32 bits.
_NARROW_SUBREGISTERS = frozenset(
    {
        X86SubReg.sub_8bit,
        X86SubReg.sub_8bit_hi,
        X86SubReg.sub_16bit,
        X86SubReg.sub_32bit,
    }
)


def is_narrow(value: Value) -> bool:
    """Whether `value` is a general purpose value of at most 32 bits, by its
    own type: a 32-bit copy, spill or reload moves all of it. The upper half
    of the register is not, which is cleared instead; nothing may rely on it
    other than to be zero (x86_allocate_registers() widens the arguments
    that something reads as sign-extended)."""
    constraint = value.type
    return (
        isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        and constraint.subregister_index in _NARROW_SUBREGISTERS
    )


def copy_register_class(value: Value) -> RegisterClass | None:
    """GPR/XMM/YMM/ZMM locations supported by make_copy; flags cannot be
    preserved. A value narrowed to a smaller GPR class, such as one read as
    a high byte (`x.gr64_abcd`), stays in it."""
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        register_class = constraint.register_class
        if register_class in _MOVED_CLASSES or register_class in _MASK_CLASSES:
            return register_class
        if all(register in CLS_GR64 for register in register_class):
            return register_class
        return None
    if isinstance(constraint, FixedRegisterResult):
        for cls in (CLS_GR64, CLS_VR128, CLS_VR256, CLS_VR512, CLS_VK64):
            if constraint.register in cls:
                return cls
    return None


def make_copy(
    before: MIOperation,
    value: Value,
    narrow: bool = False,
    register_class: RegisterClass | None = None,
    *,
    wide_masks: bool = True,
) -> Value:
    """A copy of `value` in front of `before`; a narrow value is copied with
    `movl`, which leaves the copy a narrow value too, and so is one with
    `narrow`, which is read as one (narrow_reads()).

    `register_class` is the class the copy is for, None for the value's
    own. A smaller class of the same registers becomes the copy's. One of
    XMM registers takes a YMM value's low half (`_copy_low_half()`): the
    move by the value's width would write a YMM register."""
    if _is_mask(value):
        return _copy_mask(before, value, register_class, wide_masks)
    if (
        register_class is not None
        and _vector_bytes(value) == 32
        and all(register in CLS_VR128X for register in register_class)
    ):
        return _copy_low_half(before, value, register_class)
    extended = _extended_class(value)
    if narrow or is_narrow(value):
        op = I_MOV32rr
    elif extended is not None:
        op = I_VMOVAPSYrr if extended is CLS_VR256X else I_VMOVAPSrr
    else:
        op = {0: I_MOV64rr, 16: I_MOVAPSrr, 32: I_VMOVAPSYrr, 64: I_VMOVAPSZrr}[
            _vector_bytes(value)
        ]
    properties = MIOperationProperties()
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=properties
    )
    add_reg_op(operation, op.OP_src, value)
    result = add_reg_res(operation, op.RES_dst)
    _widen_moved(operation, extended)
    result_type = result.type
    if (
        register_class is not None
        and isinstance(result_type, RegisterClassResult)
        and register_class is not result_type.register_class
        and subclass_of(register_class, result_type.register_class)
    ):
        result_type.register_class = register_class

    insert_before(before, operation)

    return result


def _mask_class(value: Value) -> RegisterClass:
    """The class of the mask register of `value`."""
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        return constraint.register_class
    return CLS_VK64


def _copy_mask(
    before: MIOperation,
    value: Value,
    register_class: RegisterClass | None,
    wide_masks: bool,
) -> Value:
    """Copy the mask to another mask register. AVX-512F alone has KMOVW."""
    op = I_KMOVQkk if wide_masks else I_KMOVWkk
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=MIOperationProperties()
    )
    add_reg_op(operation, op.OP_src, value)
    result = add_reg_res(operation, op.RES_dst)
    result_type = result.type
    assert isinstance(result_type, RegisterClassResult)
    result_type.register_class = register_class or _mask_class(value)
    insert_before(before, operation)
    return result


def _copy_low_half(
    before: MIOperation, value: Value, register_class: RegisterClass
) -> Value:
    """`vmovaps` of the XMM register inside the YMM register of `value`
    (`x.vr256<sub_xmm>`) into one of `register_class`, in front of
    `before`: the copy an operand of XMM registers reading a YMM value
    needs, which the scalar instructions reading a broadcast's low element
    tie or commute to."""
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        source_class = constraint.register_class
    else:
        assert isinstance(constraint, FixedRegisterResult)
        source_class = CLS_VR256X if constraint.register not in CLS_VR256 else CLS_VR256
    operation: MIOperation = Operation(
        name=I_VMOVAPSrr, block=INVALID_BLOCK, properties=MIOperationProperties()
    )
    operand = add_reg_op(operation, I_VMOVAPSrr.OP_src, value)
    source = operand_constraints(operation)[operand.number]
    assert isinstance(source, RegisterClassOperand)
    source.register_class = source_class
    source.subregister_index = X86SubReg.sub_xmm
    result = add_reg_res(operation, I_VMOVAPSrr.RES_dst)
    result_type = result.type
    assert isinstance(result_type, RegisterClassResult)
    result_type.register_class = register_class
    insert_before(before, operation)
    return result


def swap(
    before: Operation, first: Value, second: Value, narrow: bool = False
) -> tuple[Value, Value] | None:
    """`xchg` of two general purpose registers in front of `before`: `first`
    comes out in the register of `second` and the other way round. None for
    vector and mask registers, which have no swap. Two narrow values, or
    `narrow` ones, are swapped with `xchgl`."""
    if (
        _is_mask(first)
        or _is_mask(second)
        or _vector_bytes(first)
        or _vector_bytes(second)
    ):
        return None
    if narrow or (is_narrow(first) and is_narrow(second)):
        op = I_XCHG32rr
    else:
        op = I_XCHG64rr
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=MIOperationProperties()
    )
    add_reg_op(operation, op.OP_src1, first)
    add_reg_op(operation, op.OP_src2, second)
    # Each result is tied to its operand's register: dst1 holds what was in
    # src2, dst2 what was in src1.
    second_moved = add_reg_res(operation, op.RES_dst1)
    first_moved = add_reg_res(operation, op.RES_dst2)
    insert_before(before, operation)
    return first_moved, second_moved


# Constants materialized by instructions that clobber the flags, and their
# values: a rematerialization uses `mov $imm` instead, as LLVM's
# X86InstrInfo::reMaterialize() does, because the flags may be live where it
# goes. Late combine turns `mov $0` back into `xor` where they are not.
_FLAG_CLOBBERING_CONSTANTS: dict[OperationName, int] = {
    I_MOV32r0: 0,
    I_MOV32r1: 1,
    I_MOV32r_1: -1,
}
_MASK32 = 0xFFFFFFFF
_MASK64 = 0xFFFFFFFFFFFFFFFF


def rematerialize(before: Operation, value: Value) -> Value:
    """Clone the definition of `value` immediately before `before`: a pure
    instruction without operands, or a load from the constant pool, whose
    only operand is the ARBITRARY state and whose state result nobody reads.
    The clone gets its own copy of any address. A constant whose instruction
    clobbers the flags comes back as `mov $imm`, without the clobber."""
    assert isinstance(value.owner, Operation)
    defining_operation = value.owner
    name = defining_operation.name
    assert isinstance(name, MIOperationName)

    constant = _FLAG_CLOBBERING_CONSTANTS.get(name)
    if constant is not None:
        operation = Operation(
            name=I_MOV32ri,
            block=INVALID_BLOCK,
            properties=MOV32riProperties(src=constant),
        )
        result = add_reg_res(operation, I_MOV32ri.RES_dst)
        insert_before(before, operation)
        return result

    properties = clone_properties(defining_operation)
    assert isinstance(properties, MIOperationProperties)
    properties.operand_constraints = []
    operation = Operation(name=name, block=INVALID_BLOCK, properties=properties)
    for operand in defining_operation.operands:
        assert operand.value.type is type_state
        add_mi_operand(operation, type_state, operand.value)

    result = None
    for original in defining_operation.results:
        if original is not value:
            assert not original.uses
            operation.add_result(original.type)
            continue
        value_type = value.type
        assert isinstance(value_type, RegisterClassResult)
        result_type = RegisterClassResult(
            register_class=value_type.register_class,
            tied_to=value_type.tied_to,
            early_clobber=value_type.early_clobber,
        )
        result_type.subregister_index = value_type.subregister_index
        result = operation.add_result(result_type)
    assert result is not None
    insert_before(before, operation)
    return result


def make_spill_slot(
    value: Value, whole: bool = False, narrow: bool = False, *, wide_masks: bool = True
) -> StackObject:
    """A frame slot able to hold `value`'s register.

    Deciding a value needs a slot and filling it are separate steps: the
    allocator hands out the address as soon as something reloads from it, and
    places the store that fills it once it knows every point that needs it.
    A narrow value takes 4 bytes, and so does one with `narrow`, which is
    read as one (narrow_reads()); other general purpose values take 8, as
    does a narrow value with `whole`, which an instruction reads as a whole
    register and could read from the slot instead (folded_whole_reads()).
    """
    # Preserve the complete modeled register, including XMM upper lanes. A
    # YMM or ZMM slot keeps the frame's 16-byte alignment: vmovups needs no
    # more.
    narrow = (narrow or is_narrow(value)) and not whole
    size = _vector_bytes(value) or (4 if narrow else 8)
    if not wide_masks and _is_mask(value):
        size = 2
    return StackObject(
        size_bytes=size,
        alignment=min(size, 16),
        does_not_escape=True,
        model=StackModel.DIRECT_ACCESSES,
    )


def _whole_register_folds() -> frozenset[OperationName]:
    """The instructions whose reload folds read 64 bits of a slot."""
    names: set[OperationName] = {I_TEST64rr}
    for (register, _), (memory, _) in RELOAD_FOLDS.items():
        if any(
            isinstance(spec, AddressOperand) and spec.size == 64
            for spec in memory.operands_results
        ):
            names.add(register)
    return frozenset(names)


_WHOLE_REGISTER_FOLDS = _whole_register_folds()


def folded_whole_reads(function: MIFunction) -> set[Value]:
    """The narrow values that an instruction reads as a whole register, such
    as a zero-extended `i32` added to an `i64`, where fold_reload() could
    read them from a spill slot: their slot keeps 8 bytes, so that it still
    can."""
    values: set[Value] = set()
    for block in function.blocks:
        for operation in block.operations:
            if operation.name not in _WHOLE_REGISTER_FOLDS:
                continue
            for operand, constraint in zip(
                operation.operands, operand_constraints(operation), strict=True
            ):
                if (
                    isinstance(constraint, RegisterClassOperand)
                    and constraint.subregister_index is None
                    and is_narrow(operand.value)
                ):
                    values.add(operand.value)
    return values


def narrow_reads(function: MIFunction) -> set[Value]:
    """The general purpose values that are whole registers by their own type
    and whose readers all read 32 bits or fewer: operands of a subregister
    (operand_bits()), and edges into block arguments that are narrow
    (is_narrow()) or such values themselves. The arguments of the exit block,
    which the caller receives, are read whole.

    A 32-bit copy, spill or reload of such a value moves all that is read of
    it, as of a narrow value. The analysis starts from every candidate and
    removes the values read whole, then the values reaching a removed
    argument, so a loop's arguments that read only each other stay narrow.
    """
    candidates: set[Value] = set()
    exit = function.exit()
    for block in function.blocks:
        # The exit's arguments are what the function returns and keeps.
        for value in () if block is exit else block.arguments:
            if _whole_register(value):
                candidates.add(value)
        for operation in block.operations:
            for value in operation.results:
                if _whole_register(value):
                    candidates.add(value)
    wide = [value for value in candidates if not _read_narrow(value, candidates)]
    while wide:
        value = wide.pop()
        if value not in candidates:
            continue
        candidates.remove(value)
        block = value.owner
        if isinstance(block, Block):
            for edge in block.ins:
                incoming = edge.operands[value.number].value
                if incoming in candidates:
                    wide.append(incoming)
    return candidates


def _whole_register(value: Value) -> bool:
    """Whether `value` is a general purpose value of a whole register."""
    constraint = value.type
    if (
        not isinstance(constraint, (RegisterClassResult, FixedRegisterResult))
        or constraint.subregister_index is not None
        or is_arbitrary(value)
    ):
        return False
    return copy_register_class(value) is not None and _vector_bytes(value) == 0


def _read_narrow(value: Value, candidates: set[Value]) -> bool:
    """Whether every reader of `value` reads 32 bits or fewer of it, taking
    the arguments among `candidates` to."""
    for use in value.uses:
        if isinstance(use, OpOperand):
            if operand_bits(use.owner, use.number) is None:
                return False
            continue
        if not isinstance(use, BlockEdgeOperand):
            return False
        argument = use.owner.dest.arguments[use.number]
        if not is_narrow(argument) and argument not in candidates:
            return False
    return True


# The allocator's stores and loads, by the size of the slot.
_SPILLS = {
    4: I_MOV32mr,
    8: I_MOV64mr,
    16: I_MOVUPSmr,
    32: I_VMOVUPSYmr,
    64: I_VMOVUPSZmr,
}
_RELOADS = {
    4: I_MOV32rm,
    8: I_MOV64rm,
    16: I_MOVUPSrm,
    32: I_VMOVUPSYrm,
    64: I_VMOVUPSZrm,
}


def spill(before: Operation, value: Value, stack_address: StackObject) -> Value:
    """Store `value` to the frame, into the slot `stack_address` names.

    The slot's size decides how much: a 4-byte slot belongs to a narrow
    value, and whatever else is stored there carries its bits, such as a
    wider value an edge passes to a narrow block argument.
    """
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)
    frame_state = frame_setup(function)

    extended = _extended_class(value)
    if _is_mask(value):
        op = I_KMOVWmk if stack_address.size_bytes == 2 else I_KMOVQmk
    elif extended is not None:
        op = I_VMOVUPSYmr if extended is CLS_VR256X else I_VMOVUPSmr
    else:
        op = _SPILLS[stack_address.size_bytes]
    assert (op in (I_MOV32mr, I_MOV64mr)) == (
        _vector_bytes(value) == 0 and not _is_mask(value)
    )
    properties = op.properties_type()
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=properties
    )
    add_state_op(operation, op.OP_state, frame_state)
    add_reg_op(operation, op.OP_src, value)
    address = ConstantAddress(
        offset=0,
        relocation=RelocationType.STACK_ADDRESS,
        symbol_or_stackaddress=stack_address,
    )
    add_address_op(
        operation, op.OP_dst, address=address, base=None, index=None, scale=1
    )
    result = add_state_res(operation, op.RES_state)
    _widen_moved(operation, extended)

    insert_before(before, operation)

    return result


def register_constant(operation: Operation) -> int | None:
    """The contents of the whole register, as an unsigned number, that an
    instruction without register operands sets to an integer; None for other
    operations."""
    name = operation.name
    constant = _FLAG_CLOBBERING_CONSTANTS.get(name)
    if constant is None:
        if name not in (I_MOV32ri, I_MOV64ri32, I_MOV64ri):
            return None
        constant = immediate_number(
            cast(ImmediateSourceProperties, operation.properties).src
        )
        if constant is None:
            return None
    return constant & (_MASK64 if name in (I_MOV64ri32, I_MOV64ri) else _MASK32)


def spill_constant(before: Operation, value: Value, stack_address: StackObject) -> bool:
    """Store the constant `value` to the frame as an immediate, where an
    instruction has room for it: one of 32 bits, sign-extended for a slot of
    8 bytes. False for anything else."""
    assert isinstance(value.owner, Operation)
    constant = register_constant(value.owner)
    if constant is None:
        return False
    if stack_address.size_bytes == 4:
        op = I_MOV32mi
        source = constant & _MASK32
        source -= (source & 0x80000000) << 1
    elif stack_address.size_bytes == 8:
        op = I_MOV64mi32
        source = constant - ((constant >> 63) << 64)
        if not -0x80000000 <= source < 0x80000000:
            return False
    else:
        return False
    function = before.block.parent
    assert isinstance(function, MIFunction)
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=op.properties_type(src=source)
    )
    add_state_op(operation, op.OP_state, frame_setup(function))
    address = ConstantAddress(
        offset=0,
        relocation=RelocationType.STACK_ADDRESS,
        symbol_or_stackaddress=stack_address,
    )
    add_address_op(
        operation, op.OP_dst, address=address, base=None, index=None, scale=1
    )
    add_state_res(operation, op.RES_state)
    insert_before(before, operation)
    return True


# TEST x,x and CMP x,0 produce the same modeled flags. Unlike an ordinary
# register/memory fold this consumes both occurrences of the spilled value.
_SELF_TEST_FOLDS = {
    I_TEST8rr: I_CMP8mi,
    I_TEST16rr: I_CMP16mi,
    I_TEST32rr: I_CMP32mi,
    I_TEST64rr: I_CMP64mi32,
}


def fold_reload(
    operation: Operation,
    index: int,
    stack_address: StackObject,
    dying: frozenset[int] = frozenset(),
    living_on: frozenset[Register] = frozenset(),
) -> tuple[MIOperation, dict[int, int]] | None:
    """Read operand `index` of `operation` from the stack slot instead.

    Where RELOAD_FOLDS has a memory form for that operand, build it in place of
    `operation` and return it, with the new index of each of the other
    operands. A repeated input must be folded in all positions: TEST x,x
    becomes a same-width CMP of the slot against zero. The results keep
    their identity, as values the allocator already
    knows. The slot is read at the operation, as a reload in front of it would
    have; the load depends on frame setup only, as reload() explains.
    An integer comparison may swap operands to fold its left input when
    every flags consumer has a corresponding condition. Returned operand
    indices still refer to the original, unswapped operation. An ordinary
    call reads its target from the slot where the policy folds call target
    loads; it keeps its state operand and result, and its operands and
    results beyond those its opcode declares.

    `dying` holds the operands whose values `operation` reads last, and
    `living_on` the registers holding values that live on past it. A LEA
    that adds two registers becomes an `add` from the slot into the other
    register where that one dies here and no flags live on across it
    (`_fold_lea()`).
    """
    function = operation.block.parent
    assert isinstance(function, MIFunction)
    if (
        isinstance(operation.properties, InlineAsmProperties)
        and index not in dying
        and len(operation.operands[index].value.uses) > 1
    ):
        # Keep a reload needed by another reader, including on an edge.
        # A post-allocation restore with a single use can always disappear.
        return None
    if operation.name is I_CALL64r and not _call_target_folds(operation):
        return None
    address = ConstantAddress(
        offset=0,
        relocation=RelocationType.STACK_ADDRESS,
        symbol_or_stackaddress=stack_address,
    )
    state = frame_setup(function)
    folded = _fold_operand(operation, index, address, state)
    if folded is not None:
        return folded
    if operation.name in _LEA_ADDITIONS:
        return _fold_lea(operation, index, address, state, dying, living_on)
    if operation.name not in COMPARISONS:
        return None
    commutations = can_commute(operation)
    if not commutations:
        return None
    swap = commutations[0]
    if index not in (swap.index0, swap.index1):
        return None
    other = swap.index1 if index == swap.index0 else swap.index0
    swap.commute(operation)
    folded = _fold_operand(operation, other, address, state)
    if folded is None:
        swap.commute(operation)
        return None
    replacement, moved = folded
    renamed = {swap.index0: swap.index1, swap.index1: swap.index0}
    return replacement, {renamed.get(old, old): new for old, new in moved.items()}


# The LEA of two registers, and the addition reading one of them from memory.
_LEA_ADDITIONS: dict[OperationName, MIOperationName] = {
    I_LEA64_32r: I_ADD32rm,
    I_LEA64r: I_ADD64rm,
}


def _fold_lea(
    operation: Operation,
    index: int,
    address: ConstantAddress,
    state: Value,
    dying: frozenset[int],
    living_on: frozenset[Register],
) -> tuple[MIOperation, dict[int, int]] | None:
    """`lea (%a,%b), %r` with `%a` read from `address`: `add mem, %b` into
    the register of `%b`, which must die here, as selection's LEA avoided a
    copy of a value that lives on. The addition writes the flags the LEA
    left alone, so no flags may live on across it, `living_on` says: not
    those defined earlier in the block, nor those a predecessor computed
    for a branch here or further on. Late combining turns the LEAs that end
    up in their operand's register into additions too."""
    memory = _LEA_ADDITIONS.get(operation.name)
    if memory is None:
        return None
    lea = cast(MemorySourceProperties, operation.properties).src
    assert isinstance(lea, AddressProperties)
    constant = lea.address
    if (
        len(operation.operands) != 2
        or len(operation.results) != 1
        or {lea.base, lea.index} != {0, 1}
        or lea.scale != 0
        or lea.segment is not None
        or (
            constant is not None
            and (
                constant.offset != 0
                or constant.relocation is not RelocationType.ABSOLUTE
                or constant.symbol_or_stackaddress is not None
            )
        )
    ):
        return None
    other = 1 - index
    kept = operation.operands[other].value
    if other not in dying or kept is operation.operands[index].value:
        return None
    slot = address.symbol_or_stackaddress
    width = 8 if memory is I_ADD64rm else 4
    if isinstance(slot, StackObject) and width > slot.size_bytes:
        return None
    if R_EFLAGS in living_on:
        return None
    replacement: MIOperation = Operation(
        name=memory, block=INVALID_BLOCK, properties=memory.properties_type()
    )
    moved: dict[int, int] = {}
    for spec in memory.operands_results:
        if isinstance(spec, ReadState):
            add_state_op(replacement, spec, state)
        elif isinstance(spec, ReadRegister):
            add_reg_op(replacement, spec, kept)
            moved[other] = spec.operand_index
        elif isinstance(spec, AddressOperand):
            add_address_op(replacement, spec, copy(address), None, None, 1)
        elif isinstance(spec, (WriteState, AntiDependencyState)):
            add_state_res(replacement, spec)
        elif isinstance(spec, WriteRegister) and spec.tied_to is not None:
            # The sum keeps its identity, a value the allocator knows.
            result = operation.results[0]
            result.owner = replacement
            result.number = len(replacement.results)
            replacement.results.append(result)
            assert isinstance(result.type, RegisterClassResult)
            result.type.tied_to = spec.tied_to
            tied = operand_constraints(replacement)[spec.tied_to]
            assert isinstance(tied, RegisterClassOperand)
            tied.tied_to = result.number
        elif isinstance(spec, WriteRegister):
            add_reg_res(replacement, spec)
    insert_before(operation, replacement)
    operation.results.clear()
    invalidate_operation(operation)
    return replacement, moved


def _keep_low_half(
    operand: OpOperand, constraint: OperandConstraintType | None
) -> None:
    """Let `operand` read the XMM or YMM register inside a wider value as the
    operand of the register form did (`x.vr256<sub_xmm>`, x86_combine)."""
    if isinstance(
        constraint, RegisterClassOperand
    ) and constraint.subregister_index in (X86SubReg.sub_xmm, X86SubReg.sub_ymm):
        new = operand_constraints(operand.owner)[operand.number]
        assert isinstance(new, RegisterClassOperand)
        new.register_class = constraint.register_class
        new.subregister_index = constraint.subregister_index


def _asm_input(operation: Operation, index: int) -> AsmOperand | None:
    properties = operation.props(InlineAsmProperties)
    function = operation.block.parent
    assert isinstance(function, MIFunction)
    if (
        function.has_property(DYNAMIC_STACK)
        or properties.clobbers & R_RSP.register_units
        or function_policy(function).naked
    ):
        return None
    return next(
        (
            entry
            for entry in properties.asm.entries
            if entry.memory_allowed and entry.index == index
        ),
        None,
    )


def fold_operand_from(
    operation: Operation,
    index: int,
    load: Operation,
    memory: MIOperationName,
    renames: dict[str, str],
    state: Value,
) -> MIOperation | None:
    """Read operand `index` of `operation` as `memory`, the memory form
    RELOAD_FOLDS gives with its `renames` or another of the same operands,
    from the address of `load`, base and index registers included, in
    `state`. Returns the replacement; the caller gives the readers of the
    load's state its state result."""
    opcode = load.name
    assert isinstance(opcode, MIOperationName)
    spec = next(
        spec for spec in opcode.operands_results if isinstance(spec, AddressOperand)
    )
    assert spec.name is not None
    source = getattr(load.properties, spec.name)
    assert isinstance(source, AddressProperties)
    base = load.operands[source.base].value if source.base >= 0 else None
    index_value = load.operands[source.index].value if source.index >= 0 else None
    folded = _fold_operand(
        operation,
        index,
        source.address,
        state,
        form=(memory, renames),
        address_registers=(base, index_value, source.scale, source.segment),
    )
    return None if folded is None else folded[0]


def _fold_operand(
    operation: Operation,
    index: int,
    address: ConstantAddress | None,
    state: Value,
    *,
    form: tuple[MIOperationName, dict[str, str]] | None = None,
    address_registers: tuple[Value | None, Value | None, int, Segment | None] = (
        None,
        None,
        1,
        None,
    ),
) -> tuple[MIOperation, dict[int, int]] | None:
    """`fold_reload()` for any constant address, read in `state`; or as
    `form` in place of RELOAD_FOLDS' entry, with the base, index, scale and
    segment of `address_registers` (`fold_operand_from()`)."""
    name = operation.name
    assert isinstance(name, MIOperationName)
    registers = {
        spec.name: spec.operand_index
        for spec in name.operands_results
        if isinstance(spec, ReadRegister) and spec.name is not None
    }
    folded = next((key for key, at in registers.items() if at == index), None)
    value = operation.operands[index].value
    repeated = sum(operand.value is value for operand in operation.operands) > 1
    self_test = name in _SELF_TEST_FOLDS and repeated
    asm_input = None
    if isinstance(operation.properties, InlineAsmProperties):
        if (
            repeated
            or address is None
            or not isinstance(address.symbol_or_stackaddress, StackObject)
        ):
            return None
        asm_input = _asm_input(operation, index)
        if asm_input is None:
            return None
        memory, renames = name, {}
    elif self_test:
        memory, renames = _SELF_TEST_FOLDS[name], {}
    else:
        # Folding only one occurrence still needs a reload for the other.
        if repeated:
            return None
        entry = form
        if entry is None and folded is not None:
            entry = RELOAD_FOLDS.get((name, folded))
        if entry is None:
            return None
        memory, renames = entry
    slot = None if address is None else address.symbol_or_stackaddress
    access = (
        asm_input.bits
        if asm_input is not None
        else next(
            spec.size
            for spec in memory.operands_results
            if isinstance(spec, AddressOperand)
        )
    )
    if isinstance(slot, StackObject) and access > 8 * slot.size_bytes:
        # A 64-bit read of a narrow value's 4-byte slot.
        return None
    constraint = operand_constraints(operation)[index]
    if (
        isinstance(constraint, RegisterClassOperand)
        and constraint.subregister_index == X86SubReg.sub_8bit_hi
    ):
        # That byte is at offset 1 in the slot; the fold reads offset 0.
        return None
    if isinstance(constraint, RegisterClassOperand) and constraint.outer_class:
        # The memory form would read past the value's slot.
        return None
    properties_type = memory.properties_type
    assert issubclass(properties_type, MIOperationProperties)
    # Immediates, such as the one a `cmp` or `test` compares with; a
    # self-test compares with zero.
    immediates = {
        field.name: 0 if self_test else getattr(operation.properties, field.name)
        for field in fields(properties_type)
        if field.init and (self_test or hasattr(operation.properties, field.name))
    }
    properties = properties_type(**immediates)
    if asm_input is not None:
        assert isinstance(properties, InlineAsmProperties)
        read = AsmOperand(
            AsmOperandKind.MEMORY,
            index,
            asm_input.bits,
            address=AddressProperties(address),
        )
        properties.asm = replace(
            properties.asm,
            entries=tuple(
                read if item is asm_input else item for item in properties.asm.entries
            ),
        )
    replacement: MIOperation = Operation(
        name=memory, block=INVALID_BLOCK, properties=properties
    )
    moved: dict[int, int] = {}
    old_results = [
        operation.results[spec.result_index]
        for spec in name.operands_results
        if isinstance(spec, WriteRegister)
    ]
    old_states = [
        operation.results[spec.result_index]
        for spec in name.operands_results
        if isinstance(spec, WriteState)
    ]
    # An operation that reads state, such as a call, keeps its place in
    # the state chain; the memory form of any other reads frame setup.
    own_state = next(
        (
            operation.operands[spec.operand_index].value
            for spec in name.operands_results
            if isinstance(spec, ReadState)
        ),
        state,
    )
    for spec in memory.operands_results:
        if isinstance(spec, ReadState):
            add_state_op(replacement, spec, own_state)
        elif isinstance(spec, ReadRegister):
            assert spec.name is not None
            source = registers[renames.get(spec.name, spec.name)]
            operand = add_reg_op(replacement, spec, operation.operands[source].value)
            _keep_low_half(operand, operand_constraints(operation)[source])
            moved[source] = spec.operand_index
        elif isinstance(spec, AddressOperand):
            base, index_value, scale, segment = address_registers
            add_address_op(
                replacement,
                spec,
                None if address is None else copy(address),
                base,
                index_value,
                scale,
                segment,
            )
        elif isinstance(spec, WriteState) and old_states:
            # The state result of such an operation, which others read.
            _move_result(old_states.pop(0), replacement)
        elif isinstance(spec, (WriteState, AntiDependencyState)):
            add_state_res(replacement, spec)
        elif isinstance(spec, WriteRegister):
            # The register form's results, in the same order.
            result = old_results.pop(0)
            _move_result(result, replacement)
            if isinstance(result.type, RegisterClassResult):
                result.type.tied_to = spec.tied_to
            if spec.tied_to is not None:
                # Both sides of the tie, as add_reg_res() records it.
                tied = operand_constraints(replacement)[spec.tied_to]
                assert isinstance(tied, RegisterClassOperand)
                tied.tied_to = result.number
    assert not old_results
    # Operands and results beyond those the opcode declares, such as a
    # call's arguments, frame readiness and results, with their constraints.
    declared = _declared_operands(name)
    constraints = operand_constraints(operation)
    for source in range(declared, len(operation.operands)):
        if asm_input is not None and source == index:
            # Frame readiness in the old input position preserves every
            # other operand number, including ties and address references.
            add_mi_operand(replacement, type_state, state)
            continue
        constraint = constraints[source]
        assert constraint is not None
        moved[source] = len(replacement.operands)
        add_mi_operand(replacement, copy(constraint), operation.operands[source].value)
    for result in operation.results[len(replacement.results) :]:
        _move_result(result, replacement)
    # Whatever is not carried over would be lost: every operand but the
    # folded value and the state is in the replacement, and every result.
    assert all(
        source in moved or operand.value is value or operand.value is own_state
        for source, operand in enumerate(operation.operands)
    ), f"{name.name}: an operand is lost in the fold into {memory.name}"
    assert all(result.owner is replacement for result in operation.results), (
        f"{name.name}: a result is lost in the fold into {memory.name}"
    )
    insert_before(operation, replacement)
    operation.results.clear()
    invalidate_operation(operation)
    return replacement, moved


def _declared_operands(name: MIOperationName) -> int:
    """How many operands the opcode itself declares; a call has more."""
    return sum(
        getattr(spec, "operand_index", None) is not None
        for spec in name.operands_results
    )


def _move_result(result: Value, replacement: Operation) -> None:
    """Make `result` the next result of `replacement`, keeping its uses."""
    result.owner = replacement
    result.number = len(replacement.results)
    replacement.results.append(result)


# Loads of whole vectors from the constant pool.
_POOL_LOADS = frozenset({I_MOVUPSrm, I_VMOVUPSrm, I_VMOVUPSYrm, I_VMOVUPSZrm})
_SCALAR_POOL_LOADS = frozenset({I_MOVSSrm, I_MOVSDrm, I_VMOVSSrm, I_VMOVSDrm})


def _clobbering_loop_blocks(function: MIFunction) -> set[Block]:
    """Blocks in loops containing an operation that destroys every XMM choice."""
    clobbers = [
        block
        for block in function.blocks
        if any(_clobbers_xmm_bank(operation) for operation in block.operations)
    ]
    if not clobbers:
        return set()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    affected: set[Loop[Block]] = set()
    for block in clobbers:
        loop = loops.node2loop.get(block)
        while loop is not None and loop.parent is not None and loop not in affected:
            affected.add(loop)
            loop = loop.parent
    return {block for block, loop in loops.node2loop.items() if loop in affected}


def _clobbers_xmm_bank(operation: Operation) -> bool:
    units = clobbered_register_units(operation)
    return bool(units) and all(
        register.register_units & units for register in CLS_VR128
    )


def _scalar_pool_users(result: Value, width: int) -> list[OpOperand] | None:
    """Direct folds, one reader per block, without widening the pool read."""
    users: list[OpOperand] = []
    blocks: set[Block] = set()
    for use in result.uses:
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        name = user.name
        if (
            not isinstance(name, MIOperationName)
            or user.has_trait(UNSCHEDULED)
            or user.block in blocks
            or sum(operand.value is result for operand in user.operands) != 1
        ):
            return None
        register = next(
            (
                spec.name
                for spec in name.operands_results
                if isinstance(spec, ReadRegister) and spec.operand_index == use.number
            ),
            None,
        )
        entry = RELOAD_FOLDS.get((name, register)) if register is not None else None
        constraint = operand_constraints(user)[use.number]
        if (
            entry is None
            or not isinstance(constraint, RegisterClassOperand)
            or constraint.outer_class
            or constraint.subregister_index is not None
            or any(
                spec.size != width
                for spec in entry[0].operands_results
                if isinstance(spec, AddressOperand)
            )
        ):
            return None
        users.append(use)
        blocks.add(user.block)
    return users or None


def _pool_read(load: Operation) -> tuple[ConstantAddress, int, Value] | None:
    """The address, access size and ARBITRARY state of a whole load from the
    constant pool, scalar or vector; None for any other operation."""
    name = load.name
    if (name not in _POOL_LOADS and name not in _SCALAR_POOL_LOADS) or len(
        load.operands
    ) != 1:
        return None
    state = load.operands[0].value
    if not is_arbitrary(state):
        return None
    assert isinstance(name, MIOperationName)
    spec = name.OP_src
    assert isinstance(spec, AddressOperand) and spec.name is not None
    properties = getattr(load.properties, spec.name)
    address = properties.address
    if (
        not isinstance(address, ConstantAddress)
        or address.relocation is not RelocationType.RIPREL
        or properties.base != -1
        or properties.index != -1
    ):
        return None
    return address, spec.size, state


# The loads of an argument from its incoming stack slot, VEX forms included.
_ARGUMENT_LOADS = frozenset(
    {
        I_MOV64rm,
        I_MOVSSrm,
        I_MOVSDrm,
        I_VMOVSSrm,
        I_VMOVSDrm,
        I_MOVUPSrm,
        I_VMOVUPSrm,
    }
)


def _argument_read(load: Operation) -> tuple[ConstantAddress, int, Value] | None:
    """The address, access size and frame-ready state of a load of an
    argument from its incoming stack slot that depends on the frame alone
    (X86Policy.stack_argument_homes); None for any other operation.
    Nothing writes such a slot: selection makes these loads only in a
    function that forwards no stack arguments to a tail call, whose stores
    would (`_forwards_stack_arguments()` in x86/isel/__init__.py)."""
    name = load.name
    if name not in _ARGUMENT_LOADS or not load.operands:
        return None
    # The frame-ready state, also as the state of the address.
    if not all(is_frame_ready(operand.value) for operand in load.operands):
        return None
    state = load.operands[0].value
    assert isinstance(name, MIOperationName)
    spec = name.OP_src
    assert isinstance(spec, AddressOperand) and spec.name is not None
    properties = getattr(load.properties, spec.name)
    address = properties.address
    if (
        not isinstance(address, ConstantAddress)
        or address.relocation is not RelocationType.STACK_ADDRESS
        or address.offset != 0
        or properties.base != -1
        or properties.index != -1
    ):
        return None
    slot = address.symbol_or_stackaddress
    if not isinstance(slot, StackObject) or slot.incoming_offset is None:
        return None
    return address, spec.size, state


def _constant_key(
    operation: Operation, spec: AddressOperand
) -> tuple[object, int, int] | None:
    """The pool symbol, offset and access size of a memory operand that
    reads only the constant pool, for regalloc/check.py; for one that reads
    the start of an argument's incoming stack slot, the slot, with no size:
    a narrower read of it reads the low part of the argument."""
    assert spec.name is not None
    properties = getattr(operation.properties, spec.name)
    address = properties.address
    if (
        not isinstance(address, ConstantAddress)
        or properties.base != -1
        or properties.index != -1
    ):
        return None
    if address.relocation is RelocationType.STACK_ADDRESS:
        slot = address.symbol_or_stackaddress
        if (
            isinstance(slot, StackObject)
            and slot.incoming_offset is not None
            and address.offset == 0
        ):
            return slot, 0, 0
        return None
    if address.relocation is not RelocationType.RIPREL:
        return None
    return address.symbol_or_stackaddress, address.offset, spec.size


def is_constant_pool_load(operation: Operation) -> bool:
    """Whether a whole rematerializable load reads a constant pool entry."""
    return _pool_read(operation) is not None


def constant_read(operation: Operation) -> tuple[object, int, int] | None:
    """What a whole load from the constant pool reads, as the key
    regalloc/check.py matches folded reads by; None for other operations."""
    if _pool_read(operation) is None and _argument_read(operation) is None:
        return None
    name = operation.name
    assert isinstance(name, MIOperationName)
    spec = name.OP_src
    assert isinstance(spec, AddressOperand)
    return _constant_key(operation, spec)


def _call_target_folds(operation: Operation) -> bool:
    """Whether a call may read its target from a stack slot: as for a load
    folded in selection (`fold_call_target_loads`)."""
    function = operation.block.parent
    assert isinstance(function, MIFunction)
    return function_policy(function).fold_call_target_loads


def folds_reload(operation: Operation, index: int) -> bool:
    """Whether fold_reload() has a memory form reading operand `index` of
    `operation` from a stack slot, without building it: RELOAD_FOLDS's
    form, a self-test's comparison with zero, or an integer comparison's
    with its operands swapped. A LEA, whose fold depends on what dies
    there, does not count."""
    name = operation.name
    if not isinstance(name, MIOperationName):
        return False
    value = operation.operands[index].value
    if sum(operand.value is value for operand in operation.operands) > 1:
        return name in _SELF_TEST_FOLDS
    if isinstance(operation.properties, InlineAsmProperties):
        return _asm_input(operation, index) is not None
    folded = next(
        (
            spec.name
            for spec in name.operands_results
            if isinstance(spec, ReadRegister) and spec.operand_index == index
        ),
        None,
    )
    if name is I_CALL64r and not _call_target_folds(operation):
        return False
    if folded is None or (name, folded) not in RELOAD_FOLDS:
        if name not in COMPARISONS:
            return False
        commutations = can_commute(operation)
        return bool(commutations) and index in (
            commutations[0].index0,
            commutations[0].index1,
        )
    constraint = operand_constraints(operation)[index]
    return not isinstance(constraint, RegisterClassOperand) or (
        constraint.subregister_index != X86SubReg.sub_8bit_hi
        and constraint.outer_class is None
    )


def _memory_form_size(
    operation: Operation, index: int, low_part: bool = False
) -> int | None:
    """The access size of the memory form RELOAD_FOLDS has for operand
    `index` of `operation`, read alone; None where there is none. With
    `low_part`, also for an operand that reads the low part of its value,
    which is at the start of the value's bytes."""
    name = operation.name
    if not isinstance(name, MIOperationName):
        return None
    value = operation.operands[index].value
    if sum(operand.value is value for operand in operation.operands) != 1:
        return None
    register = next(
        (
            spec.name
            for spec in name.operands_results
            if isinstance(spec, ReadRegister) and spec.operand_index == index
        ),
        None,
    )
    entry = RELOAD_FOLDS.get((name, register)) if register is not None else None
    constraint = operand_constraints(operation)[index]
    if (
        entry is None
        or not isinstance(constraint, RegisterClassOperand)
        or constraint.outer_class
        or (
            constraint.subregister_index is not None
            and (not low_part or constraint.subregister_index == X86SubReg.sub_8bit_hi)
        )
    ):
        return None
    return next(
        spec.size
        for spec in entry[0].operands_results
        if isinstance(spec, AddressOperand)
    )


def fold_constant(
    operation: Operation, index: int, definition: Value
) -> tuple[MIOperation, dict[int, int]] | None:
    """Read operand `index` of `operation` from the constant pool entry that
    `definition` loads, in place of rematerializing the load: the memory
    form, as fold_reload() gives it, where it reads exactly the entry. The
    same for an argument that `definition` loads from its incoming stack
    slot (_argument_read()), where the form reads no more than the load: a
    read of fewer bits reads the low part, as it does of a spill slot.
    A call through an incoming argument follows the same target policy
    as one through a spilled pointer."""
    if operation.name is I_CALL64r and not _call_target_folds(operation):
        return None
    load = definition.owner
    if not isinstance(load, Operation):
        return None
    read = _pool_read(load)
    if read is not None:
        address, size, state = read
        if _memory_form_size(operation, index) != size:
            return None
        return _fold_operand(operation, index, copy(address), state)
    read = _argument_read(load)
    if read is None:
        return None
    address, size, state = read
    form = _memory_form_size(operation, index, low_part=True)
    if form is None or form > size:
        return None
    return _fold_operand(operation, index, copy(address), state)


def fold_constant_loads(
    function: MIFunction,
    *,
    vector: bool = True,
    scalar_local: bool = True,
    scalar_loop: bool = True,
) -> bool:
    """Read a constant from the pool in the instruction that uses it,
    where that is its only use and in its block: `paddd .Lconst(%rip)` in
    place of a `movups` to a register, as llc does. A constant that placement
    hoisted out of a loop, or that several instructions share, stays in its
    register. The pool load and its readers take the ARBITRARY state, so the
    fold moves nothing out of the state chain.

    Scalar constants also fold across blocks of loops containing full XMM
    clobbers, where keeping a hoisted register value requires restores. All
    readers must have same-width memory forms, with at most one per block.
    This is a profitability policy, not a guarantee about paths through the
    clobber: rare calls can make the additional memory reads a tradeoff.
    `vector`, `scalar_local` and `scalar_loop` allow the three kinds: a
    vector's sole reader, a scalar's sole reader in its block, the scalar
    readers in clobbering loops."""
    changed = False
    clobbering: set[Block] | None = None
    for block in function.blocks:
        for load in list(block.operations):
            scalar = load.name in _SCALAR_POOL_LOADS
            if (load.name not in _POOL_LOADS and not scalar) or len(load.operands) != 1:
                continue
            if not (scalar_local or scalar_loop if scalar else vector):
                continue
            state = load.operands[0].value
            if not is_arbitrary(state):
                continue
            name = load.name
            assert isinstance(name, MIOperationName)
            spec = name.OP_src
            assert isinstance(spec, AddressOperand)
            assert spec.name is not None
            properties = getattr(load.properties, spec.name)
            address = properties.address
            if (
                not isinstance(address, ConstantAddress)
                or address.relocation is not RelocationType.RIPREL
                or properties.base != -1
                or properties.index != -1
            ):
                continue
            result = load.results[cast(WriteRegister, name.RES_dst).result_index]
            if any(r.uses for r in load.results if r is not result):
                continue
            if scalar:
                uses = _scalar_pool_users(result, spec.size)
                if uses is None:
                    continue
                local = len(uses) == 1 and uses[0].owner.block is block
                if not (scalar_local if local else scalar_loop):
                    continue
                if not local:
                    if clobbering is None:
                        clobbering = _clobbering_loop_blocks(function)
                    if any(use.owner.block not in clobbering for use in uses):
                        continue
                for use in uses:
                    folded = _fold_operand(use.owner, use.number, address, state)
                    assert folded is not None
            else:
                if len(result.uses) != 1:
                    continue
                (use,) = result.uses
                if (
                    not isinstance(use, OpOperand)
                    or use.owner.block is not block
                    or use.owner.has_trait(UNSCHEDULED)
                    or _fold_operand(use.owner, use.number, address, state) is None
                ):
                    continue
            for operand in load.operands:
                operand.clear()
            invalidate_operation(load)
            changed = True
    return changed


def reload(
    before: Operation,
    stack_address: StackObject,
    register_class: RegisterClass | None = None,
) -> Value:
    """Load a spilled value back out of the frame.

    Instruction order is fixed by the time anything reloads -- scheduling has
    run, and nothing after register allocation reorders -- so the load only
    depends on frame setup, not the state of the store that filled the slot.
    """
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)

    # A 4-byte GPR reload is narrow. On AVX-512F without BW the mask
    # spill is two bytes, the full width that KMOVW can preserve.
    extended = register_class if register_class in _EXTENDED_CLASSES else None
    mask = register_class if register_class in _MASK_CLASSES else None
    if mask is not None:
        op = I_KMOVWkm if stack_address.size_bytes == 2 else I_KMOVQkm
    elif extended is not None:
        op = I_VMOVUPSYrm if extended is CLS_VR256X else I_VMOVUPSrm
    else:
        op = _RELOADS[stack_address.size_bytes]
    properties = op.properties_type()
    operation: MIOperation = Operation(
        name=op, block=INVALID_BLOCK, properties=properties
    )
    add_state_op(operation, op.OP_state, frame_setup(function))
    address = ConstantAddress(
        offset=0,
        relocation=RelocationType.STACK_ADDRESS,
        symbol_or_stackaddress=stack_address,
    )
    add_address_op(
        operation, op.OP_src, address=address, base=None, index=None, scale=1
    )
    _result_state = add_state_res(operation, op.RES_state)
    result_value = add_reg_res(operation, op.RES_dst)
    _widen_moved(operation, extended or mask)

    insert_before(before, operation)

    return result_value


_COPIES = frozenset(
    {
        I_MOV32rr,
        I_MOV64rr,
        I_MOVAPSrr,
        I_VMOVAPSrr,
        I_VMOVAPSYrr,
        I_VMOVAPSZrr,
        I_KMOVQkk,
        I_KMOVWkk,
    }
)
_SLOT_STORES = frozenset(
    {
        I_MOV32mr,
        I_MOV64mr,
        I_MOVUPSmr,
        I_VMOVUPSmr,
        I_VMOVUPSYmr,
        I_VMOVUPSZmr,
        I_KMOVQmk,
        I_KMOVWmk,
    }
)
_SLOT_LOADS = frozenset(
    {
        I_MOV32rm,
        I_MOV64rm,
        I_MOVUPSrm,
        I_VMOVUPSrm,
        I_VMOVUPSYrm,
        I_VMOVUPSZrm,
        I_KMOVQkm,
        I_KMOVWkm,
    }
)
# The transfers that keep only the low 32 bits of a general purpose register.
_NARROW_TRANSFERS = frozenset({I_MOV32rr, I_MOV32mr, I_MOV32rm, I_XCHG32rr})


def _spill_slot(operation: Operation, spec: MIOperandSpec) -> StackObject | None:
    """The allocator slot a memory operand addresses, if it is nothing else."""
    assert spec.name is not None
    properties = getattr(operation.properties, spec.name)
    address = properties.address
    if (
        address is None
        or address.relocation is not RelocationType.STACK_ADDRESS
        or address.offset != 0
        or properties.base != -1
        or properties.index != -1
    ):
        return None
    slot = address.symbol_or_stackaddress
    if not isinstance(slot, StackObject) or slot.incoming_offset is not None:
        # An argument's incoming slot is nothing the allocator stores to: a
        # load from it recreates the argument.
        return None
    return slot


def classify_transfer(operation: Operation) -> Transfer | None:
    """What an instruction the allocator inserted does with values, for
    regalloc/check.py: the copies, swaps, spills and reloads made above,
    also in the VEX forms use_vex_moves() gives them."""
    op = operation.name
    bits = 32 if op in _NARROW_TRANSFERS else None
    if op in _COPIES:
        assert isinstance(op, MIOperationName)
        src = cast(ReadRegister, op.OP_src)
        dst = cast(WriteRegister, op.RES_dst)
        return Move(((src.operand_index, dst.result_index),), bits)
    if op in (I_XCHG32rr, I_XCHG64rr):
        assert isinstance(op, MIOperationName)
        src1 = cast(ReadRegister, op.OP_src1)
        src2 = cast(ReadRegister, op.OP_src2)
        dst1 = cast(WriteRegister, op.RES_dst1)
        dst2 = cast(WriteRegister, op.RES_dst2)
        # dst1 receives what src2 held, dst2 what src1 held.
        return Move(
            (
                (src1.operand_index, dst2.result_index),
                (src2.operand_index, dst1.result_index),
            ),
            bits,
        )
    if op in _SLOT_STORES:
        assert isinstance(op, MIOperationName)
        slot = _spill_slot(operation, op.OP_dst)
        if slot is not None:
            return SlotStore(slot, cast(ReadRegister, op.OP_src).operand_index, bits)
    if op in (I_MOV32mi, I_MOV64mi32):
        assert isinstance(op, MIOperationName)
        slot = _spill_slot(operation, op.OP_dst)
        constant = immediate_number(
            cast(ImmediateSourceProperties, operation.properties).src
        )
        if slot is not None and constant is not None:
            narrow = op is I_MOV32mi
            mask = _MASK32 if narrow else _MASK64
            return SlotConstant(slot, constant & mask, 32 if narrow else None)
    if op in _SLOT_LOADS:
        assert isinstance(op, MIOperationName)
        slot = _spill_slot(operation, op.OP_src)
        if slot is not None:
            return SlotLoad(slot, cast(WriteRegister, op.RES_dst).result_index, bits)
    return None


# The bits of a general purpose register that a subregister reaches up to.
_SUBREGISTER_BITS = {
    X86SubReg.sub_8bit: 8,
    X86SubReg.sub_8bit_hi: 16,
    X86SubReg.sub_16bit: 16,
    X86SubReg.sub_32bit: 32,
}


def value_bits(value: Value) -> int | None:
    """How many low bits of its register `value` is, for regalloc/check.py;
    None for all of them."""
    constraint = value.type
    if isinstance(constraint, (RegisterClassResult, FixedRegisterResult)):
        index = constraint.subregister_index
        return None if index is None else _SUBREGISTER_BITS.get(index)
    return None


# The operand index of the CRC a 64-bit `crc32` continues, by form.
_CRC32_64: dict[object, int] = {
    name: cast(ReadRegister, name.OP_src1).operand_index
    for name in (I_CRC32r64r8, I_CRC32r64m8, I_CRC32r64r64, I_CRC32r64m64)
}


def operand_bits(operation: Operation, index: int) -> int | None:
    """How many low bits of its register operand `index` of `operation`
    reads, for regalloc/check.py; None for all of them. The base and index
    of a 32-bit `lea` are whole registers, but the low 32 bits of the sum
    are all it keeps, and they depend on the low 32 bits of each alone.
    The 64-bit `crc32` reads only the low 32 bits of the CRC it continues."""
    if operation.name is I_LEA64_32r:
        return 32
    crc = _CRC32_64.get(operation.name)
    if crc is not None:
        return 32 if index == crc else None
    constraint = operand_constraints(operation)[index]
    if (
        isinstance(constraint, (RegisterClassOperand, FixedRegisterOperand))
        and constraint.subregister_index is not None
        and not (
            isinstance(constraint, RegisterClassOperand) and constraint.outer_class
        )
    ):
        return _SUBREGISTER_BITS.get(constraint.subregister_index)
    return None


def recreated_constants(operation: Operation) -> tuple[OperationName, ...]:
    """The flag-clobbering constants a `mov $imm` the allocator inserted may
    stand in for, for regalloc/check.py; see rematerialize(). And the zero
    or all-ones pseudo an AVX-512 one stands in for, which allocation's
    rematerialization became in xmm16 to xmm31 (x86/evex.py)."""
    vex = EVEX_CONSTANT_ORIGINS.get(operation.name)
    if vex is not None:
        return (vex,)
    if operation.name is not I_MOV32ri:
        return ()
    src = cast(MOV32riProperties, operation.properties).src
    return tuple(
        name for name, value in _FLAG_CLOBBERING_CONSTANTS.items() if value == src
    )


def commutable_operands(operation: Operation) -> tuple[tuple[int, int], ...]:
    """The operands allocation may swap, for regalloc/check.py."""
    return tuple((info.index0, info.index1) for info in can_commute(operation))


def _fold_mappings() -> dict[
    tuple[MIOperationName, MIOperationName], list[tuple[str, dict[str, str]]]
]:
    """Checker mappings for direct folds and equivalent FMA encodings.

    Each register/memory pair names the original folded operand and the
    original name of each remaining input, including commutation before
    folding. These maps do not expand the allocator's RELOAD_FOLDS policy.
    """
    mappings: dict[
        tuple[MIOperationName, MIOperationName], list[tuple[str, dict[str, str]]]
    ] = {}
    for (register, folded), (memory, renames) in RELOAD_FOLDS.items():
        mappings.setdefault((register, memory), []).append((folded, renames))
    # Allocation can retie an FMA and/or exchange its factors before folding
    # a reload. The snapshot still names the original opcode and operands.
    # Group the generated supported unmasked forms by family, element type
    # and vector width. In the encoding's three digits, the first two inputs
    # multiply and the last is
    # the addend/subtrahend. Both factor orders preserve that expression.
    families: dict[
        tuple[str, str, str, bool], list[tuple[MIOperationName, str, str]]
    ] = {}
    for op, (family, order, element, width, form, intrinsic) in FMA_ENCODINGS.items():
        families.setdefault((family, element, width, intrinsic), []).append(
            (op, order, form)
        )
    for (_family, _element, _width, intrinsic), forms in families.items():
        for register, old_order, old_form in forms:
            if old_form != "r":
                continue
            for memory, new_order, new_form in forms:
                if new_form != "m":
                    continue
                variants = []
                for factors in (old_order[:2], old_order[:2][::-1]):
                    renames = {
                        f"src{new}": f"src{old}"
                        for new, old in zip(
                            new_order, factors + old_order[2], strict=True
                        )
                    }
                    # Intrinsic scalar forms also copy src1's upper lanes.
                    if intrinsic and renames["src1"] != "src1":
                        continue
                    folded = renames.pop("src3")
                    variants.append((folded, renames))
                mappings[register, memory] = variants
    return mappings


_FOLD_MAPPINGS = _fold_mappings()


def replacement_operands(
    original: OperationName, operation: Operation
) -> list[tuple[OperandSource, ...]]:
    """Where a memory form fold_reload() made reads the operands of the
    register form `original`, for regalloc/check.py."""
    memory = operation.name
    assert isinstance(original, MIOperationName)
    assert isinstance(memory, MIOperationName)
    if original is memory and isinstance(operation.properties, InlineAsmProperties):
        mapping: list[OperandSource] = list(range(len(operation.operands)))
        for item in operation.properties.asm.entries:
            if item.address is not None and item.index >= 0:
                constant = item.address.address
                assert constant is not None and isinstance(
                    constant.symbol_or_stackaddress, StackObject
                )
                mapping[item.index] = SlotRead(
                    constant.symbol_or_stackaddress, item.bits
                )
        return [tuple(mapping)]
    address = next(
        (spec for spec in memory.operands_results if isinstance(spec, AddressOperand)),
        None,
    )
    if address is None:
        return []
    slot = _spill_slot(operation, address)
    read: SlotRead | ConstantRead
    if slot is not None:
        read = SlotRead(slot, address.size or None)
    else:
        key = _constant_key(operation, address)
        if key is None:
            return []
        # fold_constant() folds only a read of exactly the pool entry.
        read = ConstantRead(key)
    if _LEA_ADDITIONS.get(original) is memory:
        # The LEA's two registers, either of them from the slot (_fold_lea()).
        kept = next(
            spec.operand_index
            for spec in memory.operands_results
            if isinstance(spec, ReadRegister)
        )
        return [(read, kept), (kept, read)]
    if _SELF_TEST_FOLDS.get(original) is memory:
        if getattr(operation.properties, "src2", None) != 0:
            return []
        # Both original TEST operands read the one spilled value; CMP's
        # immediate zero is part of this target-certified replacement.
        return [(read, read)]
    count = (
        max(
            (
                spec.operand_index
                for spec in original.operands_results
                if isinstance(spec, (ReadRegister, ReadState))
            ),
            default=-1,
        )
        + 1
    )
    result: list[tuple[OperandSource, ...]] = []
    for folded, renames in _FOLD_MAPPINGS.get((original, memory), ()):
        reads = {
            renames.get(spec.name, spec.name): spec.operand_index
            for spec in memory.operands_results
            if isinstance(spec, ReadRegister) and spec.name is not None
        }
        implicit_reads = {
            spec.constraint: spec.operand_index
            for spec in memory.operands_results
            if isinstance(spec, ReadRegister) and spec.name is None
        }
        mapping: list[OperandSource] = [None] * count
        # Operands beyond the declared ones, in the same order.
        extra = len(operation.operands) - _declared_operands(memory)
        mapping += [_declared_operands(memory) + i for i in range(extra)]
        for spec in original.operands_results:
            if isinstance(spec, ReadRegister) and spec.name is None:
                # Some generated FMA forms keep an explicit MXCSR input.
                # It is not one of the three arithmetic inputs and must
                # survive a fold unchanged, like other implicit registers.
                mapping[spec.operand_index] = implicit_reads.get(spec.constraint)
            elif isinstance(spec, ReadRegister):
                mapping[spec.operand_index] = (
                    read if spec.name == folded else reads.get(spec.name)
                )
        result.append(tuple(mapping))
        if original in COMPARISONS and can_invert_ccode_uses(
            operation.results[cast(WriteRegister, memory.RES_EFLAGS).result_index]
        ):
            first, second = _COMMUTATE_CMP.index0, _COMMUTATE_CMP.index1
            mapping[first], mapping[second] = mapping[second], mapping[first]
            result.append(tuple(mapping))
        elif original in NATURALLY_COMMUTATIVE:
            # The allocator swaps a tied operand to fold it (_fold_reload()).
            first = _NATURAL_COMMUTATION.index0
            second = _NATURAL_COMMUTATION.index1
            mapping[first], mapping[second] = mapping[second], mapping[first]
            result.append(tuple(mapping))
    return result
