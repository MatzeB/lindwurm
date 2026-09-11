"""Rewrite two-address adds into the three-address LEA, after scheduling.

ADD32rr, ADD32ri and SUB32ri tie their first operand to the result, so whenever
that operand lives on, or arrives in a register the result cannot have, the
allocator has to insert a copy. LEA64_32r computes base + index + displacement
into any register of its choosing: it reads the sources as 64-bit registers, and
the low 32 bits of the sum depend only on the low 32 bits of the inputs, so
whatever the upper halves hold does not matter.

What LEA cannot do is set EFLAGS, so only an add whose flags result is dead is
rewritten. That is the usual case, but not guaranteed: CSE merges `x - C` with
`icmp x, C` into one SUB whose flags feed the branch, and that one stays.

The pass runs after scheduling and replaces each add in place, because the
schedule depends on the flags: the scheduler keeps a flag-defining operation
close to its consumer, and an add whose flags are dead is kept late as a side
effect. A LEA formed before scheduling has no such anchor and gets hoisted,
which lengthens live ranges -- in fib, `n - 1` ended up computed before a call
and cost a callee-saved register. Formed here, the code order is the one the
scheduler chose and only the allocator sees the difference.
"""

from __future__ import annotations

from typing import cast

from ir.ir import Operation, OpResult, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import MIOperationName, ReadRegister, WriteRegister

from .encoding import ConstantAddress
from .instructions import (
    ADD32riProperties,
    I_ADD32ri,
    I_ADD32rr,
    I_LEA64_32r,
    I_SUB32ri,
    SUB32riProperties,
)
from .isel import add_address_op, add_reg_res
from .mutate import insert_before


def _operand(operation: Operation, name: MIOperationName, attribute: str) -> Value:
    spec = getattr(name, attribute)
    assert isinstance(spec, ReadRegister)
    value = operation.operands[spec.operand_index].value
    assert isinstance(value, Value)
    return value


def _result(operation: Operation, name: MIOperationName, attribute: str) -> OpResult:
    spec = getattr(name, attribute)
    assert isinstance(spec, WriteRegister)
    return operation.results[spec.result_index]


def _signed32(immediate: int) -> int:
    """The signed reading of a 32-bit immediate stored as an unsigned value."""
    return immediate - (1 << 32) if immediate >= 1 << 31 else immediate


def _replace_with_lea(
    operation: Operation,
    result_value: OpResult,
    base: Value,
    index: Value | None,
    displacement: int,
) -> None:
    """Put a LEA64_32r computing base + index + displacement in `operation`'s
    place and retire the operation."""
    new_op = I_LEA64_32r
    lea = Operation(name=new_op, block=None, properties=new_op.properties_type())
    address = ConstantAddress(offset=displacement) if displacement != 0 else None
    add_address_op(lea, new_op.OP_src, address, base, index, 0)
    new_result = add_reg_res(lea, new_op.RES_dst)
    insert_before(operation, lea)
    replace_uses_with(result_value, new_result)
    invalidate_operation(operation)


def _form_lea(operation: Operation) -> None:
    name = operation.name
    if name is I_ADD32rr:
        if _result(operation, name, "RES_EFLAGS").uses:
            return
        base = _operand(operation, name, "OP_src1")
        index = _operand(operation, name, "OP_src2")
        _replace_with_lea(
            operation, _result(operation, name, "RES_dst"), base, index, 0
        )
    elif name is I_ADD32ri:
        if _result(operation, name, "RES_EFLAGS").uses:
            return
        properties = cast(ADD32riProperties, operation.properties)
        base = _operand(operation, name, "OP_src1")
        displacement = _signed32(properties.src2)
        _replace_with_lea(
            operation, _result(operation, name, "RES_dst"), base, None, displacement
        )
    elif name is I_SUB32ri:
        if _result(operation, name, "RES_EFLAGS").uses:
            return
        properties = cast(SUB32riProperties, operation.properties)
        displacement = -_signed32(properties.src2)
        if displacement >= 1 << 31:
            # Subtracting INT32_MIN has no 32-bit displacement to add.
            return
        base = _operand(operation, name, "OP_src1")
        _replace_with_lea(
            operation, _result(operation, name, "RES_dst"), base, None, displacement
        )


def x86_form_leas(function: MIFunction) -> None:
    """Rewrite every add with dead flags into a LEA, keeping the schedule."""
    assert function.has_property(SCHEDULED)
    for block in function.blocks:
        # Replacing in place keeps positions, but the list is being edited.
        for operation in list(block.operations):
            _form_lea(operation)
