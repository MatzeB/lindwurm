"""Narrow values to the register classes of the operands that read them.

`constrain_operand_classes()` runs before allocation. An operand may ask for
a smaller class than the value it reads was defined in: x86's high-byte
registers need RAX, RBX, RCX or RDX, and the registers around them none
that takes a REX prefix. The allocator only keeps a value in its own class
(doc/x86_isel.md, "High-byte registers"), so each such value either gets
the operand's class as its own, as LLVM's `constrainRegClass()` does, or a
copy in that class right in front of the reader where narrowing would leave
it too few registers, or where its definition decides its register.

Requires `operand_constraints()` on every operation; the copy hook must
insert its copy in front of the operation it is given.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Operation, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.register import RegisterClass, RegisterUnits

type MakeCopy = Callable[[Operation, Value], Value]
type CopyRegisterClass = Callable[[Value], RegisterClass | None]


def subclass_of(narrow: RegisterClass, wide: RegisterClass) -> bool:
    """Whether every register of `narrow` is one of `wide`."""
    return all(register in wide for register in narrow)


def fits_class(value: Value, register_class: RegisterClass) -> bool:
    """Whether every register `value` may get is one of `register_class`."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register in register_class
    if isinstance(constraint, RegisterClassResult):
        return subclass_of(constraint.register_class, register_class)
    return True


def _can_narrow(
    function: MIFunction,
    value: Value,
    register_class: RegisterClass,
    unallocatable_units: RegisterUnits,
    min_registers: int,
) -> bool:
    constraint = value.type
    if not isinstance(constraint, RegisterClassResult):
        return False
    if value.owner is function.blocks[0]:
        return False
    if not subclass_of(register_class, constraint.register_class):
        return False
    allocatable = sum(
        1
        for register in register_class
        if not register.register_units & unallocatable_units
    )
    return allocatable >= min_registers


def _narrow(value: Value, register_class: RegisterClass) -> None:
    old = value.type
    assert isinstance(old, RegisterClassResult)
    new = RegisterClassResult(register_class=register_class, tied_to=old.tied_to)
    new.subregister_index = old.subregister_index
    value.type = new


def constrain_operand_classes(
    function: MIFunction,
    make_copy: MakeCopy,
    copy_register_class: CopyRegisterClass,
    unallocatable_units: RegisterUnits,
    min_registers: int,
) -> None:
    """Give every value read by an operand of a smaller register class that
    class, or the operand a copy of it in that class.

    Only operand classes within the class a value is copied in
    (`copy_register_class`) count: a smaller class of the same registers,
    not another view of them, such as the XMM register inside a YMM one.
    Narrowing needs the class to keep `min_registers` allocatable registers
    (LLVM's MinRCSize, 4). A fixed register outside the class, and an entry
    argument, take the copy.
    """
    for block in function.blocks:
        for operation in list(block.operations):
            constraints = operand_constraints(operation)
            for operand, constraint in zip(
                operation.operands, constraints, strict=True
            ):
                if not isinstance(constraint, RegisterClassOperand):
                    continue
                value = operand.value
                register_class = constraint.register_class
                if is_arbitrary(value) or fits_class(value, register_class):
                    continue
                home = copy_register_class(value)
                if home is None or not subclass_of(register_class, home):
                    continue
                if _can_narrow(
                    function, value, register_class, unallocatable_units, min_registers
                ):
                    _narrow(value, register_class)
                    continue
                copy = make_copy(operation, value)
                copy_type = copy.type
                assert isinstance(copy_type, RegisterClassResult)
                copy_type.register_class = register_class
                operand.set(copy)
