from __future__ import annotations

from copy import copy
from typing import Protocol, cast

from ir.ir import Block, Operation, OpOperand, OpResult, Value
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    MIOperation,
    MIOperationProperties,
    ReadRegister,
    RegisterClassResult,
    WriteRegister,
)
from mir.mistack import StackObject, frame_setup
from target.mutate import CommutationInfo
from target.registers import RegisterClass

from .encoding import (
    CCODE,
    CCODE_INVERTED,
    ConstantAddress,
    RelocationType,
    ccode_needs_parity,
)
from .gen.instructions import (
    I_JCC_1,
    I_JMP_1,
    I_ADD32rr,
    I_AND32rr,
    I_CMOV32rr,
    I_CMP32rr,
    I_MOV64mr,
    I_MOV64rm,
    I_MOV64rr,
    I_MOVAPSrr,
    I_MOVUPSmr,
    I_MOVUPSrm,
    I_OR32rr,
    I_TEST32rr,
    I_XCHG64rr,
    I_XOR32rr,
)
from .gen.registers import CLS_GR64, CLS_VR128
from .isel import (
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
    new_mi_operation,
)


def invert_ccode(ccode: CCODE) -> CCODE:
    result = CCODE_INVERTED.get(ccode)
    assert result is not None
    return result


def negate_ccode(ccode: CCODE) -> CCODE:
    return CCODE(ccode.value ^ CCODE.NEGATED.value)


class CondProperties(Protocol):
    cond: CCODE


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
        user.properties.cond in CCODE_INVERTED
        and (
            user.name is I_JCC_1
            or not ccode_needs_parity(CCODE_INVERTED[user.properties.cond])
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
        user.properties.cond = invert_ccode(user.properties.cond)


_NATURAL_COMMUTATION = CommutationInfo(
    cast(ReadRegister, I_ADD32rr.OP_src1).operand_index,
    cast(ReadRegister, I_ADD32rr.OP_src2).operand_index,
)

_NATURALLY_COMMUTATIVE = (
    I_ADD32rr,
    I_AND32rr,
    I_OR32rr,
    I_XOR32rr,
    I_TEST32rr,
)

for op in _NATURALLY_COMMUTATIVE:
    assert cast(ReadRegister, op.OP_src1).operand_index == _NATURAL_COMMUTATION.index0
    assert cast(ReadRegister, op.OP_src2).operand_index == _NATURAL_COMMUTATION.index1


class CommutateCMov(CommutationInfo):
    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        properties = cast(CondProperties, operation.properties)
        properties.cond = negate_ccode(properties.cond)


_COMMUTATE_CMOV = CommutateCMov(
    cast(ReadRegister, I_CMOV32rr.OP_src1).operand_index,
    cast(ReadRegister, I_CMOV32rr.OP_src2).operand_index,
)


class CommutateCmp(CommutationInfo):
    def commute(self, operation: Operation) -> None:
        super().commute(operation)
        spec = cast(WriteRegister, I_CMP32rr.RES_EFLAGS)
        result_flags = operation.results[spec.result_index]
        invert_ccode_uses(result_flags)


_COMMUTATE_CMP = CommutateCmp(
    cast(ReadRegister, I_CMP32rr.OP_src1).operand_index,
    cast(ReadRegister, I_CMP32rr.OP_src2).operand_index,
)


def can_commute(operation: Operation) -> CommutationInfo | None:
    op = operation.name
    if op in _NATURALLY_COMMUTATIVE:
        return _NATURAL_COMMUTATION
    if op is I_CMOV32rr:
        return _COMMUTATE_CMOV
    if op is I_CMP32rr:
        return _COMMUTATE_CMP
    # TODO: SubXX without value user, LEA
    return None


def insert_before(before: Operation, insert: Operation) -> None:
    block = before.block
    assert block is not None

    assert insert._block is None
    insert.block = block
    # TODO: this is inefficient! Need linked list instead of array
    # to maintain instructions in block or lazy insertion, ...
    index = block.operations.index(before)
    assert index >= 0
    block.operations.insert(index, insert)


def make_jump(block: Block) -> MIOperation:
    return new_mi_operation(I_JMP_1, block)


def _is_xmm(value: Value) -> bool:
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register in CLS_VR128
    assert isinstance(constraint, RegisterClassResult)
    assert constraint.register_class in (CLS_GR64, CLS_VR128)
    return constraint.register_class is CLS_VR128


def copy_register_class(value: Value) -> RegisterClass | None:
    """GPR/XMM locations supported by make_copy; flags cannot be preserved."""
    constraint = value.type
    if isinstance(constraint, RegisterClassResult):
        return (
            constraint.register_class
            if constraint.register_class in (CLS_GR64, CLS_VR128)
            else None
        )
    if isinstance(constraint, FixedRegisterResult):
        if constraint.register in CLS_GR64:
            return CLS_GR64
        if constraint.register in CLS_VR128:
            return CLS_VR128
    return None


def make_copy(before: MIOperation, value: Value) -> Value:
    op = I_MOVAPSrr if _is_xmm(value) else I_MOV64rr
    properties = MIOperationProperties()
    operation: MIOperation = Operation(name=op, block=None, properties=properties)
    add_reg_op(operation, op.OP_src, value)
    result = add_reg_res(operation, op.RES_dst)

    insert_before(before, operation)

    return result


def swap(before: Operation, first: Value, second: Value) -> tuple[Value, Value] | None:
    """`xchg` of two general purpose registers in front of `before`: `first`
    comes out in the register of `second` and the other way round. None for
    vector registers, which have no swap."""
    if _is_xmm(first) or _is_xmm(second):
        return None
    op = I_XCHG64rr
    operation: MIOperation = Operation(
        name=op, block=None, properties=MIOperationProperties()
    )
    add_reg_op(operation, op.OP_src1, first)
    add_reg_op(operation, op.OP_src2, second)
    # Each result is tied to its operand's register: dst1 holds what was in
    # src2, dst2 what was in src1.
    second_moved = add_reg_res(operation, op.RES_dst1)
    first_moved = add_reg_res(operation, op.RES_dst2)
    insert_before(before, operation)
    return first_moved, second_moved


def rematerialize(before: Operation, value: Value) -> Value:
    """Clone a pure, operand-free instruction immediately before `before`."""
    assert isinstance(value, OpResult)
    defining_operation = value.owner
    assert not defining_operation.operands
    assert defining_operation.results == [value]

    properties = copy(defining_operation.properties)
    assert isinstance(properties, MIOperationProperties)
    properties.operand_constraints = []
    operation = Operation(
        name=defining_operation.name,
        block=None,
        properties=properties,
    )

    value_type = value.type
    assert isinstance(value_type, RegisterClassResult)
    result_type = RegisterClassResult(
        register_class=value_type.register_class,
        tied_to=value_type.tied_to,
    )
    result_type.subregister_index = value_type.subregister_index
    result = operation.add_result(result_type)
    insert_before(before, operation)
    return result


def make_spill_slot(value: Value) -> StackObject:
    """A frame slot able to hold `value`'s register.

    Deciding a value needs a slot and filling it are separate steps: the
    allocator hands out the address as soon as something reloads from it, and
    places the store that fills it once it knows every point that needs it.
    """
    # Preserve the complete modeled register, including XMM upper lanes.
    size = 16 if _is_xmm(value) else 8
    return StackObject(size_bytes=size, alignment=size)


def spill(before: Operation, value: Value, stack_address: StackObject) -> Value:
    """Store `value` to the frame, into the slot `stack_address` names."""
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)
    frame_state = frame_setup(function)

    op = I_MOVUPSmr if _is_xmm(value) else I_MOV64mr
    properties = op.properties_type()
    operation: MIOperation = Operation(name=op, block=None, properties=properties)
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

    insert_before(before, operation)

    return result


def reload(before: Operation, stack_address: StackObject) -> Value:
    """Load a spilled value back out of the frame.

    Instruction order is fixed by the time anything reloads -- scheduling has
    run, and nothing after register allocation reorders -- so the load only
    depends on frame setup, not the state of the store that filled the slot.
    """
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)

    # Allocator spill slots are 8-byte GPRs or 16-byte XMMs, never user allocas.
    op = I_MOVUPSrm if stack_address.size_bytes == 16 else I_MOV64rm
    properties = op.properties_type()
    operation: MIOperation = Operation(name=op, block=None, properties=properties)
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

    insert_before(before, operation)

    return result_value
