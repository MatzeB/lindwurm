"""The address a jump table sends its index to, before the BR of its block
(doc/aarch64_isel.md, "Jump tables").

`JUMP_TABLE_DEST32` and `JUMP_TABLE_DEST64` take the index in a W or X
register and write the destination: the table of their block (the block
that ends in the BR, `block_jump_table()`) holds each entry as a word,
the distance of its target from an anchor at the ADR they emit, as llc's
tables are without compression:

    adrp  dst, table
    add   dst, dst, :lo12:table
    ldrsw scratch, [dst, index, uxtw #2]   (lsl #2 for an X index)
  anchor:
    adr   dst, anchor
    add   dst, dst, scratch

Both results are written before the index is read for the last time.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    WriteRegister,
    mioperation_name,
)

from ..gen import registers as r


def _dest(bits: int) -> MIOperationName:
    return mioperation_name(
        f"JUMP_TABLE_DEST{bits}",
        None,
        MIOperationProperties,
        (),
        namespace="aarch64",
        OP_index=ReadRegister("index", 0, r.CLS_GPR32 if bits == 32 else r.CLS_GPR64),
        RES_dst=WriteRegister("dst", 0, r.CLS_GPR64, early_clobber=True),
        RES_scratch=WriteRegister("scratch", 1, r.CLS_GPR64, early_clobber=True),
    )


JUMP_TABLE_DEST32 = _dest(32)
JUMP_TABLE_DEST64 = _dest(64)
JUMP_TABLE_DESTS = (JUMP_TABLE_DEST32, JUMP_TABLE_DEST64)

# The instructions one of them emits.
JUMP_TABLE_DEST_INSTRUCTIONS = 5


def is_jump_table_dest(op: Operation) -> bool:
    return op.name in JUMP_TABLE_DESTS
