"""Remove unused internal block arguments and their incoming edge operands.

Entry and exit arguments define the function's external interface. State
arguments retain block ordering. Register constraints live on argument types,
so removing a data argument also removes its constraints from incoming edges.
"""

from __future__ import annotations

from ir.ir import Block
from ir.mutate import remove_block_argument
from mir.mifunction import MIFunction
from mir.mistate import type_state


def remove_unused_block_arguments(function: MIFunction) -> bool:
    candidates = {
        arg
        for block in function
        if block is not function.entry() and block is not function.exit()
        for arg in block.arguments
        if arg.type is not type_state
    }
    pending = [arg for arg in candidates if not arg.uses]
    changed = False
    while pending:
        argument = pending.pop()
        if argument not in candidates:
            continue
        candidates.remove(argument)
        assert isinstance(argument.owner, Block)
        inputs = [edge.operands[argument.number].value for edge in argument.owner.ins]
        remove_block_argument(argument)
        changed = True
        pending.extend(
            value
            for value in inputs
            if isinstance(value.owner, Block) and value in candidates and not value.uses
        )
    return changed
