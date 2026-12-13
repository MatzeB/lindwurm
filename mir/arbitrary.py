"""`ARBITRARY`, an instance of `freeze(undef)`, and `ARBITRARY_STATE`.

The rules are in doc/arbitrary_and_undef.md. `ARBITRARY` defines bits
nobody chose (NO_CODE, DISTINCT); all its readers see the same bits. Before
instruction selection it stands for LLVM's undef, without a register class.
An instance with at most one reader, in its own block, is uncommitted
(`is_arbitrary()`): never live, without a register, its read takes any
bits. Any other is committed, an ordinary definition with a register, and
stays so once it has one.
`new_arbitrary()` and `copy_arbitrary()` make instances for one read;
`carry_edge_arbitrary()` keeps one uncommitted when its edge is split, and
`localize_unallocated_arbitrary()` gives each read of an instance that
allocation found uncommitted one of its own after a later pass moved it.

`ARBITRARY_STATE` is the shared, unscheduled state value that orders
nothing (`arbitrary_state()`); `is_arbitrary()` holds for it too.
"""

from __future__ import annotations

from copy import copy
from dataclasses import dataclass
from typing import TYPE_CHECKING

from ir.ir import KEEP, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from mir.registers import RegisterClass

from .mioperation import MIOperationProperties, RegisterClassResult, mioperation_name
from .mistate import type_state
from .traits import DISTINCT, NO_CODE, UNSCHEDULED

if TYPE_CHECKING:
    from ir.ir import Block

    from .mifunction import MIFunction


@dataclass(slots=True, unsafe_hash=True)
class ArbitraryProperties(MIOperationProperties):
    register_class: RegisterClass | None = None


ARBITRARY = mioperation_name(
    "arbitrary",
    None,
    ArbitraryProperties,
    (NO_CODE, DISTINCT),
    namespace="generic",
)

ARBITRARY_STATE = mioperation_name(
    "arbitrary_state",
    None,
    MIOperationProperties,
    (KEEP, UNSCHEDULED),
    namespace="generic",
)


def _reader_block(use: object) -> Block | None:
    if isinstance(use, OpOperand):
        return use.owner.block
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source
    return None


def is_uncommitted(value: Value) -> bool:
    """Whether the `ARBITRARY` `value` has at most one reader, in its own
    block, and no register: allocation gives committed instances one, and
    then replaces their readers one by one by reloads."""
    result_type = value.type
    if (
        isinstance(result_type, RegisterClassResult)
        and result_type._register is not None
    ):
        return False
    uses = value.uses
    if not uses:
        return True
    if len(uses) != 1:
        return False
    owner = value.owner
    assert isinstance(owner, Operation)
    return _reader_block(uses[0]) is owner.block


def is_arbitrary(value: Value | None) -> bool:
    """Whether reading `value` needs nothing of it: an uncommitted
    `ARBITRARY`, never live, or `ARBITRARY_STATE`, which orders nothing."""
    if value is None:
        return False
    name = value.owner.name
    if name is ARBITRARY_STATE:
        return True
    return name is ARBITRARY and is_uncommitted(value)


def is_arbitrary_instance(value: Value | None) -> bool:
    """Whether `value` is an `ARBITRARY`, committed or not."""
    return value is not None and value.owner.name is ARBITRARY


def arbitrary_state(function: MIFunction) -> Value:
    """The function's `ARBITRARY_STATE`, made in the start block if it has
    none yet."""
    entry = function.entry()
    for operation in entry.operations:
        if operation.name is ARBITRARY_STATE:
            return operation.results[0]
    operation = Operation(ARBITRARY_STATE, entry, MIOperationProperties())
    entry.operations.insert(0, operation)
    return operation.add_result(type_state)


def new_arbitrary(
    block: Block,
    register_class: RegisterClass,
    before: Operation | None = None,
) -> Value:
    """A fresh `ARBITRARY` of `register_class` in `block`, for one read
    there: in front of `before` where given (in scheduled MIR, the reader),
    else at the block's start."""
    operation = Operation(ARBITRARY, block, ArbitraryProperties(register_class))
    value = operation.add_result(RegisterClassResult(register_class))
    position = 0 if before is None else block.operations.index(before)
    block.operations.insert(position, operation)
    return value


def copy_arbitrary(value: Value, block: Block, before: Operation | None) -> Value:
    """A fresh instance like the `ARBITRARY` `value`, in `block` (in front
    of `before` where given)."""
    owner = value.owner
    assert isinstance(owner, Operation) and owner.name is ARBITRARY
    operation = Operation(ARBITRARY, block, copy(owner.properties))
    result = operation.add_result(copy(value.type))
    position = 0 if before is None else block.operations.index(before)
    block.operations.insert(position, operation)
    return result


def localize_unallocated_arbitrary(function: MIFunction) -> None:
    """After register allocation, give each read of an `ARBITRARY` without a
    register that is not alone in that instance's block a fresh instance of
    its own, in front of the reader.

    Allocation gives a committed instance a register, so one without was
    uncommitted then: its reads take any bits. A later pass that moved such
    a read to another block, as block layout does when it lets a jump-only
    block's predecessors take over its edge, or that copied it, left it
    reading an instance that is no longer uncommitted, but that the
    allocator never gave a register."""
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name is not ARBITRARY or not operation.results:
                continue
            value = operation.results[0]
            result_type = value.type
            if (
                not isinstance(result_type, RegisterClassResult)
                or result_type._register is not None
                or is_uncommitted(value)
            ):
                continue
            for use in list(value.uses):
                reader = _reader_block(use)
                assert reader is not None
                before = (
                    use.owner if isinstance(use, OpOperand) else reader.terminator()
                )
                use.set(copy_arbitrary(value, reader, before))
            invalidate_operation(operation)


def carry_edge_arbitrary(old_source: Block, block: Block) -> None:
    """After the edges out of `block` took over edges out of `old_source`,
    as splitting an edge does, move each `ARBITRARY` that only such an edge
    reads and that stayed in `old_source` into `block`: it stays
    uncommitted."""
    for edge in block.outs:
        for operand in edge.operands:
            value = operand.value
            owner = value.owner
            if (
                owner.name is ARBITRARY
                and isinstance(owner, Operation)
                and owner.block is old_source
                and len(value.uses) == 1
            ):
                old_source.operations.remove(owner)
                owner.block = block
                block.operations.insert(0, owner)
