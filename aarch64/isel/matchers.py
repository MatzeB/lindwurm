"""Generic MIR patterns shared by AArch64 arithmetic and addressing modes."""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import (
    BuiltinCallProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_AShr,
    I_BuiltinCall,
    I_Call,
    I_ExtractValue,
    I_FCmp,
    I_Freeze,
    I_ICmp,
    I_InlineAsmCall,
    I_InlineAsmCallBr,
    I_Invoke,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToInt,
    I_Select,
    I_SExt,
    I_Shl,
    I_Trunc,
    I_Xor,
    I_ZExt,
    IndicesProperties,
    InlineAsmCallProperties,
    LegalizedScalarType,
    LLVMValueType,
)
from isel.simplify.predicates import swapped
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_double, typ_float, typ_half
from mir.mifunction import is_landing_pad
from mir.registers import RegisterClass

from ..gen import registers as r
from .overflow import OVERFLOW_BIT


def left_shift(value: Value) -> tuple[Value, int] | None:
    """Recognize a logical left shift, including a scale introduced by GEP."""
    if not g.matches(value, I_Shl, I_Mul):
        return None
    source, amount = g.data_inputs(g.operation(value))
    bits = g.integer_bits(value)
    if value.owner.name is I_Mul:
        if g.int_constant(source) is not None:
            source, amount = amount, source
        factor = g.int_constant(amount)
        if factor is None:
            return None
        factor &= (1 << bits) - 1
        if factor.bit_count() != 1:
            return None
        return source, factor.bit_length() - 1
    n = g.int_constant(amount)
    return (source, n) if n is not None and 0 <= n < bits else None


def _bits(value: Value) -> int:
    return 64 if g.pointer_address_space(value) is not None else g.integer_bits(value)


def _width(value: Value) -> int:
    return 32 if _bits(value) <= 32 else 64


def is_float_value(value: Value) -> bool:
    """Whether `value` is a half, float or double, which lives in an H, S
    or D register."""
    typ = value.type
    if isinstance(typ, LLVMValueType):
        typ = typ.llvm_type
    elif isinstance(typ, LegalizedScalarType):
        typ = typ.source_type
    else:
        return False
    return typ in _FLOAT_BITS


_FLOAT_BITS = {typ_half: 16, typ_float: 32, typ_double: 64}
_FLOAT_CLASSES = {16: r.CLS_FPR16, 32: r.CLS_FPR32, 64: r.CLS_FPR64}


def float_class(value: Value) -> RegisterClass:
    """The class of a half (FPR16), float (FPR32) or double (FPR64)."""
    return _FLOAT_CLASSES[data_bits(value)]


def data_bits(value: Value) -> int:
    """The bits of a half, float, double, integer or pointer value."""
    if is_float_value(value):
        return _FLOAT_BITS[g.value_type(value)]
    return _bits(value)


def float_letter(value: Value) -> str:
    """H, S or D, as LLVM's instruction names spell the width of a float."""
    return "HSD"[data_bits(value).bit_length() - 5]


_SHIFT_CODE: dict[OperationName, int] = {I_LShr: 64, I_AShr: 128}


def native_funnel(op: Operation) -> tuple[Value, Value, int | Value] | None:
    """Keep register counts unchanged, normalize constants for EXTR as
    a right shift of the concatenation high:low modulo the word width.
    Leave zero to generic expansion: fshl by zero returns high, not low.
    """
    props = g.call_properties(op)
    typ = props.function_type.return_type
    if not isinstance(typ, IntegerType) or typ.bits not in (32, 64) or props.bundles:
        return None
    name = op.props(BuiltinCallProperties).callee_name
    left = name == f"llvm.fshl.i{typ.bits}"
    if not left and name != f"llvm.fshr.i{typ.bits}":
        return None
    args = g.call_arguments(op)
    if len(args) != 3 or any(g.value_type(v) != typ for v in args):
        return None
    high, low, amount = args
    n = g.int_constant(amount)
    if n is None:
        return high, low, amount
    if n % typ.bits == 0:
        return None
    return high, low, (-n if left else n) % typ.bits


def _shifted(value: Value) -> tuple[Value, int] | None:
    """A shifted register operand of ADD, SUB or a logical operation.

    A shift with other readers is folded only where it costs nothing: a
    left shift by up to four places of a value that is no extension, as
    llc's isWorthFoldingALU() with ALULSLFast. Larger shifts take a cycle
    more in the operand on Neoverse V2, so they stay one instruction."""
    name = value.owner.name
    if len(value.uses) != 1:
        shifted = left_shift(value)
        if shifted is None or shifted[1] > 4 or _extension_of(shifted[0]):
            return None
        return shifted
    if shifted := left_shift(value):
        return shifted
    if name not in _SHIFT_CODE or g.integer_bits(value) != _width(value):
        return None
    source, amount = g.data_inputs(g.operation(value))
    n = g.int_constant(amount)
    if n is None or not 0 <= n < _width(value):
        return None
    return source, _SHIFT_CODE[name] + n


def _extension_of(value: Value) -> bool:
    """Whether llc's getExtendTypeForNode() sees an extension: a zext, sext
    or AND with 0xff, 0xffff or 0xffffffff, which an extended register
    operand takes instead."""
    if g.matches(value, I_ZExt, I_SExt):
        return True
    if not g.matches(value, I_And):
        return False
    a, b = g.data_inputs(g.operation(value))
    mask = g.int_constant(b)
    if mask is None:
        mask = g.int_constant(a)
    return mask in (0xFF, 0xFFFF, 0xFFFFFFFF)


def _extension(bits: int, signed: bool) -> int:
    # LLVM encodes UXTB, UXTH, UXTW in bits 4:3 and sign in bit 5.
    return {8: 0, 16: 8, 32: 16}[bits] | (32 if signed else 0)


def _extended(value: Value) -> tuple[Value, int] | None:
    if len(value.uses) != 1:
        return None
    shift = 0
    if scaled := left_shift(value):
        value, shift = scaled
        if shift > 4 or len(value.uses) != 1:
            return None
    name = value.owner.name
    if name in (I_ZExt, I_SExt):
        (source,) = g.data_inputs(g.operation(value))
        bits = _bits(source)
        # A load can supply its own extension. A W result already
        # clears the high half of its X register.
        if g.matches(source, I_Load) and len(source.uses) == 1:
            return None
        if name is I_ZExt and bits == 32 and _writes_w(source):
            return None
    elif name is I_And:
        source, mask = g.data_inputs(g.operation(value))
        if g.int_constant(source) is not None:
            source, mask = mask, source
        n = g.int_constant(mask)
        if n is None or n <= 0 or n & (n + 1):
            return None
        bits = n.bit_length()
    else:
        return None
    if bits not in (8, 16, 32) or bits >= _bits(value):
        return None
    return source, _extension(bits, name is I_SExt) | shift


def _writes_w(source: Value) -> bool:
    """Whether the i32 definition writes W and thus clears the high half.
    Inline assembly may write X or, tied to an input, nothing; a flag
    output is the CSET selection puts after it, which writes W."""
    owner = source.owner
    output = 0
    if owner.name is I_ExtractValue:
        # A result of several, forwarded as it is.
        (output,) = g.operation(source).props(IndicesProperties).indices
        owner = g.operation(source).operands[0].value.owner
    if isinstance(owner, Operation) and owner.name in (
        I_InlineAsmCall,
        I_InlineAsmCallBr,
    ):
        return _is_flag_output(owner, output)
    return isinstance(owner, Operation) and owner.name not in (
        I_Trunc,
        I_PtrToInt,
        I_Freeze,
        I_Call,
        I_Invoke,
        I_InlineAsmCall,
        I_InlineAsmCallBr,
    )


def _is_flag_output(asm: Operation, output: int) -> bool:
    """Whether result `output` of inline assembly is a flag output
    (`={@cceq}`)."""
    constraints = asm.props(InlineAsmCallProperties).constraints.decode()
    outputs = [
        entry
        for entry in constraints.split(",")
        if entry.startswith("=") and not entry.startswith("=*")
    ]
    return output < len(outputs) and outputs[output].lstrip("=&").startswith("{@cc")


def _shift_count(count: Value, width: int) -> Value:
    """Register shifts and rotates only read the low five or six bits."""
    if g.matches(count, I_And):
        source, mask = g.data_inputs(g.operation(count))
        if g.int_constant(source) is not None:
            mask, source = source, mask
        n = g.int_constant(mask)
        if n is not None and n & (width - 1) == width - 1:
            return source
    return count


def _overflow_bit(value: Value) -> Operation | None:
    """The `OVERFLOW_BIT` builtin that defines `value` (aarch64/isel/overflow.py)."""
    if not g.matches(value, I_BuiltinCall):
        return None
    op = g.operation(value)
    name = op.props(BuiltinCallProperties).callee_name
    return op if name.startswith(OVERFLOW_BIT) else None


def _sibling_overflow_bit(op: Operation) -> Operation | None:
    """The overflow bit (aarch64/isel/overflow.py) of `add` or `sub` `op`: of the
    same operands in its block, which its ADDS or SUBS also computes."""
    lhs, rhs = g.data_inputs(op)
    kinds = ("sadd", "uadd", "uaddnc") if op.name is I_Add else ("ssub", "usub")
    for use in lhs.uses:
        if not isinstance(use, OpOperand):
            continue
        bit = use.owner
        if (
            bit.block is op.block
            # The block's branch may read the operand and has no results.
            and bit.results
            and (call := _overflow_bit(bit.results[0])) is not None
            and call.props(BuiltinCallProperties).callee_name.removeprefix(OVERFLOW_BIT)
            in kinds
        ):
            inputs = tuple(g.call_arguments(bit))
            if inputs == (lhs, rhs) or (op.name is I_Add and inputs == (rhs, lhs)):
                return bit
    return None


def _compare_inputs(op: Operation) -> tuple[Predicate, Value, Value, bool, int | None]:
    """Put constants on the right and extend them as the predicate requires."""
    pred = op.props(CompareProperties).pred
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
        pred = swapped(pred)
    width = _width(lhs)
    bits = _bits(lhs)
    signed = pred in (Predicate.SGT, Predicate.SGE, Predicate.SLT, Predicate.SLE)
    number = g.int_constant(rhs)
    if number is not None and bits < width:
        # i1 true is stored as 1 but compares as -1.
        number = signed_index(number, bits) if signed else number & ((1 << bits) - 1)
    return pred, lhs, rhs, signed, number


def _compares_and_with_zero(pred: Predicate, lhs: Value, number: int | None) -> bool:
    return (
        number == 0
        and pred in (Predicate.EQ, Predicate.NE)
        and len(lhs.uses) == 1
        and g.matches(lhs, I_And)
    )


@dataclass(slots=True)
class _CompareChain:
    # The first comparison, or None where `boolean` is tested first.
    first: Operation | None
    # The comparisons, or booleans that are 0 or 1, and whether each is
    # joined by OR instead of AND.
    links: list[tuple[Operation | Value, bool]] = field(default_factory=list)
    # A boolean in a register: an argument of the block, a compare of
    # another block or a value that is no compare. Where its bits above
    # bit 0 may be anything, only TST #1 tests it, first; where it is 0 or
    # 1 (`clean`), CCMP #0 can append it too.
    boolean: Value | None = None
    clean: bool = False

    def can_follow(self, either: bool) -> bool:
        if self.first is None:
            return self.clean and not self.links
        return all(link == either for _, link in self.links)

    def compares(self) -> int:
        return (self.first is not None) + sum(
            isinstance(link, Operation) for link, _ in self.links
        )

    def leader(self) -> Operation | Value:
        if self.first is not None:
            return self.first
        assert self.boolean is not None
        return self.boolean

    def prefer_first(self) -> bool:
        if self.first is None:
            # A compare whose immediate CCMP lacks goes first rather than
            # a boolean that CCMP #0 can test after it.
            return not self.clean
        if self.first.name is I_FCmp:
            return False
        pred, lhs, _, _, number = _compare_inputs(self.first)
        return _compares_and_with_zero(pred, lhs, number) or (
            number is not None and abs(number) >= 32
        )


def _chained_float_compare(value: Value) -> bool:
    """An fcmp whose predicate reads one condition after FCMP alone: `one`
    and `ueq` need FCCMP of their own, and `true` and `false` no compare."""
    return g.matches(value, I_FCmp) and g.operation(value).props(
        CompareProperties
    ).pred not in (
        Predicate.ONE,
        Predicate.UEQ,
        Predicate.FCMP_TRUE,
        Predicate.FCMP_FALSE,
    )


def _compare_chain(value: Value, depth: int = 0) -> _CompareChain | None:
    """Flatten a private boolean tree to a left fold, as LLVM's
    canEmitConjunction and emitConjunctionRec do. A mixed subtree must
    go first: only a run of the parent connective can be appended to
    the accumulated flags. For OR invert the gate and fallback instead
    of negating all the leaves. Keep LLVM's depth bound."""
    chain = _connective_chain(value, depth)
    if chain is None and depth and _register_boolean(value):
        return _CompareChain(None, boolean=value, clean=_zero_or_one(value, 2))
    return chain


def _connective_chain(value: Value, depth: int) -> _CompareChain | None:
    if depth and (g.matches(value, I_ICmp) or _chained_float_compare(value)):
        # Whatever else reads it: the chain compares again.
        return _CompareChain(g.operation(value))
    if len(value.uses) != 1:
        return None
    if depth > 6:
        return None
    kind = value.owner.name
    if kind not in (I_And, I_Or, I_Select) or _bits(value) != 1:
        return None
    op = g.operation(value)
    if kind is I_Select:
        a, yes, no = g.data_inputs(op)
        # Both compares already execute in this block. Even a poison
        # input gives a concrete machine bit, which cannot change false
        # AND it or true OR it. Either order works without speculating
        # the inputs or inferring anything about the ignored arm.
        if g.int_constant(no) == 0:
            b, either = yes, False
        elif g.int_constant(yes) == 1:
            b, either = no, True
        else:
            return None
    else:
        a, b = g.data_inputs(op)
        either = kind is I_Or
    left = _local_chain(a, op.block, depth + 1)
    right = _local_chain(b, op.block, depth + 1)
    if left is None or right is None:
        return None
    if not left.compares() and not right.compares():
        # AND or OR of two registers is cheaper than TST and CCMP.
        return None
    if not right.can_follow(either):
        if not left.can_follow(either):
            return None
        left, right = right, left
    elif left.can_follow(either) and right.prefer_first() and not left.prefer_first():
        left, right = right, left
    left.links.append((right.leader(), either))
    left.links.extend(right.links)
    return left


def _local_chain(value: Value, block: Block, depth: int) -> _CompareChain | None:
    """The chain of `value` for a connective in `block`. A compare of
    another block compares again here, as LLVM's CodeGenPrepare sinks a
    compare into each block that reads it: its inputs dominate its reader,
    and testing its CSET would cost as much and a register more."""
    if (g.matches(value, I_ICmp) or _chained_float_compare(value)) and g.operation(
        value
    ).block is not block:
        # Whatever else reads it.
        return _CompareChain(g.operation(value))
    chain = _compare_chain(value, depth)
    if (
        chain is not None
        and isinstance(value.owner, Operation)
        and value.owner.block is not block
        and (chain.links or chain.first is None)
    ):
        # An AND, OR or select of another block is a boolean here.
        return _CompareChain(None, boolean=value, clean=_zero_or_one(value, 2))
    return chain


def _register_boolean(value: Value) -> bool:
    """An i1 that a chain can test in its register, first: an argument of a
    block, or a value that is no compare and does not chain itself. Not a
    constant, which the simplifier folds."""
    return (
        _bits(value) == 1
        and g.int_constant(value) is None
        and not g.matches(value, I_ICmp, I_FCmp)
    )


def _zero_or_one(value: Value, depth: int) -> bool:
    """Whether the i1 `value` is 0 or 1 in its register: a compare, which
    selection makes CSET, a constant, AND, OR or XOR of such, or an
    argument of a block that is no landing pad whose every edge passes such
    a value, up to `depth` blocks back. The entry, whose arguments are the
    function's, has no edges in."""
    if g.matches(value, I_ICmp, I_FCmp) or g.int_constant(value) is not None:
        return True
    if g.matches(value, I_And, I_Or, I_Xor) and depth:
        return all(
            _zero_or_one(input, depth - 1)
            for input in g.data_inputs(g.operation(value))
        )
    block = value.owner
    if not isinstance(block, Block) or depth == 0 or not block.ins:
        return False
    if is_landing_pad(block):
        return False
    return all(
        _zero_or_one(edge.operands[value.number].value, depth - 1) for edge in block.ins
    )
