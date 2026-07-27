from __future__ import annotations

from collections.abc import Iterable

from graph.postorder import postorder
from ir.ir import TERMINATOR, Block, Operation, OpResult
from ir.verify import describe_block, describe_operation
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import FixedRegisterResult, clobbered_register_units
from target.registers import Register


def users_in_same_block(operation: Operation) -> list[Operation]:
    result: list[Operation] = []
    block = operation.block
    for op_result in operation.results:
        for use in op_result.uses:
            owner = use.owner
            if owner.block is not block:
                continue
            result.append(owner)
    return result


def block_rpo(roots: Iterable[Operation]) -> list[Operation]:
    result = postorder(roots, users_in_same_block)
    result.reverse()
    return result


def _fix_terminator(operations: list[Operation]) -> None:
    assert operations
    if operations[-1].has_trait(TERMINATOR):
        return
    # Search for terminator at wrong position and swap
    for index in range(len(operations)):
        operation = operations[index]
        if operation.has_trait(TERMINATOR):
            operations[index] = operations[-1]
            operations[-1] = operation
            break


def _overlapping_registers(
    register_units: int, registers: frozenset[Register]
) -> set[Register]:
    return {
        register for register in registers if register.register_units & register_units
    }


def _defined_unspillable_registers(
    operation: Operation, registers: frozenset[Register]
) -> set[Register]:
    register_units = 0
    for op_result in operation.results:
        result_type = op_result.type
        if isinstance(result_type, FixedRegisterResult):
            register_units |= result_type.register.register_units
    return _overlapping_registers(register_units, registers)


def _clobbered_unspillable_registers(
    operation: Operation, registers: frozenset[Register]
) -> set[Register]:
    return _overlapping_registers(clobbered_register_units(operation), registers)


def _is_unspillable_result(result_type: object, registers: frozenset[Register]) -> bool:
    return isinstance(result_type, FixedRegisterResult) and bool(
        _overlapping_registers(result_type.register.register_units, registers)
    )


def _use_positions(
    block: Block,
    operation: Operation,
    positions: dict[int, int],
    registers: frozenset[Register],
    *,
    unspillable: bool | None,
) -> list[int]:
    """Positions of selected same-block result uses."""
    result: list[int] = []
    for op_result in operation.results:
        is_unspillable = _is_unspillable_result(op_result.type, registers)
        if unspillable is not None and is_unspillable is not unspillable:
            continue
        for use in op_result.uses:
            if use.owner.block is block:
                result.append(positions[id(use.owner)])
    return result


def _move_before(operations: list[Operation], index: int, before_index: int) -> bool:
    """Move an operation rightward, preserving all non-target result uses."""
    operation = operations[index]
    if operation.has_trait(TERMINATOR):
        return False
    operations.pop(index)
    operations.insert(before_index - 1, operation)
    return True


def _move_after(
    block: Block,
    operations: list[Operation],
    index: int,
    after_index: int,
    positions: dict[int, int],
    registers: frozenset[Register],
) -> bool:
    """Move an operation rightward when no dependency or terminator blocks it."""
    operation = operations[index]
    if operation.has_trait(TERMINATOR):
        return False
    if operations[after_index].has_trait(TERMINATOR):
        return False
    users = _use_positions(block, operation, positions, registers, unspillable=None)
    if any(position <= after_index for position in users):
        return False
    operations.pop(index)
    # `after_index` shifts left by one when removing an earlier operation, so
    # inserting at the old index places the operation immediately after it.
    operations.insert(after_index, operation)
    return True


def _move_earlier(
    operations: list[Operation],
    index: int,
    before_index: int,
    positions: dict[int, int],
) -> bool:
    """Move an operation leftward when all of its inputs remain available."""
    operation = operations[index]
    if operation.has_trait(TERMINATOR):
        return False
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value, OpResult):
            continue
        definition = value.owner
        if definition.block is operation.block:
            definition_index = positions[id(definition)]
            if definition_index >= before_index:
                return False
    operations.pop(index)
    operations.insert(before_index, operation)
    return True


def _fix_unspillable_register_ranges(
    block: Block, registers: frozenset[Register]
) -> None:
    """Move clobbers out of unspillable-register live ranges.

    The scheduler's ordinary dependencies are SSA value dependencies. Physical
    definitions such as EFLAGS also impose an anti-dependency: a later write
    must not happen until every use of the previous value is complete.
    """
    if not registers:
        return
    operations = block.operations
    seen_orders: set[tuple[int, ...]] = set()
    while True:
        order = tuple(id(operation) for operation in operations)
        if order in seen_orders:
            break
        seen_orders.add(order)

        moved = False
        positions = {id(operation): index for index, operation in enumerate(operations)}
        for index, operation in enumerate(operations):
            fixed_registers = _defined_unspillable_registers(operation, registers)
            if not fixed_registers:
                continue
            users = _use_positions(
                block, operation, positions, registers, unspillable=True
            )
            if not users:
                continue
            first_use = min(users)
            last_use = max(users)
            clobber_index = next(
                (
                    between
                    for between in range(index + 1, last_use)
                    if _clobbered_unspillable_registers(operations[between], registers)
                    & fixed_registers
                ),
                None,
            )
            if clobber_index is None:
                continue

            # Prefer placing the defining operation immediately before its
            # first use. This also works when that use is the terminator.
            if clobber_index < first_use:
                other_users = _use_positions(
                    block,
                    operation,
                    positions,
                    registers,
                    unspillable=False,
                )
                if not any(position < first_use for position in other_users):
                    moved = _move_before(operations, index, first_use)
                    if moved:
                        break

            # If another result needs the definition to stay where it is,
            # postpone the clobber until the whole flag lifetime is over.
            moved = _move_after(
                block,
                operations,
                clobber_index,
                last_use,
                positions,
                registers,
            )
            if moved:
                break

            # Two live flag values can also be serialized by consuming the
            # older one before the newer definition, provided that use does not
            # itself depend on anything in between.
            use_index = next(
                (position for position in sorted(users) if position > clobber_index),
                None,
            )
            if use_index is not None:
                moved = _move_earlier(
                    operations,
                    use_index,
                    clobber_index,
                    positions,
                )
                if moved:
                    break
        if not moved:
            break

    _check_unspillable_register_ranges(block, registers)


def _check_unspillable_register_ranges(
    block: Block, registers: frozenset[Register]
) -> None:
    operations = block.operations
    positions = {id(operation): index for index, operation in enumerate(operations)}
    for index, operation in enumerate(operations):
        fixed_registers = _defined_unspillable_registers(operation, registers)
        if not fixed_registers:
            continue
        for use_index in _use_positions(
            block, operation, positions, registers, unspillable=True
        ):
            for between in range(index + 1, use_index):
                clobbered = (
                    _clobbered_unspillable_registers(operations[between], registers)
                    & fixed_registers
                )
                if clobbered:
                    raise Exception(
                        f"{describe_block(block)}: "
                        f"{describe_operation(operations[between])} clobbers "
                        f"{sorted(r.name for r in clobbered)} between "
                        f"{describe_operation(operation)} and "
                        f"{describe_operation(operations[use_index])}"
                    )


def _check_cross_block_unspillable_register_use(
    block: Block, registers: frozenset[Register]
) -> None:
    """Reject cross-block unspillable-register lifetimes for now."""
    for argument in block.arguments:
        if _is_unspillable_result(argument.type, registers):
            raise Exception(
                f"{describe_block(block)}: block argument {argument.index} "
                "uses an unspillable register"
            )

    for operation in block.operations:
        for op_result in operation.results:
            result_type = op_result.type
            if not _is_unspillable_result(result_type, registers):
                continue
            assert isinstance(result_type, FixedRegisterResult)
            for use in op_result.uses:
                use_block = use.owner.block
                if use_block is not block:
                    raise Exception(
                        f"{describe_block(block)}: "
                        f"{describe_operation(operation)} defines "
                        f"{result_type.register.name} in an unspillable "
                        f"register, but it is used by "
                        f"{describe_operation(use.owner)} in "
                        f"{describe_block(use_block)}"
                    )


def schedule_block(block: Block, unspillable_registers: frozenset[Register]) -> None:
    operations = block.operations
    if unspillable_registers:
        _check_cross_block_unspillable_register_use(block, unspillable_registers)
    if not operations:
        return
    schedule = block_rpo(roots=operations)
    _fix_terminator(schedule)
    block.operations = schedule
    if unspillable_registers:
        _fix_unspillable_register_ranges(block, unspillable_registers)


def schedule_function(
    function: MIFunction, unspillable_registers: frozenset[Register] = frozenset()
) -> None:
    for block in function.blocks:
        schedule_block(block, unspillable_registers)

    function.add_property(SCHEDULED)
