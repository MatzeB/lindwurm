"""Block-owned jump tables mapping table positions to outgoing successor slots.

A table has identity but no parent or destination block references. MIR block
properties own it; address operands refer to that same object. Targets may
subclass MIJumpTable with encoding metadata, retaining identity semantics.
Numbering is local to printing and emission, never stored in references.

Critical-edge splitting and forwarding preserve outgoing slots. Reordering
successors requires remap_jump_table_edges; moving a dispatch to a new block
requires transferring its table. Collect users when needed rather than keeping
an incremental use list in properties that instruction rewrites can replace.
"""

from __future__ import annotations

from collections.abc import Iterable, Iterator, Sequence
from dataclasses import dataclass
from typing import TYPE_CHECKING, Protocol, runtime_checkable

from ir.ir import Block, Operation, Trait
from mir.protocols import implements

from .mifunction import MIBlockProperties
from .mioperation import MIOperationName

if TYPE_CHECKING:
    from .mifunction import MIFunction


# A generic terminator whose index dispatches through the block-owned table.
JUMP_TABLE_DISPATCH = Trait("jump_table_dispatch")


@dataclass(slots=True, eq=False)
class MIJumpTable:
    entries: tuple[int, ...]


@runtime_checkable
class ReferencesJumpTables(Protocol):
    def jump_table_references(self) -> Iterable[MIJumpTable]: ...


def jump_table_users(function: MIFunction) -> dict[MIJumpTable, list[Operation]]:
    """A fresh use map, including references to tables without an owner."""
    users: dict[MIJumpTable, list[Operation]] = {}
    for block in function.blocks:
        for operation in block.operations:
            name = operation.name
            if not isinstance(name, MIOperationName):
                continue
            referenced: dict[MIJumpTable, None] = {}
            for spec in name.operands_results:
                value = (
                    getattr(operation.properties, spec.name, None)
                    if spec.name
                    else None
                )
                if implements(value, ReferencesJumpTables):
                    referenced.update(dict.fromkeys(value.jump_table_references()))
            for table in referenced:
                users.setdefault(table, []).append(operation)
    return users


def block_jump_table(block: Block) -> MIJumpTable | None:
    properties = block.properties
    return properties.jump_table if isinstance(properties, MIBlockProperties) else None


def set_block_jump_table(block: Block, table: MIJumpTable | None) -> None:
    """Attach or detach a table; moving a dispatch must transfer its table too."""
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.jump_table = table


def jump_tables(function: MIFunction) -> Iterator[tuple[Block, MIJumpTable]]:
    """Enumerate ownership from the CFG; there is no separate table registry."""
    for block in function.blocks:
        if (table := block_jump_table(block)) is not None:
            yield block, table


def remap_jump_table_edges(block: Block, mapping: Sequence[int | None]) -> None:
    """Remap successor slots atomically; referenced edges may not be discarded."""
    table = block_jump_table(block)
    if table is None:
        return
    entries: list[int] = []
    for old in table.entries:
        new = mapping[old]
        assert new is not None and new >= 0, "cannot remove a jump-table target"
        entries.append(new)
    table.entries = tuple(entries)
