from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from typing import Protocol, runtime_checkable

from ir.ir import KEEP, Operation, Value
from mir.registers import Register

from .arbitrary import arbitrary_state
from .mifunction import FRAME_LOWERED, MIFunction
from .mioperation import (
    MIOperationProperties,
    ReadState,
    WriteState,
    add_mi_operand,
    mioperation_name,
)
from .mistate import type_state
from .stack_model import StackModel
from .traits import UNSCHEDULED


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
    # Offset from the body's stack pointer, assigned by frame layout.
    offset: int | None = None
    # The callee-saved register the prologue pushes into this slot and every
    # epilogue pops again, instead of the spills and reloads that fill and
    # read it. Frame layout decides it and puts the slot at the top.
    pushed: Register | None = None
    # A spill slot the frame setup pushes its first store into, at the
    # store's place, with the rest of the frame subtracted after it; its
    # reloads stay. Frame layout decides it and puts the slot right below
    # the pushed callee-saved registers (x86/frame.py, `setup_stores()`).
    pushed_store: bool = False
    # The stack protector's copy of the guard (`llvm.stackprotector`): frame
    # layout puts it above every other local, below the pushed registers,
    # so that an overflowing local reaches it before the return address.
    protector: bool = False
    # Conservative unless the creator or an escape analysis proves otherwise.
    # This describes the object's address, not pointer values stored inside it.
    # Nonescaping objects still need access/liveness analysis before slot reuse.
    does_not_escape: bool = False
    # Explicit uses are checked against balanced whole-object lifetime
    # boundaries. Escaped pointers still obey the object's lifetime. This
    # does not promise direct-access coverage or contents SSA.
    lifetime_scoped: bool = False
    # A guarantee about access coverage, independent of address escape.
    model: StackModel = StackModel.OPAQUE
    # Protected frames put small arrays (1) below large ones (2).
    protected_array: int = 0


@runtime_checkable
class ReferencesFrame(Protocol):
    """Target properties exposing symbolic frame references to MIR verification."""

    def frame_objects(self) -> Iterable[StackObject | None]:
        """Referenced slots, or None for a frame reference missing its slot."""


# Entry state -> frame-ready state. This pseudo is unscheduled; its users
# depend on its result through normal SSA rules. Frame size is determined
# after register allocation; KEEP prevents removal when it has no SSA users.
FRAME_SETUP = mioperation_name(
    "frame_setup",
    None,
    MIOperationProperties,
    (UNSCHEDULED, KEEP),
    namespace="generic",
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)


def is_frame_ready(value: object) -> bool:
    """Whether `value` is the frame-ready state of FrameSetup. Reading it only
    orders an operation after the frame exists, which holds wherever the
    entry dominates: unlike a memory state, it neither confines the operation
    to its block nor keeps it from being recomputed elsewhere."""
    return isinstance(value, Value) and value.owner.name is FRAME_SETUP


def frame_setup(function: MIFunction) -> Value:
    """Create/reuse frame setup and return its frame-ready state.

    Stack accesses depend on this value, independently of user memory
    ordering. Initially place it in the entry prefix, including when spills
    first request it after scheduling. Parsed functions reuse existing setup.
    """
    assert not function.has_property(FRAME_LOWERED), "Frame setup is already lowered"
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
            state = arbitrary_state(function)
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
