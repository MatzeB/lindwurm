from __future__ import annotations

from collections.abc import Callable, Iterable
from copy import copy
from dataclasses import fields
from enum import Enum
from typing import Never

from graph.dfs import postorder
from graph.dominance import compute_dominator_tree
from ir.ir import (
    KEEP,
    TERMINATOR,
    Block,
    BlockArgument,
    BlockEdgeOperand,
    IROperand,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation
from ir.verify import describe_block, describe_operation
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterResult,
    MIOperationProperties,
    add_mi_operand,
    clobbered_register_units,
    operand_constraints,
)
from mir.mistate import type_state
from mir.traits import UNSCHEDULED
from target.registers import Register

type PrepareRematerialization = Callable[[OpResult], OpResult | None]
"""Normalize a flag producer in place and return its equivalent, repeatable
result. Redirect all old results' uses. Returning None must leave IR unchanged.
The replacement must preserve state ordering and have no unspillable inputs.
"""

type Dominates = Callable[[Block, Block], bool]

type RecomputeUnspillable = Callable[[Operation, Operation], Operation | None]
"""Insert a cheaper, repeatable flag computation before the second operation.
Its results correspond to the original's unspillable results in order. Return
None without mutation if unsupported. Ordinary inputs must remain available.
"""


def _terminator(block: Block) -> Operation:
    """The terminator of `block`, which need not be in last place yet."""
    for operation in reversed(block.operations):
        if operation.has_trait(TERMINATOR):
            return operation
    raise Exception(f"{describe_block(block)}: block with edges has no terminator")


def _use_operation(use: IROperand) -> Operation:
    if isinstance(use, BlockEdgeOperand):
        return _terminator(use.owner.source)
    assert isinstance(use, OpOperand)
    return use.owner


def users_in_same_block(operation: Operation) -> list[Operation]:
    result: list[Operation] = []
    block = operation.block
    for op_result in operation.results:
        for use in op_result.uses:
            owner = _use_operation(use)
            if owner is operation or owner.block is not block:
                continue
            result.append(owner)
    return result


def block_rpo(roots: Iterable[Operation]) -> list[Operation]:
    result = postorder(roots, successors=users_in_same_block)
    result.reverse()
    return result


def _fix_terminator(operations: list[Operation]) -> None:
    assert operations
    if operations[-1].has_trait(TERMINATOR):
        return
    # Live-through values may have no local dependency on the terminator.
    # Move it last without disturbing the topological order of other operations:
    # swapping would move the last instruction ahead of its inputs.
    for index, operation in enumerate(operations):
        if operation.has_trait(TERMINATOR):
            operations.append(operations.pop(index))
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
            if _use_operation(use).block is block:
                result.append(positions[id(_use_operation(use))])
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


def _is_clonable_definition(result: OpResult, registers: frozenset[Register]) -> bool:
    """Conservatively recognize computations that can be repeated for flags.

    Ordinary outputs may still be live on the original. Flag inputs would
    require recursively repairing the copy, which this pass does not support.
    Only scalar properties are supported: copying richer target properties
    needs an explicit policy, not a shallow copy of nested mutable objects.
    """
    operation = result.owner
    if any(operation.has_trait(trait) for trait in (TERMINATOR, KEEP, MI_CLOBBERS)):
        return False
    properties = operation.properties
    if not isinstance(properties, MIOperationProperties):
        return False
    if any(
        field.name != "operand_constraints"
        and not isinstance(
            getattr(properties, field.name), (int, str, bool, Enum, type(None))
        )
        for field in fields(properties)
    ):
        return False
    for operand in operation.operands:
        value = operand.value
        if (
            not isinstance(value, Value)
            or value.type is type_state
            or _is_unspillable_result(value.type, registers)
        ):
            return False
    return all(
        output.type is not type_state
        and (output is result or not _is_unspillable_result(output.type, registers))
        for output in operation.results
    )


def _insert_before(before: Operation, insert: Operation) -> None:
    """Place `insert` directly in front of `before`, in the same block."""
    block = before.block
    assert block is not None
    insert.block = block
    block.operations.insert(block.operations.index(before), insert)


def _clone_before(operation: Operation, before: Operation) -> Operation:
    """A copy of `operation`, reading the same values, placed before `before`."""
    properties = copy(operation.properties)
    assert isinstance(properties, MIOperationProperties)
    properties.operand_constraints = []
    clone = Operation(name=operation.name, block=None, properties=properties)
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=True
    ):
        assert constraint is not None
        value = operand.value
        assert isinstance(value, Value)  # _is_clonable_definition() checked
        add_mi_operand(clone, copy(constraint), value)
    for result in operation.results:
        clone.add_result(copy(result.type))
    _insert_before(before, clone)
    return clone


def _dominance_query(function: MIFunction) -> Dominates:
    tree = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )

    def dominates(definition: Block, destination: Block) -> bool:
        if definition is destination:
            return True
        return (
            tree.is_reachable(definition)
            and tree.is_reachable(destination)
            and tree.dominates(definition, destination)
        )

    return dominates


def _inputs_available(
    operation: Operation, block: Block, index: int, dominates: Dominates
) -> bool:
    for operand in operation.operands:
        value = operand.value
        if isinstance(value, OpResult):
            definition = value.owner
            if definition.block is block:
                if block.operations.index(definition) >= index:
                    return False
                continue
            definition_block = definition.block
        elif isinstance(value, BlockArgument):
            definition_block = value.owner
        else:
            return False
        if not dominates(definition_block, block):
            return False
    return True


def _restore_flags(
    uses: list[OpOperand],
    block: Block,
    after: Operation | None,
    registers: frozenset[Register],
    prepare: PrepareRematerialization | None,
    recompute: RecomputeUnspillable | None,
    dominates: Dominates,
    cleanup: dict[int, OpResult],
) -> None:
    result = uses[0].value
    assert isinstance(result, OpResult)
    boundary = describe_operation(after) if after is not None else "block entry"

    def fail(reason: str) -> Never:
        raise Exception(
            f"{describe_block(block)}: cannot restore "
            f"{describe_operation(result.owner)} for "
            f"{describe_operation(uses[0].owner)} after {boundary}: {reason}"
        )

    if after is not None and after.has_trait(TERMINATOR):
        fail("clobber at terminator")

    def try_move() -> bool:
        operation = result.owner
        if operation.block is not block or after is None:
            return False
        # Moving a carry-consuming producer across a flag write is unsafe.
        if operation.has_trait(TERMINATOR) or any(
            isinstance(operand.value, Value)
            and _is_unspillable_result(operand.value.type, registers)
            for operand in operation.operands
        ):
            return False
        positions = {id(op): index for index, op in enumerate(block.operations)}
        index, after_index = positions[id(operation)], positions[id(after)]
        if index >= after_index:
            return False
        return _move_after(
            block, block.operations, index, after_index, positions, registers
        )

    if try_move():
        return
    if recompute is not None:
        index = 0 if after is None else block.operations.index(after) + 1
        original = result.owner
        unspillable = [
            output
            for output in original.results
            if _is_unspillable_result(output.type, registers)
        ]
        # Repairing multiple physical flag families together needs a different
        # contract. For now a replacement may only define the requested one.
        if len(unspillable) == 1:
            cheaper = recompute(original, block.operations[index])
            if cheaper is not None:
                required_type = result.type
                assert isinstance(required_type, FixedRegisterResult)
                replacement = cheaper.results[0]
                replacement_type = replacement.type
                if (
                    isinstance(replacement_type, FixedRegisterResult)
                    and replacement_type.register.register_units
                    & required_type.register.register_units
                    and _is_clonable_definition(replacement, registers)
                    and _inputs_available(cheaper, block, index, dominates)
                ):
                    for use in uses:
                        use.set(replacement)
                    cleanup[id(original)] = result
                    cleanup[id(cheaper)] = replacement
                    return
                # A result-based TEST may be unavailable where repeating the
                # original operands would work. Discard the proposal and try
                # the normal preparation/cloning path.
                invalidate_operation(cheaper)
    if not _is_clonable_definition(result, registers):
        required_type = result.type
        assert isinstance(required_type, FixedRegisterResult)
        replacement = prepare(result) if prepare is not None else None
        if replacement is None:
            fail("clobber requires an unsupported rematerialization")
        result = replacement
        if not isinstance(result.type, FixedRegisterResult) or not (
            result.type.register.register_units & required_type.register.register_units
        ):
            fail("rematerialization hook returned the wrong register family")
        if any(use.value is not result for use in uses):
            fail("rematerialization hook did not redirect existing uses")
        if not _is_clonable_definition(result, registers):
            fail("rematerialization hook returned a nonrepeatable producer")
        if try_move():
            return

    index = 0 if after is None else block.operations.index(after) + 1
    if not _inputs_available(result.owner, block, index, dominates):
        fail("producer operands do not dominate the restoration point")
    clone = _clone_before(result.owner, block.operations[index])
    clone_result = clone.results[result.number]
    cleanup[id(result.owner)] = result
    cleanup[id(clone)] = clone_result
    for use in uses:
        use.set(clone_result)


def _repair_unspillable_registers(
    block: Block,
    registers: frozenset[Register],
    prepare: PrepareRematerialization | None,
    recompute: RecomputeUnspillable | None,
    dominates: Dominates,
    cleanup: dict[int, OpResult],
) -> None:
    """Repair a suffix once, restoring flags at each conflicting boundary.

    Insertions happen behind the reverse cursor and have no flag inputs. A
    target normalization may replace an earlier producer, so recover the
    predecessor from the current operation's identity after every mutation.
    """
    for register in registers:
        pending: list[OpOperand] = []
        index = len(block.operations) - 1
        while index >= 0:
            operation = block.operations[index]
            if pending:
                value = pending[0].value
                assert isinstance(value, OpResult)
                if value.owner is operation:
                    pending = []
                elif clobbered_register_units(operation) & register.register_units:
                    _restore_flags(
                        pending,
                        block,
                        operation,
                        registers,
                        prepare,
                        recompute,
                        dominates,
                        cleanup,
                    )
                    pending = []

            inputs = [
                operand
                for operand in operation.operands
                if isinstance(operand.value, Value)
                and isinstance(operand.value.type, FixedRegisterResult)
                and operand.value.type.register.register_units & register.register_units
            ]
            if inputs:
                value = inputs[0].value
                if not isinstance(value, OpResult):
                    raise Exception(
                        f"{describe_block(block)}: block argument uses "
                        "an unspillable register"
                    )
                if any(operand.value is not value for operand in inputs):
                    raise Exception(
                        f"{describe_operation(operation)}: requires different "
                        f"values of {register.name}"
                    )
                if pending and pending[0].value is not value:
                    _restore_flags(
                        pending,
                        block,
                        operation,
                        registers,
                        prepare,
                        recompute,
                        dominates,
                        cleanup,
                    )
                    pending = []
                pending.extend(inputs)
            index = block.operations.index(operation) - 1
        if pending:
            _restore_flags(
                pending, block, None, registers, prepare, recompute, dominates, cleanup
            )


def _cleanup_rematerializations(
    cleanup: dict[int, OpResult], registers: frozenset[Register]
) -> None:
    changed = True
    while changed:
        changed = False
        for result in list(cleanup.values()):
            operation = result.owner
            if not any(
                output.uses for output in operation.results
            ) and _is_clonable_definition(result, registers):
                del cleanup[id(operation)]
                invalidate_operation(operation)
                changed = True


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
                use_block = _use_operation(use).block
                if use_block is not block:
                    raise Exception(
                        f"{describe_block(block)}: "
                        f"{describe_operation(operation)} defines "
                        f"{result_type.register.name} in an unspillable "
                        f"register, but it is used by "
                        f"{describe_operation(_use_operation(use))} in "
                        f"{describe_block(use_block)}"
                    )


def _schedule_dependencies(block: Block) -> None:
    if block.operations:
        schedule = block_rpo(roots=block.operations)
        # Store unscheduled operations at the front of the instruction list.
        # Stable sorting preserves their dependencies.
        schedule.sort(key=lambda operation: not operation.name.has_trait(UNSCHEDULED))
        _fix_terminator(schedule)
        block.operations = schedule


def schedule_block(
    block: Block,
    unspillable_registers: frozenset[Register],
    recompute_unspillable: RecomputeUnspillable | None = None,
    *,
    prepare_rematerialization: PrepareRematerialization | None = None,
) -> None:
    if unspillable_registers:
        _check_cross_block_unspillable_register_use(block, unspillable_registers)
        for operation in block.operations:
            for operand in operation.operands:
                value = operand.value
                if (
                    isinstance(value, OpResult)
                    and _is_unspillable_result(value.type, unspillable_registers)
                    and value.owner.block is not block
                ):
                    _check_cross_block_unspillable_register_use(
                        value.owner.block, unspillable_registers
                    )
    _schedule_dependencies(block)
    if unspillable_registers:
        _fix_unspillable_register_ranges(block, unspillable_registers)
        cleanup: dict[int, OpResult] = {}
        _repair_unspillable_registers(
            block,
            unspillable_registers,
            prepare_rematerialization,
            recompute_unspillable,
            _dominance_query(block.parent)
            if isinstance(block.parent, MIFunction)
            else lambda definition, destination: definition is destination,
            cleanup,
        )
        _cleanup_rematerializations(cleanup, unspillable_registers)
        _check_unspillable_register_ranges(block, unspillable_registers)


def schedule_function(
    function: MIFunction,
    unspillable_registers: frozenset[Register] = frozenset(),
    recompute_unspillable: RecomputeUnspillable | None = None,
    *,
    prepare_rematerialization: PrepareRematerialization | None = None,
) -> None:
    for block in function.blocks:
        _schedule_dependencies(block)
        _fix_unspillable_register_ranges(block, unspillable_registers)
    if unspillable_registers and function.blocks:
        dominates = _dominance_query(function)
        cleanup: dict[int, OpResult] = {}
        for block in function.blocks:
            _repair_unspillable_registers(
                block,
                unspillable_registers,
                prepare_rematerialization,
                recompute_unspillable,
                dominates,
                cleanup,
            )
        _cleanup_rematerializations(cleanup, unspillable_registers)
        for block in function.blocks:
            _check_cross_block_unspillable_register_use(block, unspillable_registers)
            _check_unspillable_register_ranges(block, unspillable_registers)

    function.add_property(SCHEDULED)
