"""
The x86 policy for common subexpression elimination.

`cmp a, b` sets the flags `sub a, b` does, it only drops the difference. So a
comparison next to a subtraction of the same operands and width need not be
computed at all: its flag users can read the subtraction's flags. Instruction
selection emits every comparison as a `cmp` and every subtraction as a `sub`;
this policy lets `ir_opt/cse.py` find the pairs, wherever in the function
they are, once code placement has hoisted them into the same block.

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

Every other operation is equal the structural way (`StructuralCSE`).

`recompute_flags()` is the inverse, for the scheduler: where the flags of a
`sub` are needed in a block the `sub` is not in, a `cmp` of the same operands
recomputes them there, without the difference and the register it ties up.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass, field

from ir.ir import Operation, OpOperand, OpResult
from ir.mutate import invalidate_operation, replace_uses_with
from ir_opt.cse import StructuralCSE, replace_operation_with
from mir.mioperation import MIOperationName
from x86.isel import (
    FLAG_PRODUCERS,
    ZERO_SIGN_CONDITIONS,
    add_reg_op,
    add_reg_res,
    flag_producer_result,
)

from .instructions import (
    I_CMP32ri,
    I_CMP32rr,
    I_CMP64ri32,
    I_CMP64rr,
    I_SUB32ri,
    I_SUB32rr,
    I_SUB64ri32,
    I_SUB64rr,
    I_TEST32rr,
    I_TEST64rr,
)
from .mutate import can_invert_ccode_uses, insert_before, invert_ccode_uses

# Opcode -> (width, form, whether it is the subtraction).
_SUBTRACTIONS: dict[MIOperationName, tuple[int, str, bool]] = {
    I_SUB32rr: (32, "rr", True),
    I_SUB32ri: (32, "ri", True),
    I_SUB64rr: (64, "rr", True),
    I_SUB64ri32: (64, "ri", True),
    I_CMP32rr: (32, "rr", False),
    I_CMP32ri: (32, "ri", False),
    I_CMP64rr: (64, "rr", False),
    I_CMP64ri32: (64, "ri", False),
}


def _flags(operation: Operation) -> OpResult:
    """The EFLAGS result: the only result of a `cmp`, the second of a `sub`."""
    return operation.results[-1]


def _swapped(existing: Operation, new: Operation) -> bool:
    """Whether the register operands are in the opposite order. The key has
    made sure that they are the same two values."""
    first = existing.operands[0].value
    return first is not new.operands[0].value


@dataclass(slots=True)
class X86CSE:
    structural: StructuralCSE = field(default_factory=StructuralCSE)

    def key(self, operation: Operation) -> Hashable | None:
        kind = _SUBTRACTIONS.get(operation.name)
        if kind is None:
            return self.structural.key(operation)
        bits, form, _is_sub = kind
        values = [operand.value for operand in operation.operands]
        if form == "rr":
            return ("subtraction", bits, form, frozenset(values))
        immediate = operation.properties.src2
        return ("subtraction", bits, form, values[0], immediate)

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        kind = _SUBTRACTIONS.get(existing.name)
        if kind is None:
            return self.structural.merge(existing, new)
        existing_is_sub = kind[2]
        new_is_sub = _SUBTRACTIONS[new.name][2]  # ty: ignore[invalid-argument-type]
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


_FLAGS_ONLY: dict[MIOperationName, MIOperationName] = {
    I_SUB32rr: I_CMP32rr,
    I_SUB32ri: I_CMP32ri,
    I_SUB64rr: I_CMP64rr,
    I_SUB64ri32: I_CMP64ri32,
}


def recompute_flags(operation: Operation, before: Operation) -> Operation | None:
    """An instruction in front of `before` that sets the flags `operation`
    sets, as far as their users look at them; None if there is none. The
    scheduler's hook for bringing flags to a user in another block
    (`RecomputeUnspillable`).

    For a `sub` that is the `cmp` of the same operands. For the other
    instructions whose flags describe their result, it is `test` of that
    result: all the same flags after `and`, `or` and `xor`, just ZF and SF
    after arithmetic, which is all a compare against zero reads there.
    """
    op = _FLAGS_ONLY.get(operation.name)
    if op is None:
        return _test_result(operation, before)
    immediate = getattr(operation.properties, "src2", None)
    properties = (
        op.properties_type(src2=immediate)
        if immediate is not None
        else op.properties_type()
    )
    comparison = Operation(name=op, block=None, properties=properties)
    values = [operand.value for operand in operation.operands]
    add_reg_op(comparison, op.OP_src1, values[0])
    if len(values) > 1:
        add_reg_op(comparison, op.OP_src2, values[1])
    add_reg_res(comparison, op.RES_EFLAGS)
    insert_before(before, comparison)
    return comparison


def _test_result(operation: Operation, before: Operation) -> Operation | None:
    kind = FLAG_PRODUCERS.get(operation.name)
    if kind is None:
        return None
    logic, width = kind
    flags = operation.results[-1]
    if not logic:
        for use in flags.uses:
            if not isinstance(use, OpOperand):
                return None
            cond = getattr(use.owner.properties, "cond", None)
            if cond not in ZERO_SIGN_CONDITIONS:
                return None
    op = I_TEST64rr if width == 64 else I_TEST32rr
    test = Operation(name=op, block=None, properties=op.properties_type())
    result = flag_producer_result(operation)
    add_reg_op(test, op.OP_src1, result)
    add_reg_op(test, op.OP_src2, result)
    add_reg_res(test, op.RES_EFLAGS)
    insert_before(before, test)
    return test
