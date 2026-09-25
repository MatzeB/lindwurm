"""Per-function x86 choices shared by passes, kept separate from MIR.

Build a policy from LLVM attributes and pass the same immutable object to
allocation, late combining, frame layout and prologue/epilogue lowering.
Computed facts such as whether a function calls out or its frame size belong
to the IR and analyses.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum

from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS


class FramePointerKind(Enum):
    NONE = "none"
    RESERVED = "reserved"
    NON_LEAF = "non-leaf"
    ALL = "all"


@dataclass(slots=True, frozen=True)
class X86Policy:
    frame_pointer: FramePointerKind = FramePointerKind.NONE
    # CPU tuning may prefer ADD/SUB over the partial-flags INC/DEC instructions.
    use_inc_dec: bool = True


DEFAULT_POLICY = X86Policy()


def x86_policy(function: Function) -> X86Policy:
    """Resolve group attributes followed by attributes directly on the function."""
    frame_pointer = FramePointerKind.NONE
    for attribute in (
        *(a for group in function.attribute_groups for a in group.attributes),
        *function.attributes,
    ):
        if attribute.name == "frame-pointer":
            frame_pointer = FramePointerKind(attribute.argument)
    return X86Policy(frame_pointer=frame_pointer)


def has_calls(function: MIFunction) -> bool:
    """Ordinary selected calls; tail jumps do not require a caller's frame."""
    return any(
        operation.has_trait(MI_CLOBBERS)
        for block in function.blocks
        for operation in block.operations
    )


def has_frame_pointer(function: MIFunction, policy: X86Policy) -> bool:
    """Whether the current fixed-size frame needs a frame record."""
    return policy.frame_pointer is FramePointerKind.ALL or (
        policy.frame_pointer is FramePointerKind.NON_LEAF and has_calls(function)
    )


def reserve_frame_pointer(policy: X86Policy) -> bool:
    """NON_LEAF leaves the caller's RBP intact even when no record is needed."""
    return policy.frame_pointer is not FramePointerKind.NONE
