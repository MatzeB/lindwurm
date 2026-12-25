"""Remove loads whose value nothing reads, before instruction selection.

`remove_unread_loads(function)` deletes every generic load that is neither
volatile nor atomic and whose value no operation with an effect needs,
together with whatever only such loads and dead operations read
(mir/dead_code.py); the state users of a deleted load take the state it
read. This is LLVM's DAGCombiner deleting a load whose value is unused
(visitLOAD). It runs after vector legalization, which splits a wide load
into a load per register or lane whatever its users read: a shuffle that
keeps the even lanes of an interleaved load leaves the odd pieces unread.
"""

from __future__ import annotations

from ir.ir import Operation
from isel.generic_ops import MemoryAccessProperties
from mir.dead_code import remove_dead_code
from mir.mifunction import MIFunction

from . import generic_ops as ops


def unordered_load(operation: Operation) -> bool:
    """A load that may go when its value is unread: neither volatile nor
    atomic."""
    return (
        operation.name is ops.I_Load
        and not operation.props(MemoryAccessProperties).volatile
        and operation.props(MemoryAccessProperties).ordering is None
    )


def remove_unread_loads(function: MIFunction, *, enabled: bool = True) -> bool:
    """Remove the unread loads of generic MIR; return whether MIR changed."""
    return enabled and remove_dead_code(function, unordered=unordered_load)
