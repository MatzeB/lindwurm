"""Narrow values to the register classes of the operands that read them.

`constrain_operand_classes()` runs before allocation. An operand may ask for
a smaller class than the value it reads was defined in: x86's high-byte
registers need RAX, RBX, RCX or RDX, and the registers around them none
that takes a REX prefix. The allocator only keeps a value in its own class
(doc/x86_isel.md, "High-byte registers"), so each such value either gets
the operand's class as its own, as LLVM's `constrainRegClass()` does, or a
copy in that class right in front of the reader where narrowing would leave
it too few registers, where its definition decides its register, where it
lives beyond its block, or where the class's registers would all hold
narrowed values at some point of its life.

Requires `operand_constraints()` on every operation and a scheduled
function; the copy hook must insert its copy in front of the operation it is
given.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.registers import RegisterClass, RegisterUnits

type MakeCopy = Callable[[Operation, Value, RegisterClass | None], Value]
type CopyRegisterClass = Callable[[Value], RegisterClass | None]
# Positions in a block are twice an operation's index, a copy taking the odd
# position in front of its reader; ranges of them are half-open.
type Positions = dict[Operation, int]
type Ranges = list[tuple[int, int, RegisterClass]]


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


def _allocatable(
    register_class: RegisterClass, unallocatable_units: RegisterUnits
) -> int:
    return sum(
        1
        for register in register_class
        if not register.register_units & unallocatable_units
    )


def _local_range(
    value: Value, block: Block, positions: Positions, block_end: int
) -> tuple[int, int] | None:
    """Where `value` lives in `block`, or None if it lives beyond it."""
    owner = value.owner
    if owner is block:
        start = -1
    elif isinstance(owner, Operation) and owner.block is block:
        start = positions[owner]
    else:
        return None
    end = start + 1
    for use in value.uses:
        if isinstance(use, OpOperand) and use.owner.block is block:
            end = max(end, positions[use.owner])
        elif isinstance(use, BlockEdgeOperand) and use.owner.source is block:
            end = max(end, block_end)
        else:
            return None
    return start, end


def _most_live(
    ranges: Ranges, live: tuple[int, int], register_class: RegisterClass
) -> int:
    """The most of `ranges` in registers of `register_class` that are live at
    once at some position of `live`."""
    start, end = live
    within = [
        (other_start, other_end)
        for other_start, other_end, other_class in ranges
        if other_start < end
        and start < other_end
        and subclass_of(other_class, register_class)
    ]
    most = 0
    for position, _ in within:
        position = max(position, start)
        count = sum(
            1
            for other_start, other_end in within
            if other_start <= position < other_end
        )
        most = max(most, count)
    return most


def _can_narrow(
    function: MIFunction,
    value: Value,
    register_class: RegisterClass,
    allocatable: int,
    min_registers: int,
) -> bool:
    constraint = value.type
    if not isinstance(constraint, RegisterClassResult):
        return False
    if value.owner is function.blocks[0]:
        return False
    if not subclass_of(register_class, constraint.register_class):
        return False
    return allocatable >= min_registers


def _narrow(value: Value, register_class: RegisterClass) -> None:
    old = value.type
    assert isinstance(old, RegisterClassResult)
    new = RegisterClassResult(
        register_class=register_class,
        tied_to=old.tied_to,
        early_clobber=old.early_clobber,
    )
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
    argument, take the copy. So does a value that lives beyond its block, or
    one during whose life, in the block's order, values narrowed to the
    class or to a class within it, and copies, already fill all of its
    allocatable registers at some point: a narrowed value keeps the class
    for its whole life, which the allocator cannot split, while a copy
    holds it for one instruction.
    """
    for block in function.blocks:
        operations = list(block.operations)
        positions: Positions = {
            operation: 2 * index for index, operation in enumerate(operations)
        }
        block_end = 2 * len(operations)
        ranges: Ranges = []
        for operation in operations:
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
                allocatable = _allocatable(register_class, unallocatable_units)
                if _can_narrow(
                    function, value, register_class, allocatable, min_registers
                ):
                    live = _local_range(value, block, positions, block_end)
                    if (
                        live is not None
                        and _most_live(ranges, live, register_class) < allocatable
                    ):
                        _narrow(value, register_class)
                        ranges.append((*live, register_class))
                        continue
                copy = make_copy(operation, value, register_class)
                copy_type = copy.type
                assert isinstance(copy_type, RegisterClassResult)
                assert copy_type.register_class is register_class
                operand.set(copy)
                position = positions[operation]
                copy_operation = copy.owner
                assert isinstance(copy_operation, Operation)
                positions[copy_operation] = position - 1
                ranges.append((position - 1, position, register_class))
