"""AArch64 selection of comparisons and their readers: compares and tests,
CCMP chains, overflow flags, CSEL, CSET and conditional branches, the
condition codes they share.

A half, float or double compare is FCMP, against #0.0 where one side is +0.0,
and every predicate reads one condition as in llc's table
(changeFPCCToAArch64CC). `one` and `ueq`, which llc tests with two
conditions, add FCCMP of the same operands when they are ordered (VC) and
set Z otherwise: NE then means ordered and unequal, EQ equal or unordered.
`condition_flags()` gives any boolean as NZCV and a condition, for
selects that other selectors make.
"""

from __future__ import annotations

from ir.ir import Block, Operation, OpOperand, Value
from isel import matchers as g
from isel.extensions import ExtensionKind
from isel.generic_ext_ops import (
    I_PtrAdd,
    I_WideCompare,
)
from isel.generic_ops import (
    BuiltinCallProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_AShr,
    I_FCmp,
    I_ICmp,
    I_Load,
    I_LShr,
    I_Select,
    I_Shl,
    I_Sub,
    I_Trunc,
    I_Xor,
    I_ZExt,
    LoadProperties,
)
from isel.simplify.predicates import swapped
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Predicate
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    add_mi_operand,
    new_mi_operation,
)

from ..gen import registers as r
from ..gen.instructions import (
    I_CBNZW,
    I_CBNZX,
    I_CBZW,
    I_CBZX,
    I_TBNZW,
    I_TBNZX,
    I_TBZW,
    I_TBZX,
    BccProperties,
    I_ADDSWrs,
    I_ADDSXrs,
    I_ANDSWri,
    I_ANDSWrs,
    I_ANDSXri,
    I_ANDSXrs,
    I_ANDWrs,
    I_ANDXrs,
    I_Bcc,
    I_BICSWrs,
    I_BICSXrs,
    I_BICWrs,
    I_BICXrs,
    I_CCMNWi,
    I_CCMNXi,
    I_CCMPWi,
    I_CCMPWr,
    I_CCMPXi,
    I_CCMPXr,
    I_CSELWr,
    I_CSELXr,
    I_CSINCWr,
    I_CSINCXr,
    I_CSINVWr,
    I_CSINVXr,
    I_CSNEGWr,
    I_CSNEGXr,
    I_FCCMPDrr,
    I_FCCMPHrr,
    I_FCCMPSrr,
    I_FCMPDri,
    I_FCMPDrr,
    I_FCMPHri,
    I_FCMPHrr,
    I_FCMPSri,
    I_FCMPSrr,
    I_FCSELDrrr,
    I_FCSELHrrr,
    I_FCSELSrrr,
    I_MADDXrrr,
    I_ORNWrs,
    I_ORRWrs,
    I_SBCSXr,
    I_SMADDLrrr,
    I_SMULHrr,
    I_SUBSWri,
    I_SUBSWrs,
    I_SUBSWrx,
    I_SUBSXrs,
    I_SUBSXrx,
    I_UMADDLrrr,
    I_UMULHrr,
)
from ..operands import encode_logical
from .context import (
    _SHIFT,
    Context,
    _carrier,
    _clears_high_bits,
    _compare_imm,
    _extend,
    _flags,
    _inputs,
    _instruction,
    _materialize,
)
from .matchers import (
    _bits,
    _compare_chain,
    _compare_inputs,
    _compares_and_with_zero,
    _extended,
    _extension,
    _overflow_bit,
    _shift_count,
    _shifted,
    _width,
    float_letter,
    is_float_value,
)
from .overflow import OVERFLOW_BIT

# Signed overflow sets V; an unsigned sum carries, a difference borrows.
_OVERFLOW_ARITHMETIC = {
    "sadd": (I_ADDSWrs, I_ADDSXrs, 6),
    "uadd": (I_ADDSWrs, I_ADDSXrs, 2),
    "ssub": (I_SUBSWrs, I_SUBSXrs, 6),
    "usub": (I_SUBSWrs, I_SUBSXrs, 3),
    # A sum compared with an addend: no carry (aarch64/isel/overflow.py).
    "uaddnc": (I_ADDSWrs, I_ADDSXrs, 3),
}
# ASR #63 in a shifted-register operand: type 2 in bits 7:6.
_SIGN_SHIFT = 128 + 63


def _overflow_result(ctx: Context, bit: Operation) -> Value:
    """The ADDS or SUBS of the overflow bit `bit`, made once."""
    if (result := ctx.overflow_results.get(bit)) is None:
        kind = bit.props(BuiltinCallProperties).callee_name.removeprefix(OVERFLOW_BIT)
        lhs, rhs = g.call_arguments(bit)
        w, x, _cond = _OVERFLOW_ARITHMETIC[kind]
        name = w if _width(lhs) == 32 else x
        result = _instruction(ctx, name, lhs, rhs, shift=0)
        ctx.overflow_results[bit] = result
    return result


def _overflow_flags(ctx: Context, op: Operation) -> tuple[Value, int]:
    """NZCV and the condition that say an `OVERFLOW_BIT` is set, as llc:
    ADDS or SUBS; the high half of a 64-bit product against zero or the
    low half's sign; a 32-bit product, from UMULL or SMULL, against its
    zero- or sign-extended low half."""
    kind = op.props(BuiltinCallProperties).callee_name.removeprefix(OVERFLOW_BIT)
    lhs, rhs = g.call_arguments(op)
    word = _width(lhs) == 32
    if kind in _OVERFLOW_ARITHMETIC:
        return _flags(_overflow_result(ctx, op)), _OVERFLOW_ARITHMETIC[kind][2]
    signed = kind == "smul"
    if word:
        long = I_SMADDLrrr if signed else I_UMADDLrrr
        product = _instruction(ctx, long, lhs, rhs, None)
        if signed:
            extend = _extension(32, True)
            compare = _instruction(ctx, I_SUBSXrx, product, product, extend=extend)
        else:
            high = encode_logical(0xFFFF_FFFF_0000_0000, 64)
            assert high is not None
            compare = _instruction(ctx, I_ANDSXri, product, imm=high)
        return _flags(compare), _CONDITIONS[Predicate.NE]
    if not signed:
        high = _instruction(ctx, I_UMULHrr, lhs, rhs)
        flags = _compare_imm(ctx, high, 0, 64)
        assert flags is not None
        return flags, _CONDITIONS[Predicate.NE]
    high = _instruction(ctx, I_SMULHrr, lhs, rhs)
    low = _instruction(ctx, I_MADDXrrr, lhs, rhs, None)
    compare = _instruction(ctx, I_SUBSXrs, high, low, shift=_SIGN_SHIFT)
    return _flags(compare), _CONDITIONS[Predicate.NE]


# ARM encodes a condition and its inverse in adjacent slots.
_CONDITIONS = {
    Predicate.EQ: 0,
    Predicate.NE: 1,
    Predicate.UGE: 2,
    Predicate.ULT: 3,
    Predicate.UGT: 8,
    Predicate.ULE: 9,
    Predicate.SGE: 10,
    Predicate.SLT: 11,
    Predicate.SGT: 12,
    Predicate.SLE: 13,
}


# FCMP, FCMP with zero, FCCMP and FCSEL per H, S or D.
_FCMP = {"H": I_FCMPHrr, "S": I_FCMPSrr, "D": I_FCMPDrr}
_FCMP_ZERO = {"H": I_FCMPHri, "S": I_FCMPSri, "D": I_FCMPDri}
_FCCMP = {"H": I_FCCMPHrr, "S": I_FCCMPSrr, "D": I_FCCMPDrr}
_FCSEL = {"H": I_FCSELHrrr, "S": I_FCSELSrrr, "D": I_FCSELDrrr}

# Per float predicate, the condition after FCMP: MI and LS hold for less
# and less or equal only when ordered, LT and LE also when unordered. ONE
# and UEQ read the flags after FCCMP (`_fcmp()`).
_FLOAT_CONDITIONS = {
    Predicate.OEQ: 0,
    Predicate.UNE: 1,
    Predicate.OGT: 12,
    Predicate.OGE: 10,
    Predicate.OLT: 4,
    Predicate.OLE: 9,
    Predicate.UGT: 8,
    Predicate.UGE: 5,
    Predicate.ULT: 11,
    Predicate.ULE: 13,
    Predicate.ORD: 7,
    Predicate.UNO: 6,
    Predicate.ONE: 1,
    Predicate.UEQ: 0,
}
_VC = 7
_Z_FLAG = 4
# The float predicates that change when the operands are exchanged.
_FLOAT_SWAPPED = {
    Predicate.OLT: Predicate.OGT,
    Predicate.OGT: Predicate.OLT,
    Predicate.OLE: Predicate.OGE,
    Predicate.OGE: Predicate.OLE,
    Predicate.ULT: Predicate.UGT,
    Predicate.UGT: Predicate.ULT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}


def _flag_instruction(
    ctx: Context, name: MIOperationName, inputs: tuple[Value, ...], **fields: int
) -> Value:
    """An instruction whose only result is NZCV."""
    selected = new_mi_operation(name, ctx.block, name.properties_type(**fields))
    _inputs(ctx, selected, inputs)
    return selected.add_result(FixedRegisterResult(r.R_NZCV))


def _fcmp(ctx: Context, op: Operation) -> tuple[Value, int]:
    pred = op.props(CompareProperties).pred
    lhs, rhs = g.data_inputs(op)
    if g.float_constant_bits(lhs) == 0 and g.float_constant_bits(rhs) != 0:
        lhs, rhs, pred = rhs, lhs, _FLOAT_SWAPPED.get(pred, pred)
    letter = float_letter(lhs)
    if g.float_constant_bits(rhs) == 0:
        flags = _flag_instruction(ctx, _FCMP_ZERO[letter], (lhs,))
    else:
        name = _FCMP[letter]
        flags = _flag_instruction(ctx, name, (lhs, rhs))
    if pred in (Predicate.ONE, Predicate.UEQ):
        name = _FCCMP[letter]
        flags = _flag_instruction(ctx, name, (lhs, rhs, flags), nzcv=_Z_FLAG, cond=_VC)
    return flags, _FLOAT_CONDITIONS[pred]


def _is_compare(value: Value) -> bool:
    """An icmp, or an fcmp that tests its operands."""
    if g.matches(value, I_ICmp):
        return True
    return g.matches(value, I_FCmp) and g.operation(value).props(
        CompareProperties
    ).pred not in (Predicate.FCMP_TRUE, Predicate.FCMP_FALSE)


def _compare_flags(ctx: Context, op: Operation) -> tuple[Value, int]:
    return _fcmp(ctx, op) if op.name is I_FCmp else _icmp(ctx, op)


def _wide_flags(ctx: Context, compare: Operation) -> tuple[Value, int]:
    """NZCV and condition of a `g.wide_compare`: CMP of the low limbs and
    SBCS of each pair above, once for all its readers."""
    pred = compare.props(CompareProperties).pred
    if (flags := ctx.wide_flags.get(compare)) is None:
        inputs = g.data_inputs(compare)
        count = len(inputs) // 2
        # A zero limb is XZR.
        left, right = (
            [None if g.int_constant(v) == 0 else v for v in side]
            for side in (inputs[:count], inputs[count:])
        )
        flags = _flags(_instruction(ctx, I_SUBSXrs, left[0], right[0], shift=0))
        for lhs, rhs in zip(left[1:], right[1:], strict=True):
            flags = _flags(_instruction(ctx, I_SBCSXr, lhs, rhs, flags))
        ctx.wide_flags[compare] = flags
    return flags, _CONDITIONS[pred]


def _wide_boolean(ctx: Context, op: Operation) -> Value:
    flags, cond = _wide_flags(ctx, op)
    return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)


def _zero_filled_load(value: Value) -> bool:
    """A direct LDRB or LDRH defines the whole W register. A rounded
    load such as i7 can still have padding inside the byte."""
    if not g.matches(value, I_Load) or _bits(value) not in (8, 16):
        return False
    access = g.operation(value).props(LoadProperties)
    return access.extension is not ExtensionKind.SIGN and (
        access.memory_bits or _bits(value)
    ) <= _bits(value)


def _compare_operand(ctx: Context, value: Value, signed: bool) -> Value:
    if not signed and _zero_filled_load(value):
        return value
    return _extend(ctx, value, _bits(value), _width(value), signed)


def _sign_test(pred: Predicate, number: int | None) -> bool:
    return (number == 0 and pred in (Predicate.SLT, Predicate.SGE)) or (
        number == -1 and pred in (Predicate.SLE, Predicate.SGT)
    )


def _private_shift(compare: Operation, value: Value) -> bool:
    """A value only `compare` reads, defined in its block."""
    return (
        len(value.uses) == 1
        and isinstance(value.owner, Operation)
        and value.owner.block is compare.block
    )


def _icmp(ctx: Context, op: Operation) -> tuple[Value, int]:
    pred, lhs, rhs, signed, number = _compare_inputs(op)
    width = _width(lhs)
    bits = _bits(lhs)
    if _compares_and_with_zero(pred, lhs, number):
        flags = _test_and(ctx, *g.data_inputs(g.operation(lhs)))
        if flags is not None:
            return flags, _CONDITIONS[pred]
    if (tested := _test_all_set(ctx, pred, lhs, rhs)) is not None:
        return tested
    extended = None
    if bits < width:
        if _sign_test(pred, number):
            # Test the logical sign bit, ignoring the carrier padding.
            imm = encode_logical(1 << (bits - 1), width)
            assert imm is not None
            name = I_ANDSWri if width == 32 else I_ANDSXri
            flags = _flags(_instruction(ctx, name, lhs, imm=imm))
            return flags, _CONDITIONS[
                Predicate.NE if pred in (Predicate.SLT, Predicate.SLE) else Predicate.EQ
            ]
        # CMP can extend its right operand for free. Keep the load on
        # the left when the other operand needs that extension.
        if not signed and _zero_filled_load(rhs) and not _zero_filled_load(lhs):
            lhs, rhs = rhs, lhs
            pred = swapped(pred)
        lhs = _compare_operand(ctx, lhs, signed)
        if number is None:
            if bits in (8, 16):
                extended = rhs, _extension(bits, signed)
            else:
                rhs = _compare_operand(ctx, rhs, signed)
    elif number is None:
        extended = _extended(rhs)
        if extended is None and (extended := _extended(lhs)) is not None:
            pred = swapped(pred)
            lhs = rhs
    if extended is not None:
        source, extend = extended
        name = I_SUBSWrx if width == 32 else I_SUBSXrx
        return _flags(_instruction(ctx, name, lhs, source, extend=extend)), _CONDITIONS[
            pred
        ]
    if number is not None:
        flags = _compare_imm(ctx, lhs, number, width)
        if flags is not None:
            return flags, _CONDITIONS[pred]
        # Exchange a strict signed bound for an inclusive neighbour when
        # that exposes an immediate, e.g. x > -4097 becomes x >= -4096.
        if pred in (Predicate.SGT, Predicate.SLT):
            greater = pred is Predicate.SGT
            flags = _compare_imm(ctx, lhs, number + (1 if greater else -1), width)
            if flags is not None:
                return flags, _CONDITIONS[Predicate.SGE if greater else Predicate.SLE]
        if bits < width:
            rhs = _materialize(ctx, number, width)
    shift = 0
    if number is None and bits == width and pred in (Predicate.EQ, Predicate.NE):
        # Equal to a negation is CMN, as llc; the carry would differ.
        for a, b in ((lhs, rhs), (rhs, lhs)):
            if len(b.uses) != 1 or not g.matches(b, I_Sub):
                continue
            zero, negated = g.data_inputs(g.operation(b))
            if g.int_constant(zero) != 0:
                continue
            if _private_shift(op, negated) and (folded := _shifted(negated)):
                negated, shift = folded
            name = I_ADDSWrs if width == 32 else I_ADDSXrs
            flags = _flags(_instruction(ctx, name, a, negated, shift=shift))
            return flags, _CONDITIONS[pred]
    if number is None and bits == width:
        # CMP shifts its right operand as SUB does (`_shifted()`), but
        # only a shift nothing else reads, in the compare's block, as llc
        # selects block by block: an invariant shift stays out of a loop.
        if _private_shift(op, rhs) and (folded := _shifted(rhs)):
            rhs, shift = folded
        elif _private_shift(op, lhs) and (folded := _shifted(lhs)):
            lhs = rhs
            rhs, shift = folded
            pred = swapped(pred)
    name = I_SUBSWrs if width == 32 else I_SUBSXrs
    return _flags(_instruction(ctx, name, lhs, rhs, shift=shift)), _CONDITIONS[pred]


def _test_bit(ctx: Context, value: Value, bit: int, nonzero: bool) -> None:
    if g.matches(value, I_Trunc):
        (value,) = g.data_inputs(g.operation(value))
    if g.matches(value, I_LShr) or g.matches(value, I_AShr):
        source, shift = g.data_inputs(g.operation(value))
        amount = g.int_constant(shift)
        bits = _bits(source)
        # A shared arithmetic shift still has to run. Keep testing
        # its sign fill there instead of extending the input lifetime.
        sign_fill = g.matches(value, I_AShr) and len(value.uses) == 1
        limit = bits if sign_fill else bits - bit
        if amount is not None and 0 <= amount < limit:
            bit = min(bit + amount, bits - 1)
            value = source
    if bit < 32:
        name = I_TBNZW if nonzero else I_TBZW
    else:
        name = I_TBNZX if nonzero else I_TBZX
    branch = new_mi_operation(name, ctx.block, name.properties_type(bit_off=bit))
    _inputs(ctx, branch, (value,))


def _test_and(ctx: Context, source: Value, mask: Value) -> Value | None:
    """Select TST for a private AND, ignoring carrier padding."""
    if g.int_constant(source) is not None:
        mask, source = source, mask
    width = _width(source)
    bits = _bits(source)
    if (n := g.int_constant(mask)) is not None:
        imm = encode_logical(n & ((1 << bits) - 1), width)
        if imm is None:
            return None
        name = I_ANDSWri if width == 32 else I_ANDSXri
        result = _instruction(ctx, name, source, imm=imm)
    elif bits == width and (low := _shifted_down(ctx, source, mask)) is not None:
        one = encode_logical(1, width)
        assert one is not None
        name = I_ANDSWri if width == 32 else I_ANDSXri
        result = _instruction(ctx, name, low, imm=one)
    elif bits == width:
        name = I_ANDSWrs if width == 32 else I_ANDSXrs
        amount = 0
        if folded := _shifted(mask):
            mask, amount = folded
        elif folded := _shifted(source):
            source = mask
            mask, amount = folded
        result = _instruction(ctx, name, source, mask, shift=amount)
    else:
        return None
    return _flags(result)


def _test_all_set(
    ctx: Context, pred: Predicate, lhs: Value, rhs: Value
) -> tuple[Value, int] | None:
    """`(x & m) == m` or `!=`, with the AND read by nothing else: BICS of
    m and x sets Z where m has no bit that x lacks, as llc's, for two
    registers. x may be a shifted register operand. A single bit `1 << n`
    that nothing else reads is bit n of x, tested as the AND with zero is."""
    if pred not in (Predicate.EQ, Predicate.NE) or _bits(lhs) != _width(lhs):
        return None
    for both, mask in ((lhs, rhs), (rhs, lhs)):
        if len(both.uses) != 1 or not g.matches(both, I_And):
            continue
        first, second = g.data_inputs(g.operation(both))
        if mask is not first and mask is not second:
            continue
        source = second if mask is first else first
        if g.int_constant(mask) is not None or g.int_constant(source) is not None:
            # A constant would need a register; AND takes it as immediate.
            return None
        if len(mask.uses) == 2 and (low := _shifted_down(ctx, source, mask, 2)):
            one = encode_logical(1, _width(lhs))
            assert one is not None
            name = I_ANDSWri if _width(lhs) == 32 else I_ANDSXri
            flags = _flags(_instruction(ctx, name, low, imm=one))
            return flags, _CONDITIONS[pred] ^ 1
        amount = 0
        if folded := _shifted(source):
            source, amount = folded
        name = I_BICSWrs if _width(lhs) == 32 else I_BICSXrs
        return _flags(_instruction(ctx, name, mask, source, shift=amount)), _CONDITIONS[
            pred
        ]
    return None


def _shifted_down(
    ctx: Context, source: Value, mask: Value, readers: int = 1
) -> Value | None:
    """A private 1 << count needs no one in a register: the other operand
    shifted right by count, to test bit zero. `readers` counts the
    instructions this test replaces that read the shift."""
    width = _width(source)
    for data, bit in ((source, mask), (mask, source)):
        if len(bit.uses) == readers and g.matches(bit, I_Shl):
            one, count = g.data_inputs(g.operation(bit))
            if g.int_constant(one) == 1 and g.int_constant(count) is None:
                shift = _SHIFT[I_LShr][int(width == 64)]
                return _instruction(ctx, shift, data, _shift_count(count, width))
    return None


def _branch_on_and(ctx: Context, source: Value, mask: Value, nonzero: bool) -> bool:
    width = _width(source)
    if (
        _bits(source) == width
        and g.int_constant(mask) is None
        and (low := _shifted_down(ctx, source, mask)) is not None
    ):
        _test_bit(ctx, low, 0, nonzero)
        return True
    flags = _test_and(ctx, source, mask)
    if flags is None:
        return False
    _flag_branch(ctx, flags, int(nonzero))
    return True


def _compare_branch(ctx: Context, op: Operation) -> bool:
    pred = op.props(CompareProperties).pred
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
        pred = swapped(pred)
    number = g.int_constant(rhs)
    if number is None:
        return False
    bits = _bits(lhs)
    number = signed_index(number, bits)
    if _sign_test(pred, number):
        _test_bit(ctx, lhs, bits - 1, pred in (Predicate.SLT, Predicate.SLE))
        return True
    if pred not in (Predicate.EQ, Predicate.NE):
        return False
    nonzero = pred is Predicate.NE
    if bits == 1:
        _test_bit(ctx, lhs, 0, nonzero != (number != 0))
        return True
    if g.matches(lhs, I_And):
        source, mask = g.data_inputs(g.operation(lhs))
        if g.int_constant(source) is not None:
            mask, source = source, mask
        n = g.int_constant(mask)
        if n is not None and number in (0, signed_index(n, bits)):
            n &= (1 << bits) - 1
            if n.bit_count() == 1:
                _test_bit(ctx, source, n.bit_length() - 1, nonzero != (number != 0))
                return True
        if (
            number == 0
            and len(lhs.uses) == len(op.results[0].uses) == 1
            and g.operation(lhs).block is op.block
            and _branch_on_and(ctx, source, mask, nonzero)
        ):
            return True
    if number != 0:
        return False
    if g.matches(lhs, I_ZExt) and len(lhs.uses) == 1:
        (test,) = g.data_inputs(g.operation(lhs))
        if (
            g.matches(test, I_ICmp)
            and len(test.uses) == 1
            and g.operation(test).block is op.block
        ):
            flags, cond = _icmp(ctx, g.operation(test))
            _flag_branch(ctx, flags, cond if nonzero else cond ^ 1)
            return True
    width = _width(lhs)
    if bits < width:
        lhs = _compare_operand(ctx, lhs, False)
    if width == 32:
        name = I_CBNZW if nonzero else I_CBZW
    else:
        name = I_CBNZX if nonzero else I_CBZX
    _inputs(ctx, new_mi_operation(name, ctx.block), (lhs,))
    return True


# One NZCV literal satisfying each condition from EQ through LE.
# Toggling the condition's low bit gives its inverse.
_TRUE_FLAGS = (4, 0, 2, 0, 8, 0, 1, 0, 2, 0, 0, 8, 0, 4)


def _conditional_compare(
    ctx: Context, value: Value, block: Block
) -> tuple[Value, int] | None:
    """Keep the whole chain in NZCV with one reader of each definition."""
    chain = _compare_chain(value)
    # The root is an AND, OR or select; its leaves compare again here.
    if chain is None or g.operation(value).block is not block:
        return None
    if chain.first is None:
        assert chain.boolean is not None
        # N:immr:imms = 0 encodes the mask 1 at word width.
        flags, cond = _flags(_instruction(ctx, I_ANDSWri, chain.boolean, imm=0)), 1
    else:
        flags, cond = _compare_flags(ctx, chain.first)
    for compare, either in chain.links:
        flags, cond = _compare_link(ctx, compare, either, flags, cond)
    return flags, cond


def _compare_link(
    ctx: Context, second: Operation | Value, either: bool, flags: Value, cond: int
) -> tuple[Value, int]:
    if not isinstance(second, Operation):
        # A boolean that is 0 or 1: compare it with 0, true is NE.
        result = 1
        fallback = _TRUE_FLAGS[result if either else result ^ 1]
        props = I_CCMPWi.properties_type(imm=0, nzcv=fallback, cond=cond ^ either)
        selected = new_mi_operation(I_CCMPWi, ctx.block, props)
        _inputs(ctx, selected, (second, flags))
        return selected.add_result(FixedRegisterResult(r.R_NZCV)), result
    if second.name is I_FCmp:
        pred = second.props(CompareProperties).pred
        result = _FLOAT_CONDITIONS[pred]
        lhs, rhs = g.data_inputs(second)
        name = _FCCMP[float_letter(lhs)]
        fallback = _TRUE_FLAGS[result if either else result ^ 1]
        flags = _flag_instruction(
            ctx, name, (lhs, rhs, flags), nzcv=fallback, cond=cond ^ either
        )
        return flags, result
    pred, lhs, rhs, signed, number = _compare_inputs(second)
    bits = _bits(lhs)
    width = _width(lhs)
    # For AND compare again if the first test passed, else supply
    # flags making the second test false. OR reverses both choices.
    result = _CONDITIONS[pred]
    fallback = _TRUE_FLAGS[result if either else result ^ 1]
    if bits < width:
        lhs = _compare_operand(ctx, lhs, signed)
    if number is None or abs(number) >= 32:
        if number is not None:
            rhs = _materialize(ctx, number, width)
        elif bits < width:
            rhs = _compare_operand(ctx, rhs, signed)
        name = I_CCMPWr if width == 32 else I_CCMPXr
        props = name.properties_type(nzcv=fallback, cond=cond ^ either)
        inputs = (lhs, rhs, flags)
    else:
        if number < 0:
            name = I_CCMNWi if width == 32 else I_CCMNXi
        else:
            name = I_CCMPWi if width == 32 else I_CCMPXi
        props = name.properties_type(imm=abs(number), nzcv=fallback, cond=cond ^ either)
        inputs = (lhs, flags)
    selected = new_mi_operation(name, ctx.block, props)
    _inputs(ctx, selected, inputs)
    return selected.add_result(FixedRegisterResult(r.R_NZCV)), result


def _branch(ctx: Context, value: Value, source: Block) -> None:
    if len(value.uses) == 1 and (pair := _conditional_compare(ctx, value, source)):
        _flag_branch(ctx, *pair)
        return
    bit = _overflow_bit(value)
    if bit is not None and len(value.uses) == 1 and bit.block is source:
        props = bit.props(BuiltinCallProperties)
        if (
            props.callee_name == OVERFLOW_BIT + "umul"
            and _width(g.call_arguments(bit)[0]) == 64
        ):
            # The high half of the product is not zero.
            high = _instruction(ctx, I_UMULHrr, *g.call_arguments(bit))
            _inputs(ctx, new_mi_operation(I_CBNZX, ctx.block), (high,))
            return
        _flag_branch(ctx, *_overflow_flags(ctx, bit))
        return
    if (
        g.matches(value, I_WideCompare)
        and len(value.uses) == 1
        and g.operation(value).block is source
    ):
        _flag_branch(ctx, *_wide_flags(ctx, g.operation(value)))
        return
    # A materialized i1 can have arbitrary bits above bit zero.
    if not _is_compare(value) or not _condition_readers(value):
        _test_bit(ctx, value, 0, True)
    elif g.matches(value, I_FCmp) or not _compare_branch(ctx, g.operation(value)):
        _flag_branch(ctx, *_compare_flags(ctx, g.operation(value)))


def _flag_branch(ctx: Context, flags: Value, cond: int) -> None:
    branch = new_mi_operation(I_Bcc, ctx.block, BccProperties(cond))
    add_mi_operand(branch, FixedRegisterOperand(r.R_NZCV), flags)


def _condition_readers(value: Value) -> bool:
    """Whether each reader can compare for itself, even in another block.

    The inputs already dominate the readers. Only the test follows them,
    as in LLVM's sinkCmpExpression. Edge and data uses need a boolean.
    Within a block reuse_aarch64_flags drops a compare NZCV still holds.
    """
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        owner = use.owner
        block = owner.block
        if owner.name is I_Select:
            test, lhs, rhs = g.data_inputs(owner)
            if test is not value or lhs is value or rhs is value:
                return False
        elif owner is not block.terminator() or len(block.outs) != 2:
            return False
    return True


def _local_condition(
    ctx: Context, value: Value, block: Block
) -> tuple[Value, int] | None:
    """Keep NZCV local and give it exactly one reader."""
    if _is_compare(value) and _condition_readers(value):
        return _compare_flags(ctx, g.operation(value))
    if len(value.uses) != 1:
        return None
    if _is_compare(value) and g.operation(value).block is block:
        return _compare_flags(ctx, g.operation(value))
    if (bit := _overflow_bit(value)) is not None and bit.block is block:
        return _overflow_flags(ctx, bit)
    if g.matches(value, I_WideCompare) and g.operation(value).block is block:
        return _wide_flags(ctx, g.operation(value))
    return _conditional_compare(ctx, value, block)


def _condition(ctx: Context, value: Value, block: Block) -> tuple[Value, int]:
    if condition := _local_condition(ctx, value, block):
        return condition
    # Other uses take the integer boolean. A passed i1 can have dirty high bits.
    if g.matches(value, I_ICmp, I_FCmp):
        return _flags(_instruction(ctx, I_SUBSWri, value, imm=0, shift=0)), 1
    # N:immr:imms = 0 encodes the mask 1 at word width.
    return _flags(_instruction(ctx, I_ANDSWri, value, imm=0)), 1


def condition_flags(ctx: Context, value: Value, block: Block) -> tuple[Value, int]:
    """NZCV and the condition that holds where the boolean `value` is true,
    for a reader in `block`."""
    return _condition(ctx, value, block)


def _boolean(ctx: Context, op: Operation) -> Value:
    if not _is_compare(op.results[0]):
        # fcmp true or false.
        true = op.props(CompareProperties).pred is Predicate.FCMP_TRUE
        return _materialize(ctx, int(true), 32)
    flags, cond = _compare_flags(ctx, op)
    return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)


def _boolean_select(
    ctx: Context, select: Value, test: Value, lhs: Value, rhs: Value
) -> Value | None:
    """An i1 select with a constant arm on a boolean in a register, as
    AND, BIC, ORR or ORN of the two registers, where a CSEL would first
    test bit 0 of the condition. Readers take the bits above bit 0 as the
    carrier of the select says, from its arms: a zero extension AND and
    BIC keep, ORR only with a clean condition, ORN never; none of them
    keeps a sign extension."""
    if _bits(lhs) != 1 or (g.int_constant(lhs) is None) == (
        g.int_constant(rhs) is None
    ):
        return None
    held = _carrier(ctx, select)
    if held is not None and held.kind is not ExtensionKind.ZERO:
        return None
    if g.int_constant(rhs) == 0:
        return _instruction(ctx, I_ANDWrs, test, lhs, shift=0)
    if g.int_constant(lhs) == 0:
        return _instruction(ctx, I_BICWrs, rhs, test, shift=0)
    if held is not None and (
        g.int_constant(rhs) is not None or not _clears_high_bits(ctx, test)
    ):
        return None
    if g.int_constant(lhs) is not None:
        return _instruction(ctx, I_ORRWrs, test, rhs, shift=0)
    return _instruction(ctx, I_ORNWrs, lhs, test, shift=0)


def _select_offset(value: Value) -> tuple[Value | None, int] | None:
    """The base and constant of an arm, or a literal with no base."""
    if (number := g.int_constant(value)) is not None:
        return None, number
    if not g.matches(value, I_PtrAdd, I_Add):
        return None
    base, amount = g.data_inputs(g.operation(value))
    if g.int_constant(base) is not None:
        base, amount = amount, base
    if (number := g.int_constant(amount)) is not None:
        return base, number
    return None


def _select_arm(value: Value) -> tuple[MIOperationName, Value | None] | None:
    """A transform CSEL can apply to its false input, including ZR."""
    word = _width(value) == 32
    inc = I_CSINCWr if word else I_CSINCXr
    inv = I_CSINVWr if word else I_CSINVXr
    number = g.int_constant(value)
    if number == 1:
        return inc, None
    if number == -1:
        return inv, None
    if len(value.uses) != 1:
        return None
    name = value.owner.name
    if name not in (I_Add, I_PtrAdd, I_Xor, I_Sub):
        return None
    lhs, rhs = g.data_inputs(g.operation(value))
    if name is I_Sub:
        if g.int_constant(lhs) == 0:
            return (I_CSNEGWr if word else I_CSNEGXr), rhs
        return None
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    if name in (I_Add, I_PtrAdd) and g.int_constant(rhs) == 1:
        return inc, lhs
    if name is I_Xor and g.int_constant(rhs) == -1:
        return inv, lhs
    return None


_POSITIVE = ((Predicate.SGT, 0), (Predicate.SGT, -1), (Predicate.SGE, 0))
_NEGATIVE = ((Predicate.SLT, 0), (Predicate.SLT, 1), (Predicate.SLE, 0))


def _sign_clamp(ctx: Context, test: Value, lhs: Value, rhs: Value) -> Value | None:
    """`x > 0 ? x : 0` and `x < 0 ? x : 0`, either way round: clear x where
    its sign says, BIC or AND with x shifted right arithmetically, as llc."""
    if not g.matches(test, I_ICmp):
        return None
    pred, x, _, _, number = _compare_inputs(g.operation(test))
    positive = (pred, number) in _POSITIVE
    if not positive and (pred, number) not in _NEGATIVE:
        return None
    if lhs is x and g.int_constant(rhs) == 0:
        keep = positive
    elif rhs is x and g.int_constant(lhs) == 0:
        keep = not positive
    else:
        return None
    width = _width(x)
    # A narrow x is sign-extended first; its low bits stay x.
    bits = _bits(x)
    wide = x if bits == width else _extend(ctx, x, bits, width, signed=True)
    name = (I_BICWrs, I_BICXrs) if keep else (I_ANDWrs, I_ANDXrs)
    return _instruction(ctx, name[width == 64], wide, wide, shift=128 + width - 1)


def _select(ctx: Context, op: Operation) -> Value:
    if is_float_value(op.results[0]):
        # FCSEL of S or D on the flags of the condition, as llc's.
        test, lhs, rhs = g.data_inputs(op)
        flags, cond = _condition(ctx, test, op.block)
        name = _FCSEL[float_letter(lhs)]
        return _instruction(ctx, name, lhs, rhs, flags, cond=cond)
    if (pair := _conditional_compare(ctx, op.results[0], op.block)) is not None:
        flags, cond = pair
        return _instruction(ctx, I_CSINCWr, None, None, flags, cond=cond ^ 1)
    test, lhs, rhs = g.data_inputs(op)
    if (clamp := _sign_clamp(ctx, test, lhs, rhs)) is not None:
        return clamp
    local = _local_condition(ctx, test, op.block)
    if (
        local is None
        and (logic := _boolean_select(ctx, op.results[0], test, lhs, rhs)) is not None
    ):
        return logic
    flags, cond = local or _condition(ctx, test, op.block)
    name = I_CSELWr if _width(lhs) == 32 else I_CSELXr
    # Two addresses or integers one apart need only the smaller one.
    # CSINC increments the false arm. Keep the zero-register forms below.
    a = _select_offset(lhs)
    b = _select_offset(rhs)
    if a is not None and b is not None and a[0] is b[0] and a[1] and b[1]:
        inc = I_CSINCWr if _width(lhs) == 32 else I_CSINCXr
        if a[1] == b[1] + 1 and len(lhs.uses) == 1:
            return _instruction(ctx, inc, rhs, rhs, flags, cond=cond ^ 1)
        if b[1] == a[1] + 1 and len(rhs.uses) == 1:
            return _instruction(ctx, inc, lhs, lhs, flags, cond=cond)
    arm = _select_arm(rhs)
    if arm is None and (arm := _select_arm(lhs)) is not None:
        lhs = rhs
        cond ^= 1
    if arm is not None:
        name, other = arm
    else:
        other = None if g.int_constant(rhs) == 0 else rhs
    first = None if g.int_constant(lhs) == 0 else lhs
    return _instruction(ctx, name, first, other, flags, cond=cond)
