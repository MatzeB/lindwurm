"""AArch64 selection of integer arithmetic: add, subtract, logical
operations, multiplication, division, shifts, bit fields, rotations, casts,
carry chains, intrinsics, and the constants and addresses of operands."""

from __future__ import annotations

from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Value,
)
from isel import matchers as g
from isel.carry_chain import chained_carry
from isel.generic_analysis.bounds import unsigned_upper_bound
from isel.generic_analysis.known_bits import known_bits, num_sign_bits
from isel.generic_ext_ops import (
    I_PtrAdd,
    I_SubBorrow,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_AShr,
    I_BuiltinCall,
    I_Constant,
    I_ICmp,
    I_IntToPtr,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_SExt,
    I_Shl,
    I_SRem,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_URem,
    I_Xor,
    I_ZExt,
)
from isel.isel import (
    Forward,
)
from isel.magic_division import (
    bounded_unsigned_division,
    exact_division,
    is_power_of_two,
    signed_division,
    unsigned_division,
)
from isel.mir_state import standing_states
from llvm_ir.constants import BlockAddress
from llvm_ir.instructions import FLAG_EXACT, Predicate
from mir.arbitrary import arbitrary_state
from mir.block_address import constant_block_address_symbol
from mir.mioperation import (
    MIOperationName,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import (
    type_state,
)

from ..constants import materialize
from ..gen.instructions import (
    I_ADRP,
    I_ADCSWr,
    I_ADCSXr,
    I_ADCWr,
    I_ADCXr,
    I_ADDSWrs,
    I_ADDSXrs,
    I_ADDWri,
    I_ADDWrs,
    I_ADDWrx,
    I_ADDXri,
    I_ADDXrs,
    I_ADDXrx,
    I_ANDWri,
    I_ANDWrs,
    I_ANDXri,
    I_ANDXrs,
    I_BFMWri,
    I_BFMXri,
    I_BICWrs,
    I_BICXrs,
    I_CLZWr,
    I_CLZXr,
    I_CSELWr,
    I_CSELXr,
    I_CSINCWr,
    I_CSINCXr,
    I_CSNEGWr,
    I_CSNEGXr,
    I_EONWrs,
    I_EONXrs,
    I_EORWri,
    I_EORWrs,
    I_EORXri,
    I_EORXrs,
    I_EXTRWrri,
    I_EXTRXrri,
    I_LDRXui,
    I_MADDWrrr,
    I_MADDXrrr,
    I_MSUBWrrr,
    I_MSUBXrrr,
    I_ORNWrs,
    I_ORNXrs,
    I_ORRWri,
    I_ORRWrs,
    I_ORRXri,
    I_ORRXrs,
    I_RBITWr,
    I_RBITXr,
    I_REV16Wr,
    I_REVWr,
    I_REVXr,
    I_RORVWr,
    I_RORVXr,
    I_SBCSWr,
    I_SBCSXr,
    I_SBCWr,
    I_SBCXr,
    I_SBFMWri,
    I_SBFMXri,
    I_SDIVWr,
    I_SDIVXr,
    I_SMADDLrrr,
    I_SMSUBLrrr,
    I_SMULHrr,
    I_SUBSWrs,
    I_SUBSXrs,
    I_SUBWri,
    I_SUBWrs,
    I_SUBWrx,
    I_SUBXri,
    I_SUBXrs,
    I_SUBXrx,
    I_UBFMWri,
    I_UBFMXri,
    I_UDIVWr,
    I_UDIVXr,
    I_UMADDLrrr,
    I_UMSUBLrrr,
    I_UMULHrr,
    LDRXuiProperties,
)
from ..instruction_lists import CRC32
from ..moves import MOVaddr
from ..operands import PageReference, encode_logical
from ..policy import AArch64Policy
from .conditions import (
    _CONDITIONS,
    _conditional_compare,
    _local_condition,
    _overflow_flags,
    _overflow_result,
)
from .context import (
    _SHIFT,
    Context,
    _clears_high_bits,
    _compare_imm,
    _extend,
    _flags,
    _holds_extension,
    _inputs,
    _instruction,
    _lsl,
    _materialize,
    _move_width,
    _reference,
    _result,
)
from .floats import (
    float_copysign,
    float_intrinsic,
    float_rounding_conversion,
    float_saturating,
    is_copysign,
    rounding_conversion,
    saturating_conversion,
)
from .lanes import sign_extended_lane
from .matchers import (
    _bits,
    _extended,
    _overflow_bit,
    _shift_count,
    _shifted,
    _sibling_overflow_bit,
    _width,
    _writes_w,
    left_shift,
    native_funnel,
)
from .pages import direct_page, offset_reference
from .reductions import horizontal, reduction
from .vectors import (
    funnel_width,
    lane_byte_order,
    reversed_lanes,
    vector_builtin,
    vector_funnel,
    vector_width,
    widening_product,
)


def _global(ctx: Context, source: Operation) -> Value:
    ref = _reference(ctx, source)
    if not ref.got:
        return _instruction(ctx, MOVaddr, label=ref)
    page = _instruction(ctx, I_ADRP, label=ref)
    # A GOT entry is invariant throughout the function.
    load = new_mi_operation(I_LDRXui, ctx.block, LDRXuiProperties(ref, align=8))
    _inputs(ctx, load, (page,))
    add_mi_operand(load, type_state, arbitrary_state(ctx.function))
    rt = I_LDRXui.RES_Rt
    assert isinstance(rt, WriteRegister)
    address = _result(load, rt)
    load.add_result(type_state)
    return address


def _block_address(ctx: Context, source: Operation) -> Value:
    """The label an `indirectbr` of this function lands on, as llc gives
    it on Linux (mir/block_address.py); Darwin takes the same pair."""
    constant = g.payload(source.results[0])
    assert isinstance(constant, BlockAddress)
    symbol = constant_block_address_symbol(constant)
    ref = PageReference(symbol, private=True)
    return _instruction(ctx, MOVaddr, label=ref)


def _is_block_address(op: Operation) -> bool:
    return op.name is I_Constant and isinstance(g.payload(op.results[0]), BlockAddress)


def _constant(ctx: Context, op: Operation) -> Value:
    value = op.results[0]
    number = g.int_constant(value)
    assert number is not None
    if _bits(value) < 32:
        number &= (1 << g.integer_bits(value)) - 1
    return _materialize(ctx, number, _width(value))


_REG: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    I_Add: (I_ADDWrs, I_ADDXrs),
    I_Sub: (I_SUBWrs, I_SUBXrs),
    I_And: (I_ANDWrs, I_ANDXrs),
    I_Or: (I_ORRWrs, I_ORRXrs),
    I_Xor: (I_EORWrs, I_EORXrs),
}
_IMM: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    I_Add: (I_ADDWri, I_ADDXri),
    I_Sub: (I_SUBWri, I_SUBXri),
    I_And: (I_ANDWri, I_ANDXri),
    I_Or: (I_ORRWri, I_ORRXri),
    I_Xor: (I_EORWri, I_EORXri),
}


_INVERTED: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    I_And: (I_BICWrs, I_BICXrs),
    I_Or: (I_ORNWrs, I_ORNXrs),
    I_Xor: (I_EONWrs, I_EONXrs),
}


def _rotated(ctx: Context, kind: OperationName, lhs: Value, rhs: Value) -> Value | None:
    """Logical operands alone can encode ROR, optionally inverted."""
    forms = _REG
    if g.matches(rhs, I_Xor) and len(rhs.uses) == 1:
        a, b = g.data_inputs(g.operation(rhs))
        if g.int_constant(a) == -1:
            a, b = b, a
        if g.int_constant(b) == -1:
            rhs = a
            forms = _INVERTED
    if not g.matches(rhs, I_BuiltinCall) or len(rhs.uses) != 1:
        return None
    funnel = native_funnel(g.operation(rhs))
    if funnel is None or funnel[0] is not funnel[1]:
        return None
    source, _, n = funnel
    if not isinstance(n, int):
        return None
    name = forms[kind][int(_width(rhs) == 64)]
    return _instruction(ctx, name, lhs, source, shift=192 + n)


def _inverted(
    ctx: Context, kind: OperationName, lhs: Value, rhs: Value
) -> Value | None:
    """BIC, ORN and EON of an inverted, optionally shifted operand."""
    if not g.matches(rhs, I_Xor) or len(rhs.uses) != 1:
        return None
    a, b = g.data_inputs(g.operation(rhs))
    if g.int_constant(a) == -1:
        a, b = b, a
    if g.int_constant(b) != -1 or g.int_constant(lhs) is not None:
        return None
    shift = 0
    if folded := _shifted(a):
        a, shift = folded
    return _instruction(
        ctx, _INVERTED[kind][int(_width(rhs) == 64)], lhs, a, shift=shift
    )


_ADDITIONS = (I_Add, I_PtrAdd)


def _arithmetic(
    ctx: Context,
    kind: OperationName,
    lhs: Value,
    rhs: Value,
    number: int,
) -> Value | None:
    width = _width(lhs)
    x = int(width == 64)
    magnitude = abs(number)
    add = (kind is I_Add) == (number >= 0)
    name = _IMM[I_Add if add else I_Sub][x]
    if magnitude < 4096:
        return _instruction(ctx, name, lhs, imm=magnitude, shift=0)
    if magnitude < 1 << 24 and not magnitude & 4095:
        return _instruction(ctx, name, lhs, imm=magnitude >> 12, shift=12)
    # LLVM's splitAddSubImm asks for one use. Additions of the constant to
    # the same base count as one: they merge, as constant addresses of one
    # global, all built in the entry block, do.
    if len(rhs.uses) != 1 and not all(
        isinstance(use, OpOperand)
        and use.owner.name in _ADDITIONS
        and any(operand.value is lhs for operand in use.owner.operands)
        for use in rhs.uses
    ):
        return None
    # LLVM's splitAddSubImm: check the positive magnitude at the
    # instruction width, before considering the W form of a constant.
    if magnitude < 1 << 24 and len(materialize(magnitude, width)) > 1:
        high = _instruction(ctx, name, lhs, imm=magnitude >> 12, shift=12)
        return _instruction(ctx, name, high, imm=magnitude & 4095, shift=0)
    # LLVM canonicalizes subtraction to addition. Keep the cheaper
    # materialization if negating changes its length.
    cost = len(materialize(number, _move_width(number, width)))
    inverse = len(materialize(-number, _move_width(-number, width)))
    if inverse < cost or (inverse == cost and kind is I_Sub):
        other = I_Add if kind is I_Sub else I_Sub
        return _instruction(
            ctx, _REG[other][x], lhs, _materialize(ctx, -number, width), shift=0
        )
    return None


def _logical(
    ctx: Context, kind: OperationName, lhs: Value, rhs: Value, number: int
) -> Value | None:
    width = _width(lhs)
    x = int(width == 64)
    if kind is I_Xor and number == -1:
        return _instruction(ctx, I_ORNXrs if x else I_ORNWrs, None, lhs, shift=0)
    name = _IMM[kind][x]
    mask = (1 << width) - 1
    bits = number & mask
    if kind is I_And and len(lhs.uses) == 1 and (pair := left_shift(lhs)):
        source, left = pair
        # UBFIZ wraps the low field up by left. The bits below it were
        # already zero, so the mask there does not matter.
        field = (number & ((1 << _bits(lhs)) - 1)) >> left
        if field and not field & (field + 1):
            name = I_UBFMWri if width == 32 else I_UBFMXri
            return _instruction(
                ctx, name, source, immr=(-left) % width, imms=field.bit_length() - 1
            )
    if (
        kind is I_And
        and bits
        and not bits & (bits + 1)
        and lhs.owner.name in (I_LShr, I_AShr)
        and len(lhs.uses) == 1
    ):
        source, amount = g.data_inputs(g.operation(lhs))
        start = g.int_constant(amount)
        # Do not include sign fill in an unsigned field.
        if start is not None and 0 <= start <= _bits(lhs) - bits.bit_length():
            name = I_UBFMWri if width == 32 else I_UBFMXri
            return _instruction(
                ctx, name, source, immr=start, imms=start + bits.bit_length() - 1
            )
    if (imm := encode_logical(bits, width)) is not None:
        return _instruction(ctx, name, lhs, imm=imm)
    if len(rhs.uses) != 1 or len(materialize(bits, width)) == 1:
        return None
    # LLVM splitBitmaskImm and splitDisjointBitmaskImm. AND first
    # keeps the entire span, then clears its holes. OR and XOR first
    # take the lowest run of ones, then the remaining disjoint bits.
    low = bits & -bits
    if kind is I_And:
        first = (1 << bits.bit_length()) - low
        second = bits | (mask ^ first)
    else:
        first = bits & ~(bits + low)
        second = bits ^ first
    a = encode_logical(first, width)
    b = encode_logical(second, width)
    if a is None or b is None:
        return None
    tmp = _instruction(ctx, name, lhs, imm=a)
    return _instruction(ctx, name, tmp, imm=b)


def _constant_mask(value: Value) -> tuple[Value, int] | None:
    """An AND of a variable with a constant: the variable and the mask at
    the value's width."""
    if not g.matches(value, I_And):
        return None
    source, mask = g.data_inputs(g.operation(value))
    number = g.int_constant(mask)
    if number is None:
        source, mask = mask, source
        number = g.int_constant(mask)
    if number is None or g.int_constant(source) is not None:
        return None
    return source, number & ((1 << _bits(value)) - 1)


def _run(mask: int) -> tuple[int, int] | None:
    """The lowest bit and the length of a contiguous run of ones."""
    if not mask:
        return None
    low = mask & -mask
    if (mask + low) & mask:
        return None
    return low.bit_length() - 1, (mask // low).bit_length()


def _right_shift(value: Value) -> tuple[Value, int] | None:
    """A logical right shift by a constant: its source and amount."""
    if not g.matches(value, I_LShr):
        return None
    source, amount = g.data_inputs(g.operation(value))
    n = g.int_constant(amount)
    if n is None or not 0 < n < _bits(value):
        return None
    return source, n


def _field(
    value: Value, lsb: int, size: int, width: int
) -> tuple[Value, int, int, int, int] | None:
    """How BFM takes exactly the bits of `value`, which leaves bits lsb to
    lsb + size - 1 and clears all others: the register whose field it
    inserts, its immr and imms, the right shift that must bring the field
    down first (0 for none), and the instructions that die with `value`
    (none where it has other readers, or where it folds into ORR as a
    shifted operand)."""
    insert = (-lsb) % width, size - 1
    once = int(len(value.uses) == 1)
    if (masked := _constant_mask(value)) is not None:
        source, mask = masked
        if mask != ((1 << size) - 1) << lsb:
            return None
        if lsb == 0 and (shifted := _right_shift(source)) is not None:
            # UBFX then ORR: BFXIL of the shifted field.
            inner, n = shifted
            if n + size <= width:
                return inner, n, n + size - 1, 0, once
        if lsb and (pair := left_shift(source)) and pair[1] == lsb:
            return pair[0], *insert, 0, once
        if lsb == 0:
            return source, 0, size - 1, 0, once
        return source, *insert, lsb, once
    if (pair := left_shift(value)) and pair[1] == lsb and lsb:
        inner = pair[0]
        low = _low_field(inner)
        if low is not None and min(low[1], width - lsb) == size:
            # UBFIZ then ORR.
            return low[0], *insert, 0, once
        if lsb + size == width:
            return inner, *insert, 0, 0
        return None
    if lsb == 0 and (shifted := _right_shift(value)) is not None:
        inner, n = shifted
        if n + size == width:
            return inner, n, width - 1, 0, 0
    return None


def _field_mask(value: Value, width: int) -> int:
    """The bits an AND with a run of ones, a left shift or a logical right
    shift by a constant can leave set (0 for another value)."""
    full = (1 << width) - 1
    if (masked := _constant_mask(value)) is not None:
        return masked[1] if _run(masked[1]) else 0
    if (pair := left_shift(value)) and 0 < pair[1] < width:
        low = _low_field(pair[0])
        return ((1 << low[1]) - 1 if low else full) << pair[1] & full
    if (shifted := _right_shift(value)) is not None:
        return full >> shifted[1]
    return 0


def _carried(result: Value, source: Value) -> bool:
    """Whether `source` is a block argument that `result` is passed to on
    an edge: an accumulator, whose register the loop keeps, so that tying
    `result` to another register costs a copy on the back edge."""
    if not isinstance(source.owner, Block):
        return False
    return any(
        isinstance(use, BlockEdgeOperand)
        and use.owner.dest.arguments[use.number] is source
        for use in result.uses
    )


def _bit_field_insert(
    ctx: Context, result: Value, lhs: Value, rhs: Value
) -> Value | None:
    """BFM for `k | v` where `v` holds exactly the field F of some register
    and `k` is clear in F, as llc's BFI and BFXIL: the operands are
    disjoint, so OR, ADD and XOR are the same. `k` is an AND of `a` with
    the complement of F, where BFM inserts into `a` and the AND dies
    unless other readers keep it, or any value known clear in F. BFM
    replaces ORR and what `v` takes; it ties the register it inserts into,
    which costs a copy where that lives on, and takes two cycles on
    Neoverse V2 where AND and ORR take one each. It is chosen only where
    it takes fewer instructions, so a field inserted with a shift into a
    value already clear there, two instructions either way, stays ORR,
    and so does a field of an accumulator the result is carried back to
    (doc/aarch64_isel.md)."""
    width = _width(lhs)
    if _bits(lhs) != width:
        return None
    full = (1 << width) - 1
    best = None
    for kept, inserted in ((lhs, rhs), (rhs, lhs)):
        mask = _field_mask(inserted, width)
        run = _run(mask)
        if run is None:
            continue
        field = _field(inserted, *run, width)
        if field is None:
            continue
        source, immr, imms, shift, alone = field
        if _carried(result, source):
            continue
        masked = _constant_mask(kept)
        if masked is not None and masked[1] == full & ~mask:
            # Insert into the AND's source; the AND dies with ORR, unless
            # other readers keep it.
            target, old = masked[0], 1 + int(len(kept.uses) == 1) + alone
        elif g.int_constant(kept) is not None:
            # ORR takes it as an immediate; BFM needs it in a register.
            continue
        else:
            known = known_bits(kept)
            if known is None or known.zero & mask != mask:
                continue
            target, old = kept, 1 + alone
        new = 1 + int(shift > 0) + int(len(target.uses) > 1)
        if target is kept and len(kept.uses) == 1 and _shifted(kept):
            # A shift ORR took as its shifted operand needs its own LSL.
            new += 1
        if new < old and (best is None or old - new > best[0]):
            best = old - new, target, source, immr, imms, shift
    if best is None:
        return None
    _, target, source, immr, imms, shift = best
    x = int(width == 64)
    if shift:
        name = I_UBFMXri if x else I_UBFMWri
        source = _instruction(ctx, name, source, immr=shift, imms=width - 1)
    return _instruction(
        ctx, I_BFMXri if x else I_BFMWri, target, source, immr=immr, imms=imms
    )


def _accumulate(
    ctx: Context, accumulator: Value, product: Value, subtract: bool
) -> Value | None:
    if not g.matches(product, I_Mul) or len(product.uses) != 1:
        return None
    lhs, rhs = g.data_inputs(g.operation(product))
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    number = g.int_constant(rhs)
    if number is not None:
        # Preserve shifted operands. Like LLVM, reserve even non-power
        # factors for MADD/MSUB when the product can be accumulated.
        if number == 0 or number.bit_count() == 1:
            return None
        if number & 1:
            # Fold the shift into the add instead of shifting the minuend
            # of a subtraction. For 3 the product already takes one ADD.
            if (
                number > 3
                and (number + 1).bit_count() == 1
                and g.int_constant(accumulator) is None
            ):
                shift = number.bit_length()
                x = int(_width(product) == 64)
                sub, add = _REG[I_Sub][x], _REG[I_Add][x]
                if subtract:
                    neg = _instruction(ctx, sub, lhs, lhs, shift=shift)
                    return _instruction(ctx, add, accumulator, neg, shift=0)
                diff = _instruction(ctx, sub, accumulator, lhs, shift=0)
                return _instruction(ctx, add, diff, lhs, shift=shift)
            if (number - 1).bit_count() == 1 or (number + 1).bit_count() == 1:
                return None
            if _fast_product(number) is not None:
                return None
    if _width(product) == 64 and (long := _long_factors(lhs, rhs, subtract=subtract)):
        name, lhs, rhs = long
    elif subtract:
        name = I_MSUBWrrr if _width(product) == 32 else I_MSUBXrrr
    else:
        name = I_MADDWrrr if _width(product) == 32 else I_MADDXrrr
    addend = None if g.int_constant(accumulator) == 0 else accumulator
    return _instruction(ctx, name, lhs, rhs, addend)


_LO = 3


_HS = 2


def _carry_operands(
    base: Value, kind: OperationName, cond: int, decrement: bool
) -> tuple[Value, Value] | None:
    """The operands of ADC for `(x + y) + c` where `c` is true on HS (C
    set), or of SBC for `(x - y) - b` where `b` is true on LO (C clear):
    the inner sum or difference of two registers with no other reader."""
    wanted = (I_Add, _HS, False) if kind is I_Add else (I_Sub, _LO, True)
    if (kind, cond, decrement) != wanted or len(base.uses) != 1:
        return None
    if not g.matches(base, kind):
        return None
    x, y = g.data_inputs(g.operation(base))
    if g.int_constant(x) is not None or g.int_constant(y) is not None:
        return None
    return x, y


def _increment(ctx: Context, op: Operation, lhs: Value, rhs: Value) -> Value | None:
    # A true comparison adds one as a zero extension, or subtracts
    # minus one as a sign extension. CSINC increments its false arm.
    # Subtracting one as a zero extension or adding minus one as a sign
    # extension is SBC from zero where the condition is a borrow (LO),
    # else CSET and SUB.
    for extension, decrement in ((I_ZExt, False), (I_SExt, True)):
        if op.name is I_Sub:
            decrement = not decrement
            names = ((lhs, rhs),)
        else:
            names = ((lhs, rhs), (rhs, lhs))
        for base, count in names:
            if not g.matches(count, extension) or len(count.uses) != 1:
                continue
            (test,) = g.data_inputs(g.operation(count))
            condition = _local_condition(ctx, test, op.block)
            if condition is None:
                return None
            flags, cond = condition
            x = int(_width(base) == 64)
            if (pair := _carry_operands(base, op.name, cond, decrement)) is not None:
                # ADC adds C to a sum, SBC takes a clear C from a difference.
                name = (I_ADCWr, I_ADCXr) if op.name is I_Add else (I_SBCWr, I_SBCXr)
                return _instruction(ctx, name[x], *pair, flags)
            if not decrement:
                name = (I_CSINCWr, I_CSINCXr)[x]
                return _instruction(ctx, name, base, base, flags, cond=cond ^ 1)
            if cond == _LO:
                return _instruction(ctx, (I_SBCWr, I_SBCXr)[x], base, None, flags)
            one = _instruction(
                ctx, (I_CSINCWr, I_CSINCXr)[x], None, None, flags, cond=cond ^ 1
            )
            return _instruction(ctx, _REG[I_Sub][x], base, one, shift=0)
    return None


def _far_symbol(ctx: Context, op: Operation) -> PageReference | None:
    """A global plus an offset that one ADD does not encode, taken as ADRP
    and ADD of symbol+offset: two instructions, where two ADDs off the
    global's address need that address, and a constant in a register
    three (doc/aarch64_isel.md, "Global addresses")."""
    offset = g.int_constant(op.operands[1].value)
    if offset is None or offset < 4096 or (not offset & 4095 and offset < 1 << 24):
        return None
    # Another offset of the global on the same 4 KiB shares the high ADD,
    # after which each costs one instruction.
    base = op.operands[0].value
    for use in base.uses:
        if not isinstance(use, OpOperand):
            continue
        other = use.owner
        if other is op or other.name is not I_PtrAdd:
            continue
        other_offset = g.int_constant(other.operands[1].value)
        if (
            other_offset is not None
            and other_offset != offset
            and other_offset >> 12 == offset >> 12
        ):
            return None
    return offset_reference(ctx, op.results[0])


def _binary(ctx: Context, op: Operation) -> Value:
    if (pair := _conditional_compare(ctx, op.results[0], op.block)) is not None:
        flags, cond = pair
        return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)
    if op.name is I_PtrAdd and (pages := direct_page(ctx, op.results[0], 1)):
        ref = pages[1]
        page = _instruction(ctx, I_ADRP, label=ref)
        return _instruction(ctx, I_ADDXri, page, imm=ref, shift=0)
    if op.name is I_PtrAdd and (ref := _far_symbol(ctx, op)) is not None:
        page = _instruction(ctx, I_ADRP, label=ref)
        return _instruction(ctx, I_ADDXri, page, imm=ref, shift=0)
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    x = int(width == 64)
    kind = I_Add if op.name is I_PtrAdd else op.name
    if op.name in (I_Add, I_Sub) and (bit := _sibling_overflow_bit(op)):
        return _overflow_result(ctx, bit)
    if op.name in (I_Or, I_Add, I_Xor) and (
        inserted := _bit_field_insert(ctx, op.results[0], lhs, rhs)
    ):
        return inserted
    if kind in (I_Add, I_Sub):
        combined = _accumulate(ctx, lhs, rhs, kind is I_Sub)
        if combined is None and kind is I_Add:
            combined = _accumulate(ctx, rhs, lhs, False)
        if combined is not None:
            return combined
        if increment := _increment(ctx, op, lhs, rhs):
            return increment
    if kind is not I_Sub and g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    if (number := g.int_constant(rhs)) is not None:
        if kind in (I_Add, I_Sub):
            result = _arithmetic(ctx, kind, lhs, rhs, number)
        else:
            result = _logical(ctx, kind, lhs, rhs, number)
        if result is not None:
            return result
    elif kind in (I_Add, I_Sub) and g.int_constant(lhs) is None:
        extended = _extended(rhs)
        if extended is None and kind is I_Add:
            extended = _extended(lhs)
            if extended is not None:
                lhs = rhs
        if extended is not None:
            source, extend = extended
            forms = (I_ADDWrx, I_ADDXrx) if kind is I_Add else (I_SUBWrx, I_SUBXrx)
            return _instruction(ctx, forms[x], lhs, source, extend=extend)
    if kind in _INVERTED:
        rotated = _rotated(ctx, kind, lhs, rhs) or _rotated(ctx, kind, rhs, lhs)
        if rotated is None:
            rotated = _inverted(ctx, kind, lhs, rhs) or _inverted(ctx, kind, rhs, lhs)
        if rotated is not None:
            return rotated
    name = _REG[kind][x]
    shift = 0
    if folded := _shifted(rhs):
        rhs, shift = folded
    elif kind is not I_Sub and (folded := _shifted(lhs)):
        lhs = rhs
        rhs, shift = folded
    return _instruction(
        ctx,
        name,
        None if kind is I_Sub and g.int_constant(lhs) == 0 else lhs,
        rhs,
        shift=shift,
    )


def _lossless_truncation(op: Operation, source: Value) -> Value | None:
    """The value truncated to `source`, when extending `source` back to
    that value's type gives it again: its bits above the narrow width are
    known zero for a zext, copies of the narrow sign bit for a sext. Then
    the extension needs no instruction, where LLVM's DAG drops the mask
    through known bits; strength reduction writes (n >> 3) << 3 as
    zext (trunc (lshr n, 3) to i61)."""
    if source.owner.name is not I_Trunc:
        return None
    (value,) = g.data_inputs(g.operation(source))
    # The same MIR type, declared extensions of the carrier included.
    if value.type != op.results[0].type:
        return None
    wide = g.integer_bits(value)
    narrow = g.integer_bits(source)
    if op.name is I_ZExt:
        known = known_bits(value)
        high = ((1 << wide) - 1) & ~((1 << narrow) - 1)
        return value if known is not None and known.zero & high == high else None
    return value if num_sign_bits(value) > wide - narrow else None


def _cast(ctx: Context, op: Operation) -> Value | Forward:
    (source,) = g.data_inputs(op)
    dest = op.results[0]
    if vector_width(dest):
        # Pointer pairs and v2i64 have identical lanes.
        return Forward(source)
    if op.name is I_SExt and (lane := sign_extended_lane(ctx, source, _width(dest))):
        return lane
    if op.name is I_ZExt and _clears_high_bits(ctx, source):
        return Forward(source)
    if op.name in (I_ZExt, I_SExt) and (kept := _lossless_truncation(op, source)):
        return Forward(kept)
    if op.name in (I_Trunc, I_PtrToAddr, I_PtrToInt):
        return Forward(source)
    if op.name is I_IntToPtr and _bits(source) == 64:
        return Forward(source)
    # Truncation does not write W. Incoming arguments, call results and
    # outputs of inline assembly have unspecified high bits. Every other i32
    # definition writes W.
    if op.name in (I_ZExt, I_IntToPtr) and g.integer_bits(source) == 32:
        if _writes_w(source):
            return Forward(source)
        return _instruction(ctx, I_ORRWrs, None, source, shift=0)
    bits = g.integer_bits(source)
    signed = op.name is I_SExt
    if _holds_extension(ctx, source, bits, _width(dest), signed):
        return Forward(source)
    return _extend(ctx, source, bits, _width(dest), signed)


def _bit_test(ctx: Context, op: Operation) -> Value:
    """Put the indexed bit in bit zero of the i1 carrier for TBZ or TBNZ."""
    mask, index = g.data_inputs(op)
    width = _width(mask)
    shift = _SHIFT[I_LShr][int(width == 64)]
    return _instruction(ctx, shift, mask, _shift_count(index, width))


def _low_field(value: Value) -> tuple[Value, int] | None:
    """An AND of a low mask read by nothing else: its source and the
    mask's width."""
    if not g.matches(value, I_And) or len(value.uses) != 1:
        return None
    source, mask = g.data_inputs(g.operation(value))
    number = g.int_constant(mask)
    if number is None:
        source, mask = mask, source
        number = g.int_constant(mask)
    if number is None or g.int_constant(source) is not None:
        return None
    number &= (1 << _bits(value)) - 1
    if not number or number & (number + 1):
        return None
    return source, number.bit_length()


def _shift_left(ctx: Context, value: Value, width: int, n: int) -> Value:
    """`value` shifted left by `n`: UBFIZ of a masked low field, SBFIZ of
    a sign extension read by nothing else, as llc's; LSL of the extended
    value itself where no bit of the extension is left."""
    if not n:
        return _lsl(ctx, value, width, n)
    if (field := _low_field(value)) is not None and field[1]:
        source, size = field
        size = min(size, width - n)
        name = I_UBFMWri if width == 32 else I_UBFMXri
        return _instruction(ctx, name, source, immr=(-n) % width, imms=size - 1)
    if (extended := _dying_sign_extension(ctx, value, width, n)) is not None:
        source, size = extended
        if width - n <= size:
            return _lsl(ctx, source, width, n)
        name = I_SBFMWri if width == 32 else I_SBFMXri
        return _instruction(ctx, name, source, immr=(-n) % width, imms=size - 1)
    return _lsl(ctx, value, width, n)


def _shifted_by(value: Value, n: int) -> bool:
    """Whether a reader of `value` shifts it left by `n`."""
    return any(
        isinstance(use, OpOperand)
        and use.owner.results
        and left_shift(use.owner.results[0]) == (value, n)
        for use in value.uses
    )


def _dying_sign_extension(
    ctx: Context, value: Value, width: int, n: int
) -> tuple[Value, int] | None:
    """A sign extension read by nothing else that takes an instruction of
    its own: its source and the source's width. One the carrier already
    holds, or a load gives as LDRSW, costs nothing, and SBFIZ would only
    replace LSL. One with a twin stays: another extension of the same
    source with other readers, which stays SXTW, shifted left by `n` too."""
    if not g.matches(value, I_SExt) or len(value.uses) != 1:
        return None
    (source,) = g.data_inputs(g.operation(value))
    if g.matches(source, I_Load):
        return None
    for use in source.uses:
        if not isinstance(use, OpOperand) or use.owner.name is not I_SExt:
            continue
        twin = use.owner.results[0]
        if (
            twin is not value
            and twin.type == value.type
            and len(twin.uses) > 1
            and _shifted_by(twin, n)
        ):
            # Another extension of the source, kept by other readers and
            # shifted alike, shares SXTW and LSL with this one after CSE,
            # where SBFIZ would keep the source alive beside them.
            return None
    bits = g.integer_bits(source)
    if bits >= width or _holds_extension(ctx, source, bits, width, True):
        return None
    if sign_extended_lane(ctx, source, width) is not None:
        return None
    return source, bits


def _shift(ctx: Context, op: Operation) -> Value:
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    bits = g.integer_bits(lhs)
    signed = op.name is I_AShr
    n = g.int_constant(rhs)
    if n is None:
        # W shifts read five bits. Above a narrower logical amount the
        # register can hold anything, even for a defined LLVM shift.
        if bits < 5:
            rhs = _extend(ctx, rhs, bits, width, False)
        else:
            rhs = _shift_count(rhs, width)
        if bits < width and op.name is not I_Shl:
            lhs = _extend(ctx, lhs, bits, width, signed)
        return _instruction(ctx, _SHIFT[op.name][int(width == 64)], lhs, rhs)
    n %= width
    if signed:
        name = I_SBFMWri if width == 32 else I_SBFMXri
    else:
        name = I_UBFMWri if width == 32 else I_UBFMXri
    if op.name is I_Shl:
        return _shift_left(ctx, lhs, width, n)
    if len(lhs.uses) == 1 and n < bits and (pair := left_shift(lhs)):
        source, left = pair
        # A wrapped rotation inserts the field above zero low bits.
        return _instruction(
            ctx, name, source, immr=(n - left) % width, imms=bits - 1 - left
        )
    return _instruction(ctx, name, lhs, immr=n, imms=bits - 1)


_UNARY = ("bitreverse", "bswap", "ctlz", "cttz", "abs")


def _variable_funnel(
    ctx: Context, high: Value, low: Value, count: Value, left: bool
) -> Value:
    """Register shifts use count modulo width. The other half needs
    width - count, including a full-width shift for zero. Shift once by
    one, then by ~count, whose low bits give width - 1 - count.
    """
    width = _width(high)
    count = _shift_count(count, width)
    x = int(width == 64)
    if high is low:
        if left:
            count = _instruction(ctx, _REG[I_Sub][x], None, count, shift=0)
        return _instruction(ctx, I_RORVXr if x else I_RORVWr, high, count)
    inverse = _instruction(ctx, I_ORNWrs, None, count, shift=0)
    if left:
        low = _instruction(
            ctx, I_UBFMXri if x else I_UBFMWri, low, immr=1, imms=width - 1
        )
    else:
        high = _lsl(ctx, high, width, 1)
    upper = _instruction(ctx, _SHIFT[I_Shl][x], high, count if left else inverse)
    lower = _instruction(ctx, _SHIFT[I_LShr][x], low, inverse if left else count)
    return _instruction(ctx, _REG[I_Or][x], upper, lower, shift=0)


def _builtin(ctx: Context, op: Operation) -> Value | Forward:
    if instruction := float_intrinsic(op):
        return _instruction(ctx, instruction, *g.call_arguments(op))
    if is_copysign(op):
        return float_copysign(ctx, op)
    if saturating_conversion(op) is not None:
        return float_saturating(ctx, op)
    if rounding_conversion(op) is not None:
        return float_rounding_conversion(ctx, op)
    if form := reduction(op):
        return horizontal(ctx, g.call_arguments(op)[0], *form)
    if bits := funnel_width(op):
        return vector_funnel(ctx, op, bits)
    if instruction := vector_builtin(op):
        if (product := widening_product(ctx, op, instruction)) is not None:
            return product
        # ABS chooses the wrapping result for INT_MIN even where the
        # intrinsic permits poison, CLZ the width for zero lanes. Their
        # second argument is an immarg.
        args = g.call_arguments(op)
        if op.props(BuiltinCallProperties).callee_name.startswith(
            ("llvm.abs.", "llvm.ctlz.", "llvm.cttz.")
        ):
            args = args[:1]
        for reverse in reversed_lanes(op):
            args = [_instruction(ctx, reverse, args[0])]
        result = _instruction(ctx, instruction, *args)
        if reverse := lane_byte_order(op):
            result = _instruction(ctx, reverse, result)
        return result
    if crc := CRC32.get(op.props(BuiltinCallProperties).callee_name):
        return _instruction(ctx, crc, *g.call_arguments(op))
    if _overflow_bit(op.results[0]) is not None:
        flags, cond = _overflow_flags(ctx, op)
        return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)
    if funnel := native_funnel(op):
        high, low, n = funnel
        if isinstance(n, Value):
            left = op.props(BuiltinCallProperties).callee_name.startswith("llvm.fshl.")
            return _variable_funnel(ctx, high, low, n, left)
        name = I_EXTRWrri if _width(high) == 32 else I_EXTRXrri
        return _instruction(ctx, name, high, low, imm=n)
    kind = op.props(BuiltinCallProperties).callee_name.split(".")[1]
    arg = g.call_arguments(op)[0]
    width = _width(arg)
    bits = _bits(arg)
    word = width == 32
    if kind == "abs":
        if bits < width:
            arg = _extend(ctx, arg, bits, width, True)
        flags = _compare_imm(ctx, arg, 0, width)
        assert flags is not None
        return _instruction(
            ctx,
            I_CSNEGWr if word else I_CSNEGXr,
            arg,
            arg,
            flags,
            cond=_CONDITIONS[Predicate.SGE],
        )
    if kind in ("ctlz", "cttz"):
        if bits < width:
            # A sentinel just past the field caps the count even for zero.
            if kind == "ctlz":
                shift = I_UBFMWri if word else I_UBFMXri
                arg = _instruction(ctx, shift, arg, immr=bits, imms=bits - 1)
            sentinel = bits if kind == "cttz" else width - bits - 1
            imm = encode_logical(1 << sentinel, width)
            assert imm is not None
            arg = _instruction(ctx, I_ORRWri if word else I_ORRXri, arg, imm=imm)
        if kind == "cttz":
            arg = _instruction(ctx, I_RBITWr if word else I_RBITXr, arg)
        return _instruction(ctx, I_CLZWr if word else I_CLZXr, arg)
    return _reverse(ctx, arg, kind == "bswap")


def _reverse(ctx: Context, arg: Value, bytes_only: bool) -> Value:
    width = _width(arg)
    bits = _bits(arg)
    word = width == 32
    if bytes_only:
        if bits == 16:
            return _instruction(ctx, I_REV16Wr, arg)
        name = I_REVWr if word else I_REVXr
    else:
        name = I_RBITWr if word else I_RBITXr
    result = _instruction(ctx, name, arg)
    if bits == width:
        return result
    # Only the high bits came from the declared low bits of the source.
    shift = I_UBFMWri if width == 32 else I_UBFMXri
    return _instruction(ctx, shift, result, immr=width - bits, imms=width - 1)


def _fast_product(number: int) -> tuple[OperationName, int, int, bool] | None:
    """Two shifted ALU operations. V2 has ALULSLFast up to four places.

    The final flag says to use the intermediate as both inputs of the
    second operation. Otherwise the first input is the original value.
    """
    if number <= 1 or not number & 1:
        return None
    # (1 + 2^m) * (1 + 2^n).
    for m in range(1, 5):
        factor, rest = divmod(number, (1 << m) + 1)
        if rest == 0 and 3 <= factor <= 17 and (factor - 1).bit_count() == 1:
            return I_Add, m, factor.bit_length() - 1, True
    # 1 + (1 + 2^m) * 2^n or 1 - (1 - 2^m) * 2^n.
    delta = number - 1
    n = (delta & -delta).bit_length() - 1
    if n <= 4:
        factor = delta >> n
        for kind, power in ((I_Add, factor - 1), (I_Sub, factor + 1)):
            if power <= 16 and power.bit_count() == 1:
                return kind, power.bit_length() - 1, n, False
    return None


def _constant_product(ctx: Context, value: Value, number: int) -> Value | None:
    """Decompose a scalar multiply as in AArch64 performMulCombine."""
    width = _width(value)
    add = _REG[I_Add][int(width == 64)]
    sub = _REG[I_Sub][int(width == 64)]
    if number == 0:
        return _materialize(ctx, 0, width)
    magnitude = abs(number)
    low = (magnitude & -magnitude).bit_length() - 1
    odd = magnitude >> low
    # (2^n + 1) << low. For negative factors prefer a difference
    # where possible, e.g. -3*x is x - (x << 2).
    if number > 0 and (odd - 1).bit_count() == 1:
        total = _instruction(ctx, add, value, value, shift=odd.bit_length() - 1)
        return _lsl(ctx, total, width, low) if low else total
    # (2^n - 1) << low. SUB can shift only the subtrahend.
    if (odd + 1).bit_count() == 1:
        high = odd.bit_length() + low
        if number > 0:
            return _instruction(
                ctx, sub, _lsl(ctx, value, width, high), value, shift=low
            )
        lhs = _lsl(ctx, value, width, low) if low else value
        return _instruction(ctx, sub, lhs, value, shift=high)
    if number < 0 and (magnitude - 1).bit_count() == 1:
        total = _instruction(ctx, add, value, value, shift=magnitude.bit_length() - 1)
        return _instruction(ctx, sub, None, total, shift=0)
    if plan := _fast_product(number):
        kind, m, n, reuse = plan
        name = _REG[kind][int(width == 64)]
        part = _instruction(ctx, name, value, value, shift=m)
        return _instruction(ctx, name, part if reuse else value, part, shift=n)
    return None


def _multiply(ctx: Context, op: Operation) -> Value:
    width = _width(op.results[0])
    if shifted := left_shift(op.results[0]):
        source, amount = shifted
        return _shift_left(ctx, source, width, amount)
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    number = g.int_constant(rhs)
    if number is not None and number < 0 and number.bit_count() == 1:
        sub = I_SUBWrs if width == 32 else I_SUBXrs
        return _instruction(ctx, sub, None, lhs, shift=number.bit_length() - 1)
    if number is not None and (product := _constant_product(ctx, lhs, number)):
        return product
    if width == 64 and (long := _long_factors(lhs, rhs)):
        return _instruction(ctx, *long, None)
    return _instruction(
        ctx, I_MADDWrrr if _width(lhs) == 32 else I_MADDXrrr, lhs, rhs, None
    )


def _long_factors(
    lhs: Value, rhs: Value, *, subtract: bool = False
) -> tuple[MIOperationName, Value, Value] | None:
    """UMADDL or SMADDL (UMSUBL or SMSUBL to subtract) of the W registers
    of two 64-bit factors that fit 32 bits the same way, by known leading
    zeros or sign bits as llc's SelectionDAG sees them, not by their shape;
    None for a constant factor."""
    if g.int_constant(lhs) is not None or g.int_constant(rhs) is not None:
        return None
    for signed in (False, True):
        a, b = _word_factor(lhs, signed), _word_factor(rhs, signed)
        if a is not None and b is not None:
            if signed:
                return (I_SMSUBLrrr if subtract else I_SMADDLrrr), a, b
            return (I_UMSUBLrrr if subtract else I_UMADDLrrr), a, b
    return None


def _word_factor(value: Value, signed: bool) -> Value | None:
    """What a long multiply reads the W register of for a 64-bit factor
    that fits 32 bits: the source of an extension of a word or of an AND
    with 0xFFFFFFFF, as llc, which other readers may keep, else the
    factor."""
    if g.matches(value, I_SExt if signed else I_ZExt):
        (source,) = g.data_inputs(g.operation(value))
        if g.integer_bits(source) == 32:
            return source
    if signed:
        return value if num_sign_bits(value) > 32 else None
    if g.matches(value, I_And):
        source, mask = g.data_inputs(g.operation(value))
        if g.int_constant(source) is not None:
            source, mask = mask, source
        if g.int_constant(mask) == 0xFFFF_FFFF:
            return source
    known = known_bits(value)
    return value if known is not None and known.zero >> 32 == (1 << 32) - 1 else None


_DIVISION = (I_SDiv, I_UDiv, I_SRem, I_URem)


_LSR = 64
_ASR = 128
# Condition codes of CSEL and friends.
_EQ = 0
_MI = 4
_PL = 5


def _right(
    ctx: Context, value: Value, amount: int, width: int, *, signed: bool
) -> Value:
    """An immediate right shift; none for zero."""
    if amount == 0:
        return value
    if signed:
        name = I_SBFMWri if width == 32 else I_SBFMXri
    else:
        name = I_UBFMWri if width == 32 else I_UBFMXri
    return _instruction(ctx, name, value, immr=amount, imms=width - 1)


def _plus(ctx: Context, a: Value | None, b: Value, width: int, shift: int = 0) -> Value:
    """`a + (b shifted)`, `shift` coded as the shifted-register forms read it."""
    return _instruction(ctx, I_ADDWrs if width == 32 else I_ADDXrs, a, b, shift=shift)


def _minus(
    ctx: Context, a: Value | None, b: Value, width: int, shift: int = 0
) -> Value:
    return _instruction(ctx, I_SUBWrs if width == 32 else I_SUBXrs, a, b, shift=shift)


def _masked(ctx: Context, value: Value, mask: int, width: int) -> Value:
    encoded = encode_logical(mask, width)
    assert encoded is not None
    return _instruction(ctx, I_ANDWri if width == 32 else I_ANDXri, value, imm=encoded)


def _remainder(
    ctx: Context, x: Value, quotient: Value, divisor: int, width: int
) -> Value:
    """`x - quotient * divisor` modulo 2^width in llc's forms: one shifted
    ADD or SUB of the quotient for a factor of `±2^n ± 1` (`x % 7` is
    `x + (q - (q << 3))`, `x % -7` is `(x - q) + (q << 3)`), llc's two
    shifted operations for other odd factors, MSUB otherwise."""
    half = 1 << (width - 1)
    factor = (divisor + half) % (1 << width) - half
    magnitude = abs(factor)
    n = magnitude.bit_length() - 1
    if magnitude == 1:
        return (_minus if factor > 0 else _plus)(ctx, x, quotient, width)
    if magnitude == 1 << n:
        return (_minus if factor > 0 else _plus)(ctx, x, quotient, width, n)
    if magnitude == (1 << n) + 1:
        product = _plus(ctx, quotient, quotient, width, n)
        return (_minus if factor > 0 else _plus)(ctx, x, product, width)
    if magnitude == (1 << (n + 1)) - 1:
        if factor > 0:
            return _plus(ctx, x, _minus(ctx, quotient, quotient, width, n + 1), width)
        return _plus(ctx, _minus(ctx, x, quotient, width), quotient, width, n + 1)
    if factor > 0 and (plan := _fast_product(magnitude)):
        kind, m, k, reuse = plan
        name = _REG[kind][int(width == 64)]
        part = _instruction(ctx, name, quotient, quotient, shift=m)
        product = _instruction(ctx, name, part if reuse else quotient, part, shift=k)
        return (_minus if factor > 0 else _plus)(ctx, x, product, width)
    msub = I_MSUBWrrr if width == 32 else I_MSUBXrrr
    return _instruction(
        ctx, msub, quotient, _materialize(ctx, factor % (1 << width), width), x
    )


def _signed_power_of_two(
    ctx: Context, x: Value, divisor: int, width: int, *, remainder: bool
) -> Value:
    """`x / ±2^k` and `x % ±2^k` for a sign-extended `x`, as llc's
    BuildSDIVPow2 for AArch64: the dividend biased by `2^k - 1` where it is
    negative, chosen by CSEL on its sign, then an arithmetic shift."""
    k = abs(divisor).bit_length() - 1
    mask = (1 << k) - 1
    if remainder:
        if k == 1:
            # The low bit, negated for a negative dividend.
            low = _masked(ctx, x, 1, width)
            flags = _compare_imm(ctx, x, 0, width)
            assert flags is not None
            name = I_CSNEGWr if width == 32 else I_CSNEGXr
            return _instruction(ctx, name, low, low, flags, cond=_PL)
        # The low bits of x where -x is negative, else those of -x negated.
        negs = I_SUBSWrs if width == 32 else I_SUBSXrs
        negated = _instruction(ctx, negs, None, x, shift=0)
        flags = _flags(negated)
        low = _masked(ctx, x, mask, width)
        other = _masked(ctx, negated, mask, width)
        name = I_CSNEGWr if width == 32 else I_CSNEGXr
        return _instruction(ctx, name, low, other, flags, cond=_MI)
    if k == 1:
        biased = _plus(ctx, x, x, width, _LSR + width - 1)
    elif mask < 4096:
        plus = _instruction(
            ctx, I_ADDWri if width == 32 else I_ADDXri, x, imm=mask, shift=0
        )
        flags = _compare_imm(ctx, x, 0, width)
        assert flags is not None
        name = I_CSELWr if width == 32 else I_CSELXr
        biased = _instruction(ctx, name, plus, x, flags, cond=_MI)
    else:
        sign = _right(ctx, x, width - 1, width, signed=True)
        biased = _plus(ctx, x, sign, width, _LSR + width - k)
    if divisor < 0:
        return _minus(ctx, None, biased, width, _ASR + k)
    return _right(ctx, biased, k, width, signed=True)


def _signed_magic(ctx: Context, x: Value, bits: int, divisor: int, width: int) -> Value:
    """The quotient of a sign-extended `x` by a constant that is no power of
    two (isel/magic_division.py), in llc's sequences: up to 16 bits a MUL of
    the value's own magic number, at 32 bits SMULL, at 64 SMULH."""
    if bits <= 16:
        plan = signed_division(divisor, bits)
        fix_up = (divisor > 0) != (plan.magic > 0) and plan.magic != 0
        product = _instruction(
            ctx, I_MADDWrrr, x, _materialize(ctx, plan.magic & 0xFFFFFFFF, 32), None
        )
        if not fix_up:
            t = _right(ctx, product, bits + plan.shift, 32, signed=True)
            return _plus(ctx, t, product, 32, _LSR + 31)
        high = _right(ctx, product, bits, 32, signed=True)
        t = (_plus if divisor > 0 else _minus)(ctx, high, x, 32)
        return _plus(ctx, _right(ctx, t, plan.shift, 32, signed=True), t, 32, _LSR + 31)
    plan = signed_division(divisor, width)
    fix_up = (divisor > 0) != (plan.magic > 0)
    if width == 64:
        magic = _materialize(ctx, plan.magic % (1 << 64), 64)
        t = _instruction(ctx, I_SMULHrr, x, magic)
        if fix_up:
            t = (_plus if divisor > 0 else _minus)(ctx, t, x, 64)
        return _plus(ctx, _right(ctx, t, plan.shift, 64, signed=True), t, 64, _LSR + 63)
    magic = _materialize(ctx, plan.magic % (1 << 32), 32)
    product = _instruction(ctx, I_SMADDLrrr, x, magic, None)
    if not fix_up:
        # The shifted product is the quotient rounded down, which fits in
        # 32 bits: its bit 31 is the sign to add back. The sum is written
        # to W, as an i32 result must leave bits 32 to 63 clear.
        t = _right(ctx, product, 32 + plan.shift, 64, signed=True)
        return _plus(ctx, t, t, 32, _LSR + 31)
    if divisor > 0:
        # The high half added to all of x's register: only the low 32 bits
        # of the sum are read.
        t = _instruction(ctx, I_ADDXrs, x, product, shift=_LSR + 32)
    else:
        t = _minus(ctx, _right(ctx, product, 32, 64, signed=False), x, 32)
    return _plus(ctx, _right(ctx, t, plan.shift, 32, signed=True), t, 32, _LSR + 31)


def _unsigned_magic(
    ctx: Context, x: Value, divisor: int, width: int, largest: int
) -> Value:
    """The quotient of a zero-extended `x <= largest` by a constant that is
    no power of two. Where a product of the bounded magic number fits a
    register, MUL and a shift (llc's narrow sequence). Otherwise at 32 bits
    UMULL, or UMADDL with the magic number as addend for the increment,
    `(x + 1) * m`; at 64 bits UMULH, the increment saturating by CMN and
    CINC (the largest dividend keeps its quotient either way). `largest` is
    at least `divisor`: then `2^shift <= divisor * magic <= largest * magic`,
    and the bound of the product bounds the shift."""
    assert largest >= divisor, (divisor, largest)
    bounded = bounded_unsigned_division(divisor, largest)
    if width == 32 and bounded.magic * largest < 1 << 32:
        assert bounded.shift < 32, (divisor, largest)
        magic = _materialize(ctx, bounded.magic, 32)
        product = _instruction(ctx, I_MADDWrrr, x, magic, None)
        return _right(ctx, product, bounded.shift, 32, signed=False)
    if bounded.magic * largest < 1 << 64 and (width == 64 or bounded.magic < 1 << 32):
        if width == 32:
            magic = _materialize(ctx, bounded.magic, 32)
            product = _instruction(ctx, I_UMADDLrrr, x, magic, None)
        else:
            magic = _materialize(ctx, bounded.magic, 64)
            product = _instruction(ctx, I_MADDXrrr, x, magic, None)
        assert bounded.shift < 64, (divisor, largest)
        return _right(ctx, product, bounded.shift, 64, signed=False)
    plan = unsigned_division(divisor, width, largest)
    operand = _right(ctx, x, plan.pre_shift, width, signed=False)
    if width == 32:
        magic = _materialize(ctx, plan.magic, 32)
        addend = magic if plan.increment else None
        product = _instruction(ctx, I_UMADDLrrr, operand, magic, addend)
        return _right(ctx, product, 32 + plan.shift, 64, signed=False)
    if plan.increment:
        flags = _compare_imm(ctx, operand, -1, 64)
        assert flags is not None
        operand = _instruction(ctx, I_CSINCXr, operand, operand, flags, cond=_EQ)
    high = _instruction(ctx, I_UMULHrr, operand, _materialize(ctx, plan.magic, 64))
    return _right(ctx, high, plan.shift, 64, signed=False)


def _sibling_quotient(op: Operation, lhs: Value, number: int) -> Value | None:
    """The quotient of a division in the block of the remainder `op` that
    divides `lhs` by `number` as well, and not `exact`."""
    division = I_SDiv if op.name is I_SRem else I_UDiv
    for use in g.data_uses(lhs):
        if not isinstance(use, OpOperand):
            continue
        other = use.owner
        if other.name is not division or other.block is not op.block:
            continue
        # An exact quotient multiplies by the inverse: right only for the
        # multiples that the remainder is asked about.
        if other.props(BinOpProperties).flags & FLAG_EXACT:
            continue
        a, b = g.data_inputs(other)
        if a is lhs and g.int_constant(b) == number:
            return other.results[0]
    return None


def _divide_by_constant(ctx: Context, op: Operation) -> Value | None:
    """A division or remainder by a constant without SDIV or UDIV, as llc:
    by multiplication (isel/magic_division.py), shifts for powers of two,
    the inverse for an `exact` division. `minsize` keeps the division where
    llc's isIntDivCheap() does, all but by one and unsigned powers of two."""
    lhs, rhs = g.data_inputs(op)
    number = g.int_constant(rhs)
    bits = g.integer_bits(lhs)
    if number is None or bits > 64:
        return None
    width = _width(lhs)
    signed = op.name in (I_SDiv, I_SRem)
    remainder = op.name in (I_SRem, I_URem)
    divisor = number & ((1 << bits) - 1)
    if signed and divisor >> (bits - 1):
        divisor -= 1 << bits
    magnitude = abs(divisor)
    if divisor == 0:
        return None
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    if policy.minimum_size and not (
        magnitude == 1 or (not signed and is_power_of_two(divisor))
    ):
        return None
    if magnitude == 1:
        if remainder:
            return _materialize(ctx, 0, width)
        if divisor < 0:
            return _minus(ctx, None, lhs, width)
        return _plus(ctx, None, lhs, width)
    if not signed and is_power_of_two(divisor):
        k = divisor.bit_length() - 1
        if remainder:
            return _masked(ctx, lhs, divisor - 1, width)
        x = _extend(ctx, lhs, bits, width, False) if bits < width else lhs
        return _right(ctx, x, k, width, signed=False)
    x = _extend(ctx, lhs, bits, width, signed) if bits < width else lhs
    if op.props(BinOpProperties).flags & FLAG_EXACT and not remainder:
        # The inverse of the odd part undoes its multiplication modulo
        # 2^width; the shift drops the low zero bits.
        plan = exact_division(divisor, width)
        shifted = _right(ctx, x, plan.shift, width, signed=signed)
        if plan.inverse == 1:
            return shifted
        if plan.inverse == (1 << width) - 1:
            return _minus(ctx, None, shifted, width)
        madd = I_MADDWrrr if width == 32 else I_MADDXrrr
        return _instruction(
            ctx, madd, shifted, _materialize(ctx, plan.inverse, width), None
        )
    if remainder and (quotient := _sibling_quotient(op, lhs, number)):
        # As llc's visitREM: from the quotient a division computes anyway.
        return _remainder(ctx, x, quotient, divisor, width)
    if signed and is_power_of_two(magnitude):
        return _signed_power_of_two(ctx, x, divisor, width, remainder=remainder)
    if signed:
        quotient = _signed_magic(ctx, x, bits, divisor, width)
    else:
        largest = min(unsigned_upper_bound(lhs), (1 << bits) - 1)
        if largest < divisor:
            # Every dividend is below the divisor. No magic number either:
            # for such a bound nothing keeps its shift below the width.
            if remainder:
                return _plus(ctx, None, x, width)
            return _materialize(ctx, 0, width)
        quotient = _unsigned_magic(ctx, x, divisor, width, largest)
    if remainder:
        return _remainder(ctx, x, quotient, divisor, width)
    return quotient


def _divide(ctx: Context, op: Operation) -> Value:
    # Division never traps here. The generic state chain prevents speculating
    # a division where zero or overflow traps on the target.
    if (result := _divide_by_constant(ctx, op)) is not None:
        return result
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    signed = op.name in (I_SDiv, I_SRem)
    if (bits := g.integer_bits(lhs)) < width:
        lhs = _extend(ctx, lhs, bits, width, signed)
        rhs = _extend(ctx, rhs, bits, width, signed)
    if signed:
        name = I_SDIVWr if width == 32 else I_SDIVXr
    else:
        name = I_UDIVWr if width == 32 else I_UDIVXr
    quotient = _instruction(ctx, name, lhs, rhs)
    if op.name in (I_SRem, I_URem):
        msub = I_MSUBWrrr if width == 32 else I_MSUBXrrr
        return _instruction(ctx, msub, quotient, rhs, lhs)
    return quotient


# C is set for a carry out of a sum and clear for a borrow out of a
# difference: HS and LO.
_CARRY_SET = _CONDITIONS[Predicate.UGE]
_BORROW_SET = _CONDITIONS[Predicate.ULT]


def _carry_condition(link: Operation) -> int:
    """The condition under which `link` carries or borrows out."""
    return _BORROW_SET if link.name is I_SubBorrow else _CARRY_SET


def _chained(ctx: Context, carry: Value, link: Operation) -> Operation | None:
    if ctx.standing is None:
        ctx.standing = standing_states(ctx.source)
    return chained_carry(ctx.standing, ctx.carry_depths, carry, link)


def _carry_in(ctx: Context, link: Operation, carry: Value) -> Value | None:
    """The NZCV whose C holds the carry into `link`, set for a carry into a
    sum and clear for a borrow from a difference, or None for none. It
    comes from the link before where that is of the same kind; a borrow
    from an unsigned comparison is the C of its CMP; another carry is a
    value of 0 or 1, which a compare puts into C."""
    if g.int_constant(carry) == 0:
        return None
    subtract = link.name is I_SubBorrow
    producer = _chained(ctx, carry, link)
    if producer is not None and (producer.name is I_SubBorrow) == subtract:
        return _select_link(ctx, producer)[1]
    compare = g.defining_op(carry)
    if (
        subtract
        and compare is not None
        and compare.name is I_ICmp
        and compare.props(CompareProperties).pred is Predicate.ULT
        and compare.block is link.block
        and len(carry.uses) == 1
        and _width(compare.operands[0].value) == 64
    ):
        lhs, rhs = g.data_inputs(compare)
        return _flags(_instruction(ctx, I_SUBSXrs, lhs, rhs, shift=0))
    if not _clears_high_bits(ctx, carry):
        # N:immr:imms = 0 encodes the mask 1 at word width.
        carry = _instruction(ctx, I_ANDWri, carry, imm=0)
    if subtract:
        # 0 - b leaves C set exactly when b is zero.
        return _flags(_instruction(ctx, I_SUBSWrs, None, carry, shift=0))
    flags = _compare_imm(ctx, carry, 1, 32)
    assert flags is not None
    return flags


def _carry_increment(ctx: Context, link: Operation) -> Value | None:
    """`x + 0 + c` or `x - -1 - b`, whose carry out nothing reads, with the
    carry in from a link of the other kind: CINC on its condition, as a
    borrow counted in a sum, where C means the opposite."""
    lhs, rhs, carry = g.data_inputs(link)
    subtract = link.name is I_SubBorrow
    if link.results[1].uses or g.int_constant(rhs) != (-1 if subtract else 0):
        return None
    producer = _chained(ctx, carry, link)
    if producer is None or (producer.name is I_SubBorrow) == subtract:
        return None
    flags = _select_link(ctx, producer)[1]
    cond = _carry_condition(producer)
    # CSINC takes lhs + 1 where its condition fails: without the carry for
    # a sum, without the borrow for a difference.
    name = I_CSINCWr if _width(lhs) == 32 else I_CSINCXr
    return _instruction(ctx, name, lhs, lhs, flags, cond=cond if subtract else cond ^ 1)


def _select_link(ctx: Context, link: Operation) -> tuple[Value, Value]:
    """The sum or difference of a carry chain link and the NZCV with its
    carry out: ADDS or SUBS without a carry in, else ADCS or SBCS."""
    if (selected := ctx.carry_links.get(link)) is not None:
        return selected
    if (increment := _carry_increment(ctx, link)) is not None:
        # Nothing reads its carry out.
        selected = increment, increment
        ctx.carry_links[link] = selected
        return selected
    lhs, rhs, carry = g.data_inputs(link)
    subtract = link.name is I_SubBorrow
    word = _width(lhs) == 32
    flags = _carry_in(ctx, link, carry)
    left: Value | None = None if g.int_constant(lhs) == 0 else lhs
    right: Value | None = None if g.int_constant(rhs) == 0 else rhs
    if flags is None and not link.results[1].uses:
        # No carry in or out: MADD or MSUB takes a one-use product.
        combined = _accumulate(ctx, lhs, rhs, subtract)
        if combined is None and not subtract:
            combined = _accumulate(ctx, rhs, lhs, False)
        if combined is None:
            name = (I_SUBWrs, I_SUBXrs) if subtract else (I_ADDWrs, I_ADDXrs)
            left = None if g.int_constant(lhs) == 0 else lhs
            right = None if g.int_constant(rhs) == 0 else rhs
            if left is None and not subtract:
                left, right = right, left
            combined = _instruction(ctx, name[1 - word], left, right, shift=0)
        # Nothing reads the flags.
        selected = combined, combined
        ctx.carry_links[link] = selected
        return selected
    if flags is None:
        if subtract:
            name = I_SUBSWrs if word else I_SUBSXrs
        else:
            name = I_ADDSWrs if word else I_ADDSXrs
        if left is None and not subtract:
            left, right = right, left
        result = _instruction(ctx, name, left, right, shift=0)
    else:
        if subtract:
            name = I_SBCSWr if word else I_SBCSXr
        else:
            name = I_ADCSWr if word else I_ADCSXr
        result = _instruction(ctx, name, left, right, flags)
    selected = result, _flags(result)
    ctx.carry_links[link] = selected
    return selected


def _carry_value(ctx: Context, value: Value) -> Value:
    """A result of a carry chain link: its sum or difference, or for a
    reader other than the next link its carry out, CSET."""
    link = g.operation(value)
    result, flags = _select_link(ctx, link)
    if value.number == 0:
        return result
    cond = _carry_condition(link)
    return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)
