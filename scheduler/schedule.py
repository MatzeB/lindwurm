"""
Instruction scheduling: order the operations within each block.

`schedule_function()` requires placed MIR and leaves every block in an order
that respects its operands, with the terminator last and unscheduled
operations first. The order aims at low register pressure (libfirm's normal
scheduler, with an extra rule for loop-carried block arguments; see
doc/scheduling.md). Afterwards no unspillable register such as EFLAGS is
clobbered while live; where reordering cannot achieve that, the target's hooks
recompute the value (scheduler/flag_repair_design.md). Sets `SCHEDULED`.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from copy import copy
from dataclasses import dataclass, field
from operator import attrgetter
from typing import Never

from analysis.register_pressure import PressureBank
from graph.dfs import postorder
from ir.ir import (
    INVALID_BLOCK,
    KEEP,
    TERMINATOR,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operand,
    Operation,
    OperationName,
    OpOperand,
    Value,
    value_block,
)
from ir.mutate import invalidate_operation
from ir.verify import describe_operation
from mir.analyses import dominators
from mir.definition_order import sort_into_definition_order
from mir.mifunction import SCHEDULED, MIFunction, get_value_name
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    CloneProperties,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    add_mi_operand,
    clobbered_register_units,
    clone_scalar_properties,
    operand_constraints,
)
from mir.mistate import STATE_JOIN, AntiDependencyType, StateType, type_state
from mir.registers import Register
from mir.traits import UNSCHEDULED
from passes.analysis import AnalysisManager
from scheduler.adjacency import NeighbourKey, ShouldScheduleAdjacent
from scheduler.pressure import schedule_adjacent

type PrepareRematerialization = Callable[[Value], Value | None]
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
    raise Exception(f"{get_value_name(block)}: block with edges has no terminator")


def _use_operation(use: Operand) -> Operation:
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
    positions: dict[Operation, int],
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
                result.append(positions[_use_operation(use)])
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
    positions: dict[Operation, int],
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
    positions: dict[Operation, int],
) -> bool:
    """Move an operation leftward when all of its inputs remain available."""
    operation = operations[index]
    if operation.has_trait(TERMINATOR):
        return False
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value.owner, Operation):
            continue
        definition = value.owner
        if definition.block is operation.block:
            definition_index = positions[definition]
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
    seen_orders: set[tuple[Operation, ...]] = set()
    while True:
        order = tuple(operations)
        if order in seen_orders:
            break
        seen_orders.add(order)

        moved = False
        positions = {operation: index for index, operation in enumerate(operations)}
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
    positions = {operation: index for index, operation in enumerate(operations)}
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
                        f"{get_value_name(block)}: "
                        f"{describe_operation(operations[between])} clobbers "
                        f"{sorted(r.name for r in clobbered)} between "
                        f"{describe_operation(operation)} and "
                        f"{describe_operation(operations[use_index])}"
                    )


def _is_clonable_definition(result: Value, registers: frozenset[Register]) -> bool:
    """Conservatively recognize computations that can be repeated for flags,
    if the target can copy their properties (_definition_properties()).

    Ordinary outputs may still be live on the original. Flag inputs would
    require recursively repairing the copy, which this pass does not support.
    """
    operation = result.owner
    return (
        isinstance(operation, Operation)
        and _is_repeatable_link(operation)
        and not any(
            _is_unspillable_result(operand.value.type, registers)
            for operand in operation.operands
        )
        and all(
            output is result or not _is_unspillable_result(output.type, registers)
            for output in operation.results
        )
    )


def _is_repeatable_link(operation: Operation) -> bool:
    """Whether `operation` can be repeated where the flags it reads, if any,
    are still there: it has no effect and takes no part in the state chain.
    Whether its properties can be copied is for the target's CloneProperties
    to say, which is asked when the copy is made."""
    if any(operation.has_trait(trait) for trait in (TERMINATOR, KEEP, MI_CLOBBERS)):
        return False
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value, Value) or value.type is type_state:
            return False
    return all(output.type is not type_state for output in operation.results)


def _definition_properties(
    result: Value, registers: frozenset[Register], clone_properties: CloneProperties
) -> MIOperationProperties | None:
    """The properties for one copy of the operation that defines `result`, or
    None if it cannot be repeated."""
    operation = result.owner
    if not _is_clonable_definition(result, registers):
        return None
    assert isinstance(operation, Operation)
    return clone_properties(operation)


def _link_properties(
    links: list[Operation], clone_properties: CloneProperties
) -> list[MIOperationProperties] | None:
    """The properties for one copy of each of `links`, or None if the target
    declines one of them."""
    copies: list[MIOperationProperties] = []
    for link in links:
        properties = clone_properties(link)
        if properties is None:
            return None
        copies.append(properties)
    return copies


def _insert_before(before: Operation, insert: Operation) -> None:
    """Place `insert` directly in front of `before`, in the same block."""
    block = before.block
    assert block is not INVALID_BLOCK
    insert.block = block
    block.operations.insert(block.operations.index(before), insert)


def _clone_before(
    operation: Operation, properties: MIOperationProperties, before: Operation
) -> Operation:
    """A copy of `operation`, reading the same values, placed before `before`.
    It takes over `properties`, a target's copy of the original's made for it."""
    properties.operand_constraints = []
    clone = Operation(name=operation.name, block=INVALID_BLOCK, properties=properties)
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


def _dominance_query(am: AnalysisManager[MIFunction]) -> Dominates:
    tree = am.get_analysis(dominators)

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
        if isinstance(value.owner, Operation):
            definition = value.owner
            if definition.block is block:
                if block.operations.index(definition) >= index:
                    return False
                continue
        if not dominates(value_block(value), block):
            return False
    return True


def _restore_flags(
    uses: list[OpOperand],
    block: Block,
    after: Operation | None,
    registers: frozenset[Register],
    prepare: PrepareRematerialization | None,
    recompute: RecomputeUnspillable | None,
    clone_properties: CloneProperties,
    dominates: Dominates,
    cleanup: dict[Operation, Value],
) -> None:
    result = uses[0].value
    assert isinstance(result.owner, Operation)
    boundary = describe_operation(after) if after is not None else "block entry"

    def fail(reason: str) -> Never:
        raise Exception(
            f"{get_value_name(block)}: cannot restore "
            f"{describe_operation(result.owner)} for "
            f"{describe_operation(uses[0].owner)} after {boundary}: {reason}"
        )

    if after is not None and after.has_trait(TERMINATOR):
        fail("clobber at terminator")

    def try_move() -> bool:
        operation = result.owner
        assert isinstance(operation, Operation)
        if operation.block is not block or after is None:
            return False
        # Moving a carry-consuming producer across a flag write is unsafe.
        if operation.has_trait(TERMINATOR) or any(
            isinstance(operand.value, Value)
            and _is_unspillable_result(operand.value.type, registers)
            for operand in operation.operands
        ):
            return False
        positions = {op: index for index, op in enumerate(block.operations)}
        index, after_index = positions[operation], positions[after]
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
                    and _definition_properties(replacement, registers, clone_properties)
                    is not None
                    and _inputs_available(cheaper, block, index, dominates)
                ):
                    for use in uses:
                        use.set(replacement)
                    cleanup[original] = result
                    cleanup[cheaper] = replacement
                    return
                # A result-based TEST may be unavailable where repeating the
                # original operands would work. Discard the proposal and try
                # the normal preparation/cloning path.
                invalidate_operation(cheaper)
    properties = _definition_properties(result, registers, clone_properties)
    if properties is None:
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
        properties = _definition_properties(result, registers, clone_properties)
        if properties is None:
            fail("rematerialization hook returned a nonrepeatable producer")
        if try_move():
            return

    index = 0 if after is None else block.operations.index(after) + 1
    assert isinstance(result.owner, Operation)
    if not _inputs_available(result.owner, block, index, dominates):
        fail("producer operands do not dominate the restoration point")
    clone = _clone_before(result.owner, properties, block.operations[index])
    clone_result = clone.results[result.number]
    cleanup[result.owner] = result
    cleanup[clone] = clone_result
    for use in uses:
        use.set(clone_result)


def _repair_unspillable_registers(
    block: Block,
    registers: frozenset[Register],
    prepare: PrepareRematerialization | None,
    recompute: RecomputeUnspillable | None,
    clone_properties: CloneProperties,
    dominates: Dominates,
    cleanup: dict[Operation, Value],
    deferred: list[tuple[Block, list[OpOperand]]] | None = None,
) -> None:
    """Repair a suffix once, restoring flags at each conflicting boundary.

    Insertions happen behind the reverse cursor and have no flag inputs. A
    target normalization may replace an earlier producer, so recover the
    predecessor from the current operation's identity after every mutation.

    Uses that reach the block's start with a producer in the block's only
    predecessor go to `deferred`, where given, instead of being restored:
    `_restore_or_keep_across_edges()` decides about them once every block's
    own lifetimes are repaired.
    """
    # By name: the repairs of one register change what the next one sees.
    for register in sorted(registers, key=attrgetter("name")):
        pending: list[OpOperand] = []
        index = len(block.operations) - 1
        while index >= 0:
            operation = block.operations[index]
            if pending:
                value = pending[0].value
                assert isinstance(value.owner, Operation)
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
                        clone_properties,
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
                if not isinstance(value.owner, Operation):
                    raise Exception(
                        f"{get_value_name(block)}: block argument uses "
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
                        clone_properties,
                        dominates,
                        cleanup,
                    )
                    pending = []
                pending.extend(inputs)
            index = block.operations.index(operation) - 1
        if pending:
            if deferred is not None and _from_only_predecessor(pending[0].value, block):
                deferred.append((block, pending))
            else:
                _restore_flags(
                    pending,
                    block,
                    None,
                    registers,
                    prepare,
                    recompute,
                    clone_properties,
                    dominates,
                    cleanup,
                )


def _from_only_predecessor(value: Value, block: Block) -> bool:
    """Whether `value` is defined in the source of `block`'s only edge, which
    is another block."""
    if len(block.ins) != 1 or not isinstance(value.owner, Operation):
        return False
    source = block.ins[0].source
    return source is not block and value.owner.block is source


def _survives_edge(value: Value, block: Block, registers: frozenset[Register]) -> bool:
    """Whether the unspillable `value` may stay live into `block` (doc/
    scheduling.md, "Flags across an edge"): defined in the source of the
    block's only edge, with nothing after it there and nothing in `block`
    before its last use there that writes or clobbers the register."""
    if not _from_only_predecessor(value, block):
        return False
    producer = value.owner
    assert isinstance(producer, Operation) and isinstance(
        value.type, FixedRegisterResult
    )
    units = value.type.register.register_units
    source = producer.block
    after = source.operations[source.operations.index(producer) + 1 :]
    uses = [
        index
        for index, operation in enumerate(block.operations)
        if any(operand.value is value for operand in operation.operands)
    ]
    if not uses or any(not isinstance(use, OpOperand) for use in value.uses):
        return False
    before = block.operations[: max(uses)]
    return not any(
        _writes_units(operation, units, registers) for operation in after + before
    )


def _writes_units(
    operation: Operation, units: int, registers: frozenset[Register]
) -> bool:
    if clobbered_register_units(operation) & units:
        return True
    return any(
        _is_unspillable_result(result.type, registers)
        and isinstance(result.type, FixedRegisterResult)
        and result.type.register.register_units & units
        for result in operation.results
    )


def _restore_or_keep_across_edges(
    deferred: list[tuple[Block, list[OpOperand]]],
    registers: frozenset[Register],
    prepare: PrepareRematerialization | None,
    recompute: RecomputeUnspillable | None,
    clone_properties: CloneProperties,
    dominates: Dominates,
    cleanup: dict[Operation, Value],
) -> None:
    """Keep each deferred group reading flags from the predecessor where they
    survive the edge, and restore them at the block's start where not."""
    for block, pending in deferred:
        if not _survives_edge(pending[0].value, block, registers):
            _restore_flags(
                pending,
                block,
                None,
                registers,
                prepare,
                recompute,
                clone_properties,
                dominates,
                cleanup,
            )


def _cleanup_rematerializations(
    cleanup: dict[Operation, Value], registers: frozenset[Register]
) -> None:
    changed = True
    while changed:
        changed = False
        for result in list(cleanup.values()):
            operation = result.owner
            assert isinstance(operation, Operation)
            if not any(
                output.uses for output in operation.results
            ) and _is_clonable_definition(result, registers):
                del cleanup[operation]
                invalidate_operation(operation)
                changed = True


def _check_cross_block_unspillable_register_use(
    block: Block, registers: frozenset[Register], across_edges: bool = False
) -> None:
    """Reject cross-block unspillable-register lifetimes, but for those that
    survive a single edge where `across_edges` allows them
    (`_survives_edge()`)."""
    for argument in block.arguments:
        if _is_unspillable_result(argument.type, registers):
            raise Exception(
                f"{get_value_name(block)}: block argument {argument.number} "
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
                if use_block is not block and not (
                    across_edges and _survives_edge(op_result, use_block, registers)
                ):
                    raise Exception(
                        f"{get_value_name(block)}: "
                        f"{describe_operation(operation)} defines "
                        f"{result_type.register.name} in an unspillable "
                        f"register, but it is used by "
                        f"{describe_operation(_use_operation(use))} in "
                        f"{get_value_name(use_block)}"
                    )


def check_unspillable_register_lifetimes(
    function: MIFunction, registers: frozenset[Register], across_edges: bool = False
) -> None:
    """Raise unless no write of an unspillable register falls into a live
    range of one of its values, and no value lives into another block but
    as `across_edges` allows."""
    for block in function.blocks:
        _check_cross_block_unspillable_register_use(block, registers, across_edges)
        _check_unspillable_register_ranges(block, registers)


def _holds_register(value: Value, registers: frozenset[Register]) -> bool:
    """Whether `value` occupies an allocatable register while it lives."""
    value_type = value.type
    if isinstance(value_type, (StateType, AntiDependencyType)):
        return False
    return not _is_unspillable_result(value_type, registers)


def _operand_values(operation: Operation) -> list[Value]:
    """What `operation` reads. The terminator also reads what its block passes
    along its edges: those values have to exist when it branches."""
    values: list[Value] = []
    for operand in operation.operands:
        if isinstance(operand.value, Value):
            values.append(operand.value)
    if operation.has_trait(TERMINATOR):
        for edge in operation.block.outs:
            for edge_operand in edge.operands:
                if isinstance(edge_operand.value, Value):
                    values.append(edge_operand.value)
    return values


def _local_definitions(operation: Operation) -> list[Operation]:
    """The operations of the same block whose results `operation` reads."""
    result: list[Operation] = []
    for value in _operand_values(operation):
        if (
            isinstance(value.owner, Operation)
            and value.owner.block is operation.block
            and value.owner is not operation
            and value.owner not in result
        ):
            result.append(value.owner)
    return result


def _register_need(
    operation: Operation,
    definitions: list[Operation],
    need: dict[Operation, int],
    registers: frozenset[Register],
) -> int:
    """Registers `operation` needs to be computed with its local operands, by
    Sethi-Ullman: evaluating the operands in descending order of their needs,
    the i-th one is computed while i earlier results wait. Operands from other
    blocks are already there and count one each. Shared operands make this an
    estimate: a DAG is not a tree."""
    costs: list[int] = []
    seen: list[Value] = []
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value, Value) or not _holds_register(value, registers):
            continue
        if any(value is other for other in seen):
            continue
        seen.append(value)
        if isinstance(value.owner, Operation) and value.owner in definitions:
            costs.append(need[value.owner])
        else:
            costs.append(1)
    costs.sort(reverse=True)
    result = max((cost + index for index, cost in enumerate(costs)), default=0)
    if any(_holds_register(result, registers) for result in operation.results):
        return max(result, 1)
    return result


def _depends_on(
    operation: Operation,
    definition: Operation,
    before: dict[Operation, list[Operation]],
) -> bool:
    """Whether `operation` has to come after `definition` already."""
    seen: set[Operation] = set()
    stack = [operation]
    while stack:
        current = stack.pop()
        if current is definition:
            return True
        if current in seen:
            continue
        seen.add(current)
        stack.extend(before[current])
    return False


def _reached(
    operation: Operation, before: dict[Operation, list[Operation]]
) -> set[Operation]:
    """The operations `operation` has to come after already."""
    seen: set[Operation] = set()
    stack = list(before[operation])
    while stack:
        current = stack.pop()
        if current not in seen:
            seen.add(current)
            stack.extend(before[current])
    return seen


def _readers(value: Value, index: dict[Operation, int]) -> list[Operation]:
    """The operations of the block `index` numbers that read `value`, by
    their place in it: the order of a use list is that in which the uses
    were made, which says nothing and which a dump does not keep."""
    readers = {
        use.owner
        for use in value.uses
        if isinstance(use, OpOperand) and use.owner in index
    }
    return sorted(readers, key=index.__getitem__)


def _reads_first(
    reader: Operation,
    definition: Operation,
    before: dict[Operation, list[Operation]],
) -> bool:
    """Whether _add_loop_carried_order() may put `reader` of an old value in
    front of `definition` of the new one."""
    return not (
        reader is definition
        or reader.has_trait(TERMINATOR)
        or reader in before[definition]
        or _depends_on(reader, definition, before)
    )


def _waiting_values(
    reader: Operation,
    block: Block,
    before: dict[Operation, list[Operation]],
    registers: frozenset[Register],
) -> list[Value]:
    """The register values that computing `reader` and what it needs first
    leaves for operations of `block`, or its edges, that come later."""
    inside = _reached(reader, before)
    inside.add(reader)
    waiting: list[Value] = []
    for operation in inside:
        if operation is reader:
            continue
        for result in operation.results:
            if _holds_register(result, registers) and any(
                isinstance(use, BlockEdgeOperand)
                or (
                    isinstance(use, OpOperand)
                    and use.owner.block is block
                    and use.owner not in inside
                )
                for use in result.uses
            ):
                waiting.append(result)
    return waiting


@dataclass(slots=True)
class _ReachedReaders:
    """Which readers of an old value _add_loop_carried_order() leaves where
    the walk puts them (`carried_readers_unreached`): those of a register
    value that its next value depends on already and that, put first, would
    compute more values for later readers than a register bank holds.
    `reached` caches _reached() per definition; readers added later only
    make it miss a skip."""

    block: Block
    before: dict[Operation, list[Operation]]
    registers: frozenset[Register]
    banks: tuple[PressureBank, ...]
    reached: dict[Operation, set[Operation]] = field(default_factory=dict)

    def skip(self, old: Value, reader: Operation, definition: Operation) -> bool:
        if not self.banks or isinstance(old.type, (StateType, AntiDependencyType)):
            return False
        if definition not in self.reached:
            self.reached[definition] = _reached(definition, self.before)
        if reader not in self.reached[definition]:
            return False
        return self.over_budget(reader)

    def over_budget(self, reader: Operation) -> bool:
        waiting = _waiting_values(reader, self.block, self.before, self.registers)
        return any(
            sum(1 for value in waiting if bank.domain(value.type)) > len(bank.registers)
            for bank in self.banks
        )


def _tied_input(operation: Operation) -> Value | None:
    """The value `operation`'s result overwrites in place: the operand its
    first tied result is tied to, or None."""
    for operand, constraint in zip(
        operation.operands, operand_constraints(operation), strict=False
    ):
        if (
            isinstance(constraint, RegisterClassOperand)
            and constraint.tied_to is not None
        ):
            return operand.value
    return None


def _order_intermediate(
    definition: Operation,
    argument: Value,
    index: dict[Operation, int],
    readers: _ReachedReaders,
) -> None:
    """Let a link from a carried argument die at its next definition.

    An input defined directly from the old argument can have taken over
    its register. Let its other readers go first so the next value can
    take it back. Unlike ties, nothing requires this reuse. Stop after
    one link and leave already ordered readers at their normal priority.
    """
    if not _holds_register(argument, readers.registers):
        return
    before = readers.before
    for operand in definition.operands:
        value = operand.value
        link = value.owner
        if not (
            isinstance(link, Operation)
            and link.block is readers.block
            and _holds_register(value, readers.registers)
            and any(op.value is argument for op in link.operands)
        ):
            continue
        for reader in _readers(value, index):
            if (
                _reads_first(reader, definition, before)
                and not _depends_on(definition, reader, before)
                and not readers.over_budget(reader)
            ):
                before[definition].insert(0, reader)


def _add_tied_chain_order(
    block: Block,
    definition: Operation,
    argument: Value,
    before: dict[Operation, list[Operation]],
    index: dict[Operation, int],
    reached_readers: _ReachedReaders | None,
) -> None:
    """Read each value on the tied chain of a carried value before the link
    that overwrites it.

    The next value of `argument` comes out of a chain of two-address
    operations, each overwriting the result of the one before: CRC's
    `crc = (crc << 8) ^ table[(crc >> 24) ^ byte]` unrolled is such a chain
    of `shl`s and `xor`s. Where another operation reads a link's input too,
    the `shr` of the table index, and comes after the link, the input lives
    on past it, the allocator copies it for the link, and the chain moves to
    another register; the back edge then needs a copy. So like the readers
    of `argument` itself, the other readers of each value on the chain that
    overwrite it as well go before the link that overwrites it. The walk
    follows tied operands from the edge value back to `argument`, at most
    64 links."""
    link = definition
    for _ in range(64):
        value = _tied_input(link)
        if value is None or value is argument:
            return
        for reader in _readers(value, index):
            # Only a reader that overwrites the value too competes with the
            # link for its register; others, an `lea` of it, say, are left
            # to the walk.
            if _tied_input(reader) is not value:
                continue
            if (
                reader is not link
                and _reads_first(reader, link, before)
                and not (
                    reached_readers is not None
                    and reached_readers.skip(value, reader, link)
                )
            ):
                before[link].insert(0, reader)
        owner = value.owner
        if not isinstance(owner, Operation) or owner.block is not block:
            return
        link = owner


def _add_loop_carried_order(
    block: Block,
    before: dict[Operation, list[Operation]],
    index: dict[Operation, int],
    reached_readers: _ReachedReaders | None = None,
    defer_carried_loads: frozenset[OperationName] = frozenset(),
    intermediate_readers: _ReachedReaders | None = None,
) -> None:
    """Read the old value of a block argument before computing its next one.

    A block passes the new value of argument `a` along an edge back to the
    block of `a`, typically the next value of a loop counter. If the new value
    is computed while operations of this block still read `a`, both are live
    at once, need two registers, and the edge needs a copy. So the readers go
    first, unless one of them depends on the new value. This is the ordering
    LLVM's machine scheduler adds with its CopyConstrain mutation.

    Critical edge splitting leaves the operands of a split edge on the edge
    out of its new block, so the edges of a successor that only this block
    reaches count as well.

    With `reached_readers`, some readers that the new value depends on
    already are left alone: they come first anyway, and put first in the
    list the walk would compute them, and all they read, before the operands
    that need the most registers (doc/scheduling.md, "Loop-carried values").
    """
    promoted: list[tuple[BlockEdge, Operation, Operation]] = []
    edges = list(block.outs)
    for edge in block.outs:
        if len(edge.dest.ins) == 1 and edge.dest is not block:
            edges.extend(edge.dest.outs)
    for edge in edges:
        arguments = edge.dest.arguments
        for edge_operand in edge.operands:
            value = edge_operand.value
            if not isinstance(value.owner, Operation) or value.owner.block is not block:
                continue
            definition = value.owner
            argument = arguments[edge_operand.number]
            for reader in _readers(argument, index):
                if _reads_first(reader, definition, before) and not (
                    reached_readers is not None
                    and reached_readers.skip(argument, reader, definition)
                ):
                    before[definition].insert(0, reader)
                    if (
                        edge.dest is block
                        and argument.type is type_state
                        and reader.name in defer_carried_loads
                    ):
                        promoted.append((edge, definition, reader))
            if intermediate_readers is not None:
                _order_intermediate(definition, argument, index, intermediate_readers)
            _add_tied_chain_order(
                block, definition, argument, before, index, reached_readers
            )

    # A loop update can reach its header through intermediate joins instead
    # of a direct backedge. Follow only edge transfers, not computations: they
    # preserve the affinity between the update and the original argument.
    for definition in block.operations:
        arguments = {
            operand.value
            for operand in definition.operands
            if operand.value.owner is block
        }
        if not arguments:
            continue
        work = list(definition.results)
        seen = set(work)
        while work and len(seen) <= 64:
            value = work.pop()
            for use in value.uses:
                if not isinstance(use, BlockEdgeOperand):
                    continue
                argument = use.owner.dest.arguments[use.number]
                if argument in arguments:
                    for reader in _readers(argument, index):
                        if _reads_first(reader, definition, before) and not (
                            reached_readers is not None
                            and reached_readers.skip(argument, reader, definition)
                        ):
                            before[definition].insert(0, reader)
                if argument not in seen:
                    work.append(argument)
                    seen.add(argument)

    # A load through the old index already has to precede its update.
    # Let its data users schedule it instead of pulling all such loads
    # ahead of the work computing the next state. Only undo preferences
    # inserted above, never a dependency from the original operands.
    for edge, state, load in promoted:
        for operand in load.operands:
            index_value = operand.value
            if index_value.owner is not block or index_value.type is type_state:
                continue
            update = edge.operands[index_value.number].value.owner
            if (
                isinstance(update, Operation)
                and update.block is block
                and update is not state
                and load in before[update]
            ):
                before[state].remove(load)
                break


def _flag_input(
    operation: Operation, block: Block, registers: frozenset[Register]
) -> Operation | None:
    """The operation of `block` whose unspillable result `operation` reads."""
    for operand in operation.operands:
        owner = operand.value.owner
        if (
            isinstance(owner, Operation)
            and owner.block is block
            and _is_unspillable_result(operand.value.type, registers)
        ):
            return owner
    return None


def _split_flag_chains(
    block: Block, registers: frozenset[Register], clone_properties: CloneProperties
) -> None:
    """Give every chain of flags (_add_flag_chain_order()) links of its own.
    Two chains that start alike share their first links once CSE has run, as
    the sums of `x` with two wide constants that agree in their low limbs. The
    links behind a shared one each read its flags and overwrite them, so no
    order keeps both chains together: all but the first of these links get a
    copy of the links in front of them, as far as those can be repeated. A
    link whose own flags nothing reads starts no chain, and the repair gives
    it the flags again."""
    for producer in tuple(block.operations):
        for result in tuple(producer.results):
            if not _is_unspillable_result(result.type, registers):
                continue
            links = [
                use
                for use in result.uses
                if isinstance(use, OpOperand)
                and use.owner.block is block
                and any(
                    output.uses and _is_unspillable_result(output.type, registers)
                    for output in use.owner.results
                )
            ]
            if len(links) < 2:
                continue
            shared = [producer]
            while (link := _flag_input(shared[-1], block, registers)) is not None:
                shared.append(link)
            if not all(_is_repeatable_link(link) for link in shared):
                continue
            positions = {
                operation: index for index, operation in enumerate(block.operations)
            }
            links.sort(key=lambda use: positions[use.owner])
            for use in links[1:]:
                copies = _link_properties(shared, clone_properties)
                if copies is None:
                    break
                reader = use
                for link, properties in zip(shared, copies, strict=True):
                    clone = _clone_before(link, properties, reader.owner)
                    reader.set(clone.results[reader.value.number])
                    reader = next(
                        (
                            operand
                            for operand in clone.operands
                            if _is_unspillable_result(operand.value.type, registers)
                        ),
                        reader,
                    )


def _add_flag_chain_order(
    block: Block,
    before: dict[Operation, list[Operation]],
    registers: frozenset[Register],
) -> None:
    """Keep a chain of flags together where a link reads them and defines
    them again, as x86's `adc` does: such a link cannot be repeated
    (_is_clonable_definition()), so nothing that clobbers the flags may come
    between the links. The walk puts a flag producer right before its reader
    when it reaches the producer through that reader, but a reader of
    another result of a link, such as a limb of a sum that a later chain
    adds to, reaches it first and starts the chain early. Such a reader
    waits for the whole chain instead, and first, so that the walk reaches
    the chain from its end."""
    readers: dict[Operation, list[Operation]] = {}
    carrying: list[Operation] = []
    for operation in block.operations:
        producer = _flag_input(operation, block, registers)
        if producer is None:
            continue
        readers.setdefault(producer, []).append(operation)
        if any(_is_unspillable_result(r.type, registers) for r in operation.results):
            carrying.append(operation)
    chained: set[Operation] = set()
    for link in carrying:
        if link in chained:
            continue
        head = link
        while (producer := _flag_input(head, block, registers)) is not None:
            head = producer
        members: list[Operation] = []
        work = [head]
        while work:
            member = work.pop()
            if member not in chained:
                chained.add(member)
                members.append(member)
                work.extend(readers.get(member, ()))
        ends = [member for member in members if member not in readers]
        for member in members:
            for result in member.results:
                # Readers of the flags are the chain; those of every other
                # result, such as the state of a link that reads memory,
                # wait for its end.
                if _is_unspillable_result(result.type, registers):
                    continue
                for use in result.uses:
                    if not isinstance(use, OpOperand):
                        continue
                    reader = use.owner
                    if (
                        reader.block is not block
                        or reader in members
                        or reader.has_trait(TERMINATOR)
                    ):
                        continue
                    for end in ends:
                        if end not in before[reader] and not _depends_on(
                            end, reader, before
                        ):
                            before[reader].insert(0, end)


# Bounds of _sharing_operands(): equally demanding operands compared, and
# operations a walk visits, so that a wide or deep block stays linear.
_SHARING_GROUP = 8
_SHARING_WALK = 32


def _sharing_operands(
    local: list[Operation],
    need: dict[Operation, int],
    definitions: dict[Operation, list[Operation]],
) -> set[Operation]:
    """Of an operation's equally demanding operands, those that read a value
    another of them still computes with, and share nothing deeper with it.
    Computed last, such an operand is that value's last reader and may
    overwrite its register; computed first, it keeps the value live beside
    its own result. An operand whose other inputs lead to what the sibling
    computes too keeps its place: delayed, it would hold those values live
    across the sibling. So does one the sibling itself depends on: it comes
    first anyway, and delaying it would only let a third operand's chain
    run ahead of it. Each walk is bounded."""
    groups: dict[int, list[Operation]] = {}
    for definition in local:
        groups.setdefault(need[definition], []).append(definition)
    delayed: set[Operation] = set()
    for group in groups.values():
        if not 2 <= len(group) <= _SHARING_GROUP:
            continue
        reached = {
            definition: _walk(definitions[definition], definitions)
            for definition in group
        }
        for definition in group:
            inputs = definitions[definition]
            for other in group:
                if other is definition or other in inputs:
                    continue
                walked = reached[other]
                if definition in walked:
                    continue
                rest = [value for value in inputs if value not in walked]
                if len(rest) == len(inputs):
                    continue
                if not any(value in walked for value in _walk(rest, definitions)):
                    delayed.add(definition)
                    break
    return delayed


def _walk(
    start: list[Operation],
    definitions: dict[Operation, list[Operation]],
) -> set[Operation]:
    """`start` and the operations it depends on, the _SHARING_WALK nearest
    breadth first."""
    seen: set[Operation] = set()
    queue = list(start)
    position = 0
    while position < len(queue) and position < _SHARING_WALK:
        current = queue[position]
        position += 1
        if current not in seen:
            seen.add(current)
            queue.extend(definitions[current])
    return seen


def _schedule_dependencies(
    block: Block,
    registers: frozenset[Register],
    pressure_banks: tuple[PressureBank, ...] = (),
    carried_readers_unreached: bool = True,
    carried_intermediates: bool = False,
    defer_carried_loads: frozenset[OperationName] = frozenset(),
) -> None:
    """Order the operations of `block` the way libfirm's "normal" scheduler
    (beschednormal.c) does; doc/scheduling.md explains it. Given banks,
    readers of carried values follow _ReachedReaders."""
    operations = block.operations
    if not operations:
        return
    if any(edge.operands for edge in block.outs):
        _terminator(block)  # which reads the edge operands; raises without one
    index = {operation: position for position, operation in enumerate(operations)}
    definitions = {operation: _local_definitions(operation) for operation in operations}

    need: dict[Operation, int] = {}
    for operation in postorder(operations, successors=lambda op: definitions[op]):
        local = definitions[operation]
        need[operation] = _register_need(operation, local, need, registers)

    before: dict[Operation, list[Operation]] = {}
    for operation, local in definitions.items():
        tie_order = index
        # A call orders its argument registers by its operand order instead.
        delayed: set[Operation] = set()
        if not operation.has_trait(IS_CALL):
            delayed = _sharing_operands(local, need, definitions)
        else:
            tie_order = {
                definition: len(operation.operands) + index[definition]
                for definition in local
            }
            for operand, constraint in zip(
                operation.operands, operand_constraints(operation), strict=True
            ):
                definition = operand.value.owner
                if (
                    isinstance(constraint, FixedRegisterOperand)
                    and isinstance(definition, Operation)
                    and definition in local
                ):
                    tie_order[definition] = min(tie_order[definition], operand.number)
        # The most demanding operand first, of two equally demanding ones the
        # one that does not read what the other still computes with, and a
        # flag producer right in front of its reader, so that nothing
        # clobbers the flags in between.
        unspillable = {
            operand.value.owner
            for operand in operation.operands
            if not _holds_register(operand.value, registers)
            and not isinstance(operand.value.type, (StateType, AntiDependencyType))
        }
        before[operation] = sorted(
            local,
            key=lambda definition,
            unspillable=unspillable,
            tie_order=tie_order,
            delayed=delayed: (
                definition in unspillable,
                -need[definition],
                definition in delayed,
                tie_order[definition],
            ),
        )
    readers = (
        _ReachedReaders(block, before, registers, pressure_banks)
        if pressure_banks and (carried_readers_unreached or carried_intermediates)
        else None
    )
    _add_loop_carried_order(
        block,
        before,
        index,
        readers if carried_readers_unreached else None,
        defer_carried_loads,
        readers if carried_intermediates else None,
    )
    if registers:
        _add_flag_chain_order(block, before, registers)

    used = {definition for local in before.values() for definition in local}
    roots = [operation for operation in operations if operation not in used]
    # Visit the terminator before unread state joins. Such a join emits
    # nothing, but walking it first can pull an entire chain of stores
    # ahead of the computations that consume their inputs.
    order = sorted(
        roots,
        key=lambda operation: (
            operation.name is STATE_JOIN and not operation.results[0].uses,
            operation.has_trait(TERMINATOR),
            any(_holds_register(result, registers) for result in operation.results),
            index[operation],
        ),
    )
    schedule = postorder(order + operations, successors=lambda op: before[op])
    # Store unscheduled operations at the front of the instruction list.
    # Stable sorting preserves their dependencies.
    schedule.sort(key=lambda operation: not operation.name.has_trait(UNSCHEDULED))
    _fix_terminator(schedule)
    block.operations = schedule


def schedule_function(
    function: MIFunction,
    unspillable_registers: frozenset[Register] = frozenset(),
    recompute_unspillable: RecomputeUnspillable | None = None,
    *,
    am: AnalysisManager[MIFunction] | None = None,
    prepare_rematerialization: PrepareRematerialization | None = None,
    across_edges: bool = False,
    single_registers: frozenset[Register] = frozenset(),
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None,
    pressure_banks: tuple[PressureBank, ...] = (),
    carried_readers_unreached: bool = True,
    carried_intermediates: bool = False,
    defer_carried_loads: frozenset[OperationName] = frozenset(),
    clone_properties: CloneProperties = clone_scalar_properties,
    neighbour_key: NeighbourKey | None = None,
) -> None:
    """`single_registers` are registers the allocator does not assign, such as
    the stack pointer, whose values may pass between blocks but, like those of
    an unspillable register, must not be live at the same time: every read of
    one comes before the next definition.

    `across_edges` lets an unspillable value stay live into the block whose
    only predecessor defines it, where nothing writes the register between
    the definition and the last read (doc/scheduling.md, "Flags across an
    edge"); elsewhere the repair restores it at the block's start.

    `carried_readers_unreached` leaves a reader of a carried value that its
    next value depends on already where the walk puts it, where putting it
    first would leave more values waiting than a bank of `pressure_banks`
    holds (_add_loop_carried_order()).

    `carried_intermediates` orders independent readers of one intermediate
    value on the way from a loop argument to its update, within the same
    pressure budget.

    `defer_carried_loads` lets a load already ordered before its index
    update follow its data users instead of promoting it for state too.

    `clone_properties` copies the properties of a flag definition that is
    repeated; one it returns None for is not repeated.

    `neighbour_key` asks for pairs of operations without an edge between
    them to become neighbours, within the budget of `pressure_banks`
    (`schedule_adjacent()`).

    Ties between operations go by their place in the definition order of
    the function (mir/definition_order.py), which the lists are put into first:
    where a pass left an operation in its block says nothing, and a dump
    does not keep it."""
    sort_into_definition_order(function.blocks)
    for block in function.blocks:
        if unspillable_registers:
            _split_flag_chains(block, unspillable_registers, clone_properties)
        _schedule_dependencies(
            block,
            unspillable_registers,
            pressure_banks,
            carried_readers_unreached,
            carried_intermediates,
            defer_carried_loads,
        )
        _fix_unspillable_register_ranges(block, unspillable_registers)
        _fix_unspillable_register_ranges(block, single_registers)
        _check_unspillable_register_ranges(block, single_registers)
    if unspillable_registers and function.blocks:
        dominates = _dominance_query(am or AnalysisManager(function))
        cleanup: dict[Operation, Value] = {}
        deferred: list[tuple[Block, list[OpOperand]]] | None = (
            [] if across_edges else None
        )
        for block in function.blocks:
            _repair_unspillable_registers(
                block,
                unspillable_registers,
                prepare_rematerialization,
                recompute_unspillable,
                clone_properties,
                dominates,
                cleanup,
                deferred,
            )
        if deferred:
            _restore_or_keep_across_edges(
                deferred,
                unspillable_registers,
                prepare_rematerialization,
                recompute_unspillable,
                clone_properties,
                dominates,
                cleanup,
            )
        _cleanup_rematerializations(cleanup, unspillable_registers)
        check_unspillable_register_lifetimes(
            function, unspillable_registers, across_edges
        )

    function.add_property(SCHEDULED)
    if should_schedule_adjacent is not None or neighbour_key is not None:
        schedule_adjacent(
            function,
            pressure_banks,
            unspillable_registers | single_registers,
            should_schedule_adjacent,
            neighbour_key=neighbour_key,
        )
