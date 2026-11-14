from __future__ import annotations

from dataclasses import dataclass, field

from mir.registers import Register, RegisterUnits


@dataclass(slots=True, frozen=True)
class StackBlock:
    """The stack location of an argument passed in memory as a whole, a
    `byval` one or a target ABI's memory-passed scalar: `size` bytes at
    byte `offset` from the caller's stack pointer before CALL, aligned to
    `align`. The target decides whether the IR value is the block's address
    or the scalar stored in it."""

    offset: int
    size: int
    align: int


@dataclass(slots=True)
class CallingConvention:
    arguments: list[Register]
    return_values: list[Register]
    callee_saves: list[Register]
    clobbers: RegisterUnits
    # One location per scalar argument part (i128 has two i64 parts): a
    # register, or byte offset from the caller's stack pointer before CALL,
    # or for a `byval` argument the block it is copied to. GP and FP banks
    # are independent; stack arguments need not form a suffix.
    argument_locations: list[Register | int | StackBlock] = field(default_factory=list)
    # The result goes to memory: the caller passes a pointer to it as the
    # first argument (in `argument_locations`, not among the IR arguments),
    # which the callee returns in the single return value.
    return_pointer: bool = False

    def stack_end(self) -> int:
        """The size of the stack arguments: where the first variadic one in
        memory would go."""
        end = 0
        for location in self.argument_locations:
            if isinstance(location, StackBlock):
                end = max(end, location.offset + location.size)
            elif isinstance(location, int):
                end = max(end, location + 8)
        return (end + 7) & -8
