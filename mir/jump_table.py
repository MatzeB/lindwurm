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
from typing import TYPE_CHECKING, Protocol, cast, runtime_checkable

from ir.ir import Block, Operation, OperationName, Trait

from .lookup import LookupTable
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


def _refers_to_tables(cls: type) -> bool:
    return issubclass(cls, ReferencesJumpTables)


def _field_names(name: OperationName) -> tuple[str, ...]:
    specs = name.operands_results if isinstance(name, MIOperationName) else ()
    return tuple(spec.name for spec in specs if spec.name)


# Whether the values of a type refer to jump tables, and the property fields
# that an opcode's specs name.
_REFERENCES = LookupTable(_refers_to_tables)
_FIELDS = LookupTable(_field_names)


def jump_table_users(function: MIFunction) -> dict[MIJumpTable, list[Operation]]:
    """A fresh use map, including references to tables without an owner."""
    users: dict[MIJumpTable, list[Operation]] = {}
    for block in function.blocks:
        for operation in block.operations:
            referenced: dict[MIJumpTable, None] = {}
            for field in _FIELDS[operation.name]:
                value = getattr(operation.properties, field, None)
                if _REFERENCES[type(value)]:
                    tables = cast(ReferencesJumpTables, value).jump_table_references()
                    referenced.update(dict.fromkeys(tables))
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
