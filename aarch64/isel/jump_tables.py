"""The address a jump table sends its index to, before the BR of its block
(doc/aarch64_isel.md, "Jump tables").

`JUMP_TABLE_DEST32` and `JUMP_TABLE_DEST64` take the index in a W or X
register and write the destination. Their `table` property names the
table, which the block ending in the BR owns (`block_jump_table()`), so
that the address may leave that block, out of a loop for one; CSE joins
two only for one table. Each entry is a word, the distance of its target
from an anchor at the ADR they emit, as llc's tables are without
compression:

    adrp  dst, table
    add   dst, dst, :lo12:table
    ldrsw scratch, [dst, index, uxtw #2]   (lsl #2 for an X index)
  anchor:
    adr   dst, anchor
    add   dst, dst, scratch

Both results are written before the index is read for the last time.
The pseudo loads the entry, which only the range check before it makes
safe, so it takes and passes the state at the end of its block, as a load
does, and stays below that check: placement and CSE do not move it above
the state it reads.
The anchor makes the table belong to one copy of the operation: copies are
refused (aarch64/merging.py), and emission rejects a second user.
"""

from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field

from ir.ir import Operation
from mir.jump_table import MIJumpTable
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)

from ..gen import registers as r


@dataclass(slots=True, frozen=True)
class JumpTableOperand(MIOperandSpec):
    """The table an operation reads, a property field."""


@dataclass(slots=True, unsafe_hash=True)
class JumpTableReference:
    """A table by identity (`MIJumpTable` compares and hashes by it); None
    only while the MIR parser has not resolved it."""

    table: MIJumpTable | None = None

    def jump_table_references(self) -> Iterable[MIJumpTable]:
        return _references(self.table)


def _references(table: MIJumpTable | None) -> Iterator[MIJumpTable]:
    if table is not None:
        yield table


@dataclass(slots=True)
class JumpTableDestProperties(MIOperationProperties):
    table: JumpTableReference = field(default_factory=JumpTableReference)


def _dest(bits: int) -> MIOperationName:
    return mioperation_name(
        f"JUMP_TABLE_DEST{bits}",
        None,
        JumpTableDestProperties,
        (),
        namespace="aarch64",
        OP_table=JumpTableOperand("table"),
        OP_index=ReadRegister("index", 0, r.CLS_GPR32 if bits == 32 else r.CLS_GPR64),
        OP_state=ReadState(None, 1),
        RES_dst=WriteRegister("dst", 0, r.CLS_GPR64, early_clobber=True),
        RES_scratch=WriteRegister("scratch", 1, r.CLS_GPR64, early_clobber=True),
        RES_state=WriteState(None, 2),
    )


JUMP_TABLE_DEST32 = _dest(32)
JUMP_TABLE_DEST64 = _dest(64)
JUMP_TABLE_DESTS = (JUMP_TABLE_DEST32, JUMP_TABLE_DEST64)

# The instructions one of them emits.
JUMP_TABLE_DEST_INSTRUCTIONS = 5


def is_jump_table_dest(op: Operation) -> bool:
    return op.name in JUMP_TABLE_DESTS
