"""
The x86 policy for common subexpression elimination.

`cmp a, b` sets the flags `sub a, b` does, it only drops the difference. So a
comparison next to a subtraction of the same operands and width need not be
computed at all: its flag users can read the subtraction's flags. Instruction
selection chooses CMP/TEST forms or reuses existing flags. For comparisons
selected as CMP, this policy lets `ir_transform/cse.py` find matching subtractions,
wherever in the function they are, once placement hoists them into the same
block.

The key of a `cmp` or `sub` in register or immediate form names its width and
operands, with the two registers of the register form taken as a set, so that
`cmp b, a` finds `sub a, b` too. `merge()` then sorts out what the two have in
common:

- Two subtractions merge when their operands are in the same order; in the
  opposite order they compute different values and both stay.
- A subtraction absorbs a comparison, whichever of the two was seen first.
  Only a `sub` has both results, so where the `cmp` came first, the `sub`
  takes its place, which it may only do from the same block.
- Two comparisons merge.
- Operands in the opposite order are fine as long as every flag user tests a
  condition with a counterpart for swapped operands, which it then gets:
  `a < b` becomes `b > a`.

Every other operation is equal the structural way (`StructuralCSE`), and if
its results have the same register classes: a VEX instruction whose XMM
result serves as the low half of a YMM value (`x.vr256<sub_xmm>`, from
`x86_combine`) is no replacement for the same instruction with a result of
`x.vr128`, nor the other way round, as their readers read one class each.

`x86.flags.recompute_flags()` is the inverse, for the scheduler: where the
flags of a `sub` are needed across a clobber or in another block, a `cmp` of
the same operands recomputes them there, without the difference and the
register it ties up.
More on both, and their history, in doc/x86_cse.md.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass, field
from typing import cast

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from ir_transform.cse import StructuralCSE, replace_operation_with
from mir.mioperation import MIOperationName, ReadRegister, RegisterClassResult
from x86.operands import ImmediateSource2Properties

from .instruction_lists import COMPARISON_OF_SUBTRACTION
from .mutate import can_invert_ccode_uses, invert_ccode_uses

# The subtraction of each comparison and each subtraction, which names their
# width and form in the key.
_SUBTRACTION_OF: dict[MIOperationName, MIOperationName] = {
    **{sub: sub for sub in COMPARISON_OF_SUBTRACTION},
    **{cmp: sub for sub, cmp in COMPARISON_OF_SUBTRACTION.items()},
}


def _flags(operation: Operation) -> Value:
    """The EFLAGS result: the only result of a `cmp`, the second of a `sub`."""
    return operation.results[-1]


def _swapped(existing: Operation, new: Operation) -> bool:
    """Whether the register operands are in the opposite order. The key has
    made sure that they are the same two values."""
    first = existing.operands[0].value
    return first is not new.operands[0].value


def _result_classes(operation: Operation) -> tuple[object, ...]:
    """The register class and subregister each result is written to."""
    return tuple(
        (result.type.register_class, result.type.subregister_index)
        if isinstance(result.type, RegisterClassResult)
        else None
        for result in operation.results
    )


@dataclass(slots=True)
class X86CSE:
    structural: StructuralCSE = field(default_factory=StructuralCSE)

    def key(self, operation: Operation) -> Hashable | None:
        subtraction = _SUBTRACTION_OF.get(operation.name)
        if subtraction is None:
            key = self.structural.key(operation)
            return None if key is None else (key, _result_classes(operation))
        values = [operand.value for operand in operation.operands]
        if isinstance(subtraction.OP_src2, ReadRegister):
            return ("subtraction", subtraction, frozenset(values))
        immediate = cast(ImmediateSource2Properties, operation.properties).src2
        return ("subtraction", subtraction, values[0], immediate)

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        if existing.name not in _SUBTRACTION_OF:
            return self.structural.merge(existing, new)
        existing_is_sub = existing.name in COMPARISON_OF_SUBTRACTION
        new_is_sub = new.name in COMPARISON_OF_SUBTRACTION
        swapped = _swapped(existing, new)

        if existing_is_sub and new_is_sub:
            if swapped:
                return None
            replace_operation_with(new, existing)
            return existing

        # The survivor is the subtraction if there is one; the other operation
        # only contributes flags.
        if new_is_sub:
            if new.block is not existing.block:
                return None
            survivor, dropped = new, existing
        else:
            survivor, dropped = existing, new
        flags = _flags(dropped)
        if swapped:
            if not can_invert_ccode_uses(flags):
                return None
            invert_ccode_uses(flags)
        replace_uses_with(flags, _flags(survivor))
        invalidate_operation(dropped)
        return survivor
