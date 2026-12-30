"""Select `g.add_carry` and `g.sub_borrow` chains on i32 or i64.

A link is `adc` or `sbb`, or `add` or `sub` where no carry comes in (a
constant zero). The carry passes in CF: a link whose carry comes from the
link before, in the same block and read by nothing else, reads that link's
EFLAGS, so a chain becomes `add`, `adc`, `adc`, ... and the scheduler keeps
the flags between them (doc/wide_integers.md). Any other carry is a value:
read, `setb` gives it as 0 or 1, and `bt $0` puts it back into CF.

`g.wide_compare` is such a chain that only sets flags: `cmp` on the low
limbs and `sbb` on each above, its difference unread, and one condition of
the last flags, CF for an unsigned comparison and SF against OF for a signed
one (`wide_compare_flags()`). A limb of the second operand that a load only
the comparison reads comes straight from memory, `cmp` taking either side.
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.carry_chain import CARRY_OPERATIONS, chained_carry
from isel.generic_ext_ops import I_SubBorrow, I_WideCompare
from isel.generic_ops import CompareProperties, I_ICmp
from isel.isel import isel_block, isel_map_state, isel_map_value, isel_parent
from llvm_ir.instructions import Predicate
from mir.mioperation import new_mi_operation

from .. import isel
from ..gen import instructions as insn
from ..operands import CCODE, add_reg_op, add_reg_res, add_state_res
from .isel_context import X86ISel

# The register, memory and immediate forms, without and with a carry in.
_FORMS = {
    (32, False, False): (insn.I_ADD32rr, insn.I_ADD32rm, insn.I_ADD32ri),
    (32, False, True): (insn.I_ADC32rr, insn.I_ADC32rm, insn.I_ADC32ri),
    (32, True, False): (insn.I_SUB32rr, insn.I_SUB32rm, insn.I_SUB32ri),
    (32, True, True): (insn.I_SBB32rr, insn.I_SBB32rm, insn.I_SBB32ri),
    (64, False, False): (insn.I_ADD64rr, insn.I_ADD64rm, insn.I_ADD64ri32),
    (64, False, True): (insn.I_ADC64rr, insn.I_ADC64rm, insn.I_ADC64ri32),
    (64, True, False): (insn.I_SUB64rr, insn.I_SUB64rm, insn.I_SUB64ri32),
    (64, True, True): (insn.I_SBB64rr, insn.I_SBB64rm, insn.I_SBB64ri32),
}


def _carry_in(ctx: X86ISel, link: Operation, carry: Value) -> Value | None:
    """The EFLAGS whose CF holds the carry into `link`, or None for none."""
    if g.int_constant(carry) == 0:
        return None
    condition = g.defining_op(carry)
    if (
        condition is not None
        and condition.name is I_ICmp
        and condition.props(CompareProperties).pred is Predicate.NE
        and condition.block is link.block
        and len(carry.uses) == 1
    ):
        lhs, rhs = g.data_inputs(condition)
        if g.int_constant(rhs) == 0 and g.integer_bits(lhs) == 8:
            # Adding 255 overflows exactly when an incoming byte is nonzero.
            op = insn.I_ADD8ri
            test = new_mi_operation(
                op, isel_parent(ctx, link), op.properties_type(src2=255)
            )
            isel._isel_reg_op(ctx, test, op.OP_src1, lhs)
            add_reg_res(test, op.RES_dst)
            return add_reg_res(test, op.RES_EFLAGS)
    producer = chained_carry(ctx.standing, ctx.carry_depths, carry, link)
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
    register, memory, immediate = _FORMS[
        isel._gpr_bits(lhs), subtract, flags is not None
    ]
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


# The condition of a wide comparison's last flags.
_WIDE_CONDITIONS = {
    Predicate.ULT: CCODE.BELOW,
    Predicate.UGE: CCODE.ABOVE_EQUAL,
    Predicate.SLT: CCODE.LESS,
    Predicate.SGE: CCODE.GREATER_EQUAL,
}


def wide_compare_reads_flags(compare: Operation) -> bool:
    """Whether the users of `compare` read its flags: all are instructions
    of its block, where they share one selection (`ctx.shared_flags`), as
    those of an `icmp` do. Where readers of the flags overlap with a clobber,
    flag repair keeps them in a `setcc` byte, since repeating `sbb` cannot
    set them again (`x86/flags.py`); all readers test one condition or its
    negation, which that needs. Flags that would reach another block become
    a value first (`select_wide_compare()`)."""
    return isel._flags_stay_in_block(compare)


def wide_compare_flags(
    ctx: X86ISel, compare: Operation, block: Block
) -> tuple[CCODE, Value]:
    """The condition and flags of a `g.wide_compare`: `cmp` of the low limbs
    and `sbb` of each pair above, in `block`, once for all its users."""
    assert compare.name is I_WideCompare
    shared = ctx.shared_flags.get(compare)
    if shared is not None:
        return shared
    condition = _WIDE_CONDITIONS[compare.props(CompareProperties).pred]
    inputs = g.data_inputs(compare)
    count = len(inputs) // 2
    left, right = inputs[:count], inputs[count:]
    operands = isel._match_flag_operands(
        ctx, left[0], right[0], 64, fold_loads=True, commutative=False
    )
    flags = isel._emit_flag_operation(ctx, block, isel._CMP_FORMS, 64, operands)
    for lhs, rhs in zip(left[1:], right[1:], strict=True):
        register, memory, immediate = _FORMS[64, True, True]
        imm = isel._match_arithmetic_immediate(rhs)
        match = None if imm is not None else isel._match_load_address_operand(ctx, rhs)
        if imm is not None:
            op = immediate
            link = new_mi_operation(op, block, op.properties_type(src2=imm))
        else:
            op = register if match is None else memory
            link = new_mi_operation(op, block)
        if match is not None:
            load, address = match
            isel._isel_state_op(ctx, link, op.OP_state, isel._state_input(ctx, load))
        add_reg_op(link, op.OP_EFLAGS, flags)
        isel._isel_reg_op(ctx, link, op.OP_src1, lhs)
        if match is not None:
            isel._isel_address_op(ctx, link, op.OP_src2, address)
            isel_map_state(ctx, load, add_state_res(link, op.RES_state))
        elif imm is None:
            isel._isel_reg_op(ctx, link, op.OP_src2, rhs)
        add_reg_res(link, op.RES_dst)
        flags = add_reg_res(link, op.RES_EFLAGS)
    ctx.shared_flags[compare] = condition, flags
    return condition, flags


def select_wide_compare(ctx: X86ISel, compare: Operation) -> Value:
    """A `g.wide_compare` as 0 or 1: a `setcc` of its flags."""
    block = isel_block(ctx, compare.block)
    condition, flags = wide_compare_flags(ctx, compare, block)
    return isel._setcc(ctx, block, flags, condition)
