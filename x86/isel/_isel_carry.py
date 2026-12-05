"""Select the carry chains of wide integer arithmetic, `g.add_carry` and
`g.sub_borrow` on i64 limbs, for x86/isel/__init__.py.

A link is `adc` or `sbb`, or `add` or `sub` where no carry comes in (a
constant zero). The carry passes in CF: a link whose carry comes from the
link before, in the same block and read by nothing else, reads that link's
EFLAGS, so a chain becomes `add`, `adc`, `adc`, ... and the scheduler keeps
the flags between them (doc/wide_integers.md). Any other carry is a value:
read, `setb` gives it as 0 or 1, and `bt $0` puts it back into CF.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ext_ops import I_AddCarry, I_SubBorrow
from isel.generic_ops import CompareProperties, I_ICmp
from isel.isel import isel_map_state, isel_map_value, isel_parent
from llvm_ir.instructions import Predicate
from mir.mioperation import new_mi_operation

from .. import isel
from ..gen import instructions as insn
from ..operands import CCODE, add_reg_op, add_reg_res, add_state_res
from .isel_context import X86ISel

CARRY_OPERATIONS = frozenset((I_AddCarry, I_SubBorrow))

# The register, memory and immediate forms, without and with a carry in.
_FORMS = {
    (False, False): (insn.I_ADD64rr, insn.I_ADD64rm, insn.I_ADD64ri32),
    (False, True): (insn.I_ADC64rr, insn.I_ADC64rm, insn.I_ADC64ri32),
    (True, False): (insn.I_SUB64rr, insn.I_SUB64rm, insn.I_SUB64ri32),
    (True, True): (insn.I_SBB64rr, insn.I_SBB64rm, insn.I_SBB64ri32),
}


def _chained_carry(carry: Value, link: Operation) -> Operation | None:
    """The link whose carry out `link` takes in CF, if it can."""
    producer = carry.owner
    if (
        not isinstance(producer, Operation)
        or producer.name not in CARRY_OPERATIONS
        or carry.number != 1
        or producer.block is not link.block
        or len(carry.uses) != 1
    ):
        return None
    return producer


def _carry_in(ctx: X86ISel, link: Operation, carry: Value) -> Value | None:
    """The EFLAGS whose CF holds the carry into `link`, or None for none."""
    if g.int_constant(carry) == 0:
        return None
    producer = _chained_carry(carry, link)
    if producer is not None:
        return _select_link(ctx, producer)[1]
    producer = g.defining_op(carry)
    if (
        producer is not None
        and producer.name is I_ICmp
        and producer.props(CompareProperties).pred is Predicate.ULT
        and producer.block is link.block
        and len(carry.uses) == 1
    ):
        # Emit the comparison itself. Reusing the flags of the arithmetic
        # that computes an operand can tie the carry to an earlier point
        # than where the higher limbs are available.
        left, right = g.data_inputs(producer)
        bits = isel._gpr_bits(left)
        operands = isel._match_flag_operands(
            ctx, left, right, bits, fold_loads=False, commutative=False
        )
        return isel._emit_flag_operation(
            ctx, isel_parent(ctx, link), isel._CMP_FORMS, bits, operands
        )
    block = isel_parent(ctx, link)
    test = new_mi_operation(
        insn.I_BT32ri8, block, insn.I_BT32ri8.properties_type(src2=0)
    )
    isel._isel_reg_op(ctx, test, insn.I_BT32ri8.OP_src1, carry)
    return add_reg_res(test, insn.I_BT32ri8.RES_EFLAGS)


def _select_link(ctx: X86ISel, link: Operation) -> tuple[Value, Value]:
    """The sum or difference of `link` and the EFLAGS with its carry out."""
    selected = ctx.carry_links.get(link)
    if selected is not None:
        return selected
    lhs, rhs, carry = g.data_inputs(link)
    subtract = link.name is I_SubBorrow
    flags = _carry_in(ctx, link, carry)
    register, memory, immediate = _FORMS[subtract, flags is not None]
    if not subtract and isel._match_arithmetic_immediate(lhs) is not None:
        lhs, rhs = rhs, lhs
    imm = isel._match_arithmetic_immediate(rhs)
    match = None
    if imm is None:
        match = isel._match_load_address_operand(ctx, rhs)
        if match is None and not subtract:
            match = isel._match_load_address_operand(ctx, lhs)
            if match is not None:
                lhs, rhs = rhs, lhs
    block = isel_parent(ctx, link)
    if imm is not None:
        op = immediate
        operation = new_mi_operation(op, block, op.properties_type(src2=imm))
    else:
        op = register if match is None else memory
        operation = new_mi_operation(op, block)
    if match is not None:
        load, address = match
        isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, load))
    if flags is not None:
        add_reg_op(operation, op.OP_EFLAGS, flags)
    isel._isel_reg_op(ctx, operation, op.OP_src1, lhs)
    if match is not None:
        isel._isel_address_op(ctx, operation, op.OP_src2, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    elif imm is None:
        isel._isel_reg_op(ctx, operation, op.OP_src2, rhs)
    result = add_reg_res(operation, op.RES_dst)
    selected = result, add_reg_res(operation, op.RES_EFLAGS)
    ctx.carry_links[link] = selected
    isel_map_value(ctx, link.results[0], result)
    return selected


def select_carry_value(ctx: X86ISel, value: Value) -> Value:
    """A result of a carry chain link: its sum or difference, or its carry
    out as 0 or 1, for a reader other than the next link."""
    link = value.owner
    assert isinstance(link, Operation) and link.name in CARRY_OPERATIONS
    result, flags = _select_link(ctx, link)
    if value.number == 0:
        return result
    return isel._setcc(ctx, isel_parent(ctx, link), flags, CCODE.BELOW)
