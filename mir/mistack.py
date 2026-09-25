from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

from ir.ir import KEEP, Operation, Type, Value

from .mioperation import (
    MIOperationProperties,
    ReadState,
    WriteState,
    add_mi_operand,
    mioperation_name,
)
from .mistate import type_state
from .traits import UNSCHEDULED

if TYPE_CHECKING:
    from .mifunction import MIFunction


@dataclass(slots=True)
class StackAddressType(Type):
    pass


@dataclass(slots=True, eq=False)
class StackObject:
    """A distinct storage object, even when another has the same size/alignment."""

    size_bytes: int
    alignment: int
    name: str | None = None
    # Fixed ABI locations, relative to entry rsp or the body's rsp. Neither
    # consumes a separately allocated local slot. Outgoing slots may overlap
    # across calls; state chains order their stores and consumers.
    incoming_offset: int | None = None
    outgoing_offset: int | None = None


# Entry state -> frame-ready state. This pseudo is unscheduled; its users
# depend on its result through normal SSA rules. Frame size is determined
# after register allocation; KEEP prevents removal when it has no SSA users.
FRAME_SETUP = mioperation_name(
    "FrameSetup",
    "",
    MIOperationProperties,
    (UNSCHEDULED, KEEP),
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)


def frame_setup(function: MIFunction) -> Value:
    """Create/reuse frame setup and return its frame-ready state.

    Stack accesses depend on this value, independently of user memory
    ordering. Initially place it in the entry prefix, including when spills
    first request it after scheduling. Parsed functions reuse existing setup.
    """
    entry = function.entry()
    setup = function._frame_setup
    if setup is None:
        setup = next(
            (
                op
                for block in function.blocks
                for op in block.operations
                if op.name is FRAME_SETUP
            ),
            None,
        )
    if setup is None:
        # Some hand-written MIR has no ABI state parameter.
        state = next((arg for arg in entry.arguments if arg.type is type_state), None)
        if state is None:
            state = function.any_state()
        setup = Operation(FRAME_SETUP, block=entry, properties=MIOperationProperties())
        add_mi_operand(setup, type_state, state)
        setup.add_result(type_state)
        position = next(
            (
                i
                for i, op in enumerate(entry.operations)
                if not op.has_trait(UNSCHEDULED)
            ),
            len(entry.operations),
        )
        entry.operations.insert(position, setup)
    function._frame_setup = setup
    return setup.results[0]
