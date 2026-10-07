"""LLVM's ConstantRange, and computeConstantRange of generic MIR terms.

A `ConstantRange` is the half-open interval [lower, upper) of `bits`-wide
integers modulo 2**bits, which may wrap around; lower == upper means the
full set when both are the maximum and the empty set when both are 0, as in
LLVM. The set operations follow LLVM's (smallest preferred range).

`constant_range()` is computeConstantRange: what setLimitsForBinOp knows of
binary operations with a constant operand, intrinsic results, selects,
range metadata and range attributes of arguments and calls.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation
from isel.generic_ops import (
    I_Add,
    I_And,
    I_AShr,
    I_Call,
    I_LShr,
    I_Or,
    I_SDiv,
    I_Select,
    I_Shl,
    I_SRem,
    I_Sub,
    I_UDiv,
    I_URem,
    LLVMSource,
)
from llvm_ir.constants import Constant, ConstantInt, PoisonValue, UndefValue
from llvm_ir.instructions import FLAG_EXACT, FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.types import IntegerType

from .binary import is_known_negation
from .context import (
    SimplifyContext,
    Term,
    as_constant,
    binary_operands,
    callee,
    entry_argument,
    int_lanes,
    intrinsic,
    property_flags,
    scalar,
    splat,
    term_type,
)


@dataclass(slots=True, frozen=True)
class ConstantRange:
    bits: int
    lower: int
    upper: int

    @staticmethod
    def full(bits: int) -> ConstantRange:
        mask = (1 << bits) - 1
        return ConstantRange(bits, mask, mask)

    @staticmethod
    def empty(bits: int) -> ConstantRange:
        return ConstantRange(bits, 0, 0)

    @staticmethod
    def single(bits: int, value: int) -> ConstantRange:
        mask = (1 << bits) - 1
        return ConstantRange(bits, value & mask, (value + 1) & mask)

    @staticmethod
    def non_empty(bits: int, lower: int, upper: int) -> ConstantRange:
        """[lower, upper), or the full set if they are equal."""
        mask = (1 << bits) - 1
        lower, upper = lower & mask, upper & mask
        if lower == upper:
            return ConstantRange.full(bits)
        return ConstantRange(bits, lower, upper)

    @property
    def mask(self) -> int:
        return (1 << self.bits) - 1

    @property
    def signed_min_value(self) -> int:
        return 1 << (self.bits - 1)

    @property
    def is_full(self) -> bool:
        return self.lower == self.upper == self.mask

    @property
    def is_empty(self) -> bool:
        return self.lower == self.upper == 0

    @property
    def is_upper_wrapped(self) -> bool:
        return self.lower > self.upper

    @property
    def is_wrapped(self) -> bool:
        return self.lower > self.upper and self.upper != 0

    def _signed(self, value: int) -> int:
        return value - (1 << self.bits) if value >> (self.bits - 1) else value

    @property
    def is_upper_sign_wrapped(self) -> bool:
        return self._signed(self.lower) > self._signed(self.upper)

    @property
    def is_sign_wrapped(self) -> bool:
        return self.is_upper_sign_wrapped and self.upper != self.signed_min_value

    @property
    def single_element(self) -> int | None:
        if (self.lower + 1) & self.mask == self.upper and not self.is_full:
            return self.lower
        return None

    def size(self) -> int:
        if self.is_full:
            return 1 << self.bits
        return (self.upper - self.lower) & self.mask

    def unsigned_max(self) -> int:
        if self.is_full or self.is_upper_wrapped:
            return self.mask
        return (self.upper - 1) & self.mask

    def unsigned_min(self) -> int:
        if self.is_full or self.is_wrapped:
            return 0
        return self.lower

    def signed_max(self) -> int:
        """As a signed number."""
        if self.is_full or self.is_upper_sign_wrapped:
            return (1 << (self.bits - 1)) - 1
        return self._signed((self.upper - 1) & self.mask)

    def signed_min(self) -> int:
        """As a signed number."""
        if self.is_full or self.is_sign_wrapped:
            return -(1 << (self.bits - 1))
        return self._signed(self.lower)

    def inverse(self) -> ConstantRange:
        if self.is_full:
            return ConstantRange.empty(self.bits)
        if self.is_empty:
            return ConstantRange.full(self.bits)
        return ConstantRange(self.bits, self.upper, self.lower)

    def contains_value(self, value: int) -> bool:
        value &= self.mask
        if self.is_full:
            return True
        if self.is_empty:
            return False
        if self.lower <= self.upper:
            return self.lower <= value < self.upper
        return value >= self.lower or value < self.upper

    def contains(self, other: ConstantRange) -> bool:
        if self.is_full or other.is_empty:
            return True
        if self.is_empty or other.is_full:
            return False
        if not self.is_upper_wrapped:
            if other.is_upper_wrapped:
                return False
            return self.lower <= other.lower and other.upper <= self.upper
        if not other.is_upper_wrapped:
            return other.upper <= self.upper or self.lower <= other.lower
        return other.upper <= self.upper and self.lower <= other.lower

    def _preferred(self, first: ConstantRange, second: ConstantRange) -> ConstantRange:
        return first if first.size() < second.size() else second

    def intersect(self, other: ConstantRange) -> ConstantRange:
        if self.is_empty or other.is_full:
            return self
        if other.is_empty or self.is_full:
            return other
        if not self.is_upper_wrapped and other.is_upper_wrapped:
            return other.intersect(self)
        bits = self.bits
        lower, upper = self.lower, self.upper
        other_lower, other_upper = other.lower, other.upper
        if not self.is_upper_wrapped and not other.is_upper_wrapped:
            if lower < other_lower:
                if upper <= other_lower:
                    return ConstantRange.empty(bits)
                if upper < other_upper:
                    return ConstantRange(bits, other_lower, upper)
                return other
            if upper < other_upper:
                return self
            if lower < other_upper:
                return ConstantRange(bits, lower, other_upper)
            return ConstantRange.empty(bits)
        if self.is_upper_wrapped and not other.is_upper_wrapped:
            if other_lower < upper:
                if other_upper < upper:
                    return other
                if other_upper <= lower:
                    return ConstantRange(bits, other_lower, upper)
                return self._preferred(self, other)
            if other_lower < lower:
                if other_upper <= lower:
                    return ConstantRange.empty(bits)
                return ConstantRange(bits, lower, other_upper)
            return other
        if other_upper < upper:
            if other_lower < upper:
                return self._preferred(self, other)
            if other_lower < lower:
                return ConstantRange(bits, lower, other_upper)
            return other
        if other_upper <= lower:
            if other_lower < lower:
                return self
            return ConstantRange(bits, other_lower, upper)
        return self._preferred(self, other)

    def union(self, other: ConstantRange) -> ConstantRange:
        if self.is_full or other.is_empty:
            return self
        if other.is_full or self.is_empty:
            return other
        if not self.is_upper_wrapped and other.is_upper_wrapped:
            return other.union(self)
        bits = self.bits
        lower, upper = self.lower, self.upper
        other_lower, other_upper = other.lower, other.upper
        if not self.is_upper_wrapped and not other.is_upper_wrapped:
            if other_upper < lower or upper < other_lower:
                return self._preferred(
                    ConstantRange(bits, lower, other_upper),
                    ConstantRange(bits, other_lower, upper),
                )
            new_lower = min(lower, other_lower)
            new_upper = (
                other_upper
                if ((other_upper - 1) & self.mask) > ((upper - 1) & self.mask)
                else upper
            )
            if new_lower == 0 and new_upper == 0:
                return ConstantRange.full(bits)
            return ConstantRange(bits, new_lower, new_upper)
        if not other.is_upper_wrapped:
            if other_upper <= upper or other_lower >= lower:
                return self
            if other_lower <= upper and lower <= other_upper:
                return ConstantRange.full(bits)
            if upper < other_lower and other_upper < lower:
                return self._preferred(
                    ConstantRange(bits, lower, other_upper),
                    ConstantRange(bits, other_lower, upper),
                )
            if upper < other_lower and lower <= other_upper:
                return ConstantRange(bits, other_lower, upper)
            return ConstantRange(bits, lower, other_upper)
        if other_lower <= upper or lower <= other_upper:
            return ConstantRange.full(bits)
        return ConstantRange(bits, min(lower, other_lower), max(upper, other_upper))

    def icmp(self, predicate: Predicate, other: ConstantRange) -> bool:
        """Whether every pair of values satisfies `predicate`."""
        if self.is_empty or other.is_empty:
            return True
        if predicate is Predicate.EQ:
            left, right = self.single_element, other.single_element
            return left is not None and left == right
        if predicate is Predicate.NE:
            return self.inverse().contains(other)
        if predicate is Predicate.ULT:
            return self.unsigned_max() < other.unsigned_min()
        if predicate is Predicate.ULE:
            return self.unsigned_max() <= other.unsigned_min()
        if predicate is Predicate.UGT:
            return self.unsigned_min() > other.unsigned_max()
        if predicate is Predicate.UGE:
            return self.unsigned_min() >= other.unsigned_max()
        if predicate is Predicate.SLT:
            return self.signed_max() < other.signed_min()
        if predicate is Predicate.SLE:
            return self.signed_max() <= other.signed_min()
        if predicate is Predicate.SGT:
            return self.signed_min() > other.signed_max()
        return self.signed_min() >= other.signed_max()


def exact_icmp_region(predicate: Predicate, bits: int, value: int) -> ConstantRange:
    """The set of X with `X predicate value` (makeExactICmpRegion)."""
    mask = (1 << bits) - 1
    value &= mask
    signed_min = 1 << (bits - 1)
    if predicate is Predicate.EQ:
        return ConstantRange.single(bits, value)
    if predicate is Predicate.NE:
        return ConstantRange.single(bits, value).inverse()
    if predicate is Predicate.ULT:
        if value == 0:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, 0, value)
    if predicate is Predicate.SLT:
        if value == signed_min:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, signed_min, value)
    if predicate is Predicate.ULE:
        return ConstantRange.non_empty(bits, 0, value + 1)
    if predicate is Predicate.SLE:
        return ConstantRange.non_empty(bits, signed_min, value + 1)
    if predicate is Predicate.UGT:
        if value == mask:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, (value + 1) & mask, 0)
    if predicate is Predicate.SGT:
        if value == signed_min - 1:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, (value + 1) & mask, signed_min)
    if predicate is Predicate.UGE:
        return ConstantRange.non_empty(bits, value, 0)
    assert predicate is Predicate.SGE
    return ConstantRange.non_empty(bits, value, signed_min)


def _bits(term: Term) -> int | None:
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


def _constant_range(constant: Constant, bits: int) -> ConstantRange:
    lanes = int_lanes(constant)
    if lanes is None:
        return ConstantRange.full(bits)
    result = ConstantRange.empty(bits)
    for lane in lanes:
        if isinstance(lane, PoisonValue):
            continue
        if isinstance(lane, UndefValue):
            return ConstantRange.full(bits)
        result = result.union(ConstantRange.single(bits, lane))
    return result


def parse_range(text: str) -> tuple[int, int, int] | None:
    """The width and bounds of a `range(iN lower, upper)` attribute."""
    try:
        typ, bounds = text.split(None, 1)
        lower, upper = (int(part) for part in bounds.split(","))
    except ValueError:
        return None
    if not typ.startswith("i"):
        return None
    return int(typ[1:]), lower, upper


def _attribute_range(attributes: tuple, bits: int) -> ConstantRange | None:
    for attribute in attributes:
        if attribute.name == "range" and isinstance(attribute.argument, str):
            parsed = parse_range(attribute.argument)
            if parsed is not None and parsed[0] == bits:
                return ConstantRange.non_empty(bits, parsed[1], parsed[2])
    return None


def _metadata_range(source: object, bits: int) -> ConstantRange | None:
    """`!range !{iN lower, iN upper, ...}`: the union of the pairs."""
    if not isinstance(source, LLVMSource):
        return None
    for kind, node in getattr(source.value, "metadata", ()):
        if kind != "range" or not isinstance(node, MDTuple):
            continue
        values = []
        for operand in node.operands:
            if not isinstance(operand, ValueAsMetadata) or not isinstance(
                operand.value, ConstantInt
            ):
                return None
            values.append(operand.value.value)
        result = ConstantRange.empty(bits)
        for index in range(0, len(values) - 1, 2):
            result = result.union(
                ConstantRange.non_empty(bits, values[index], values[index + 1])
            )
        return result
    return None


def annotated_range(ctx: SimplifyContext, term: Term) -> ConstantRange | None:
    """LLVM's getRange: the range metadata of an instruction, or the range
    attribute of an argument or of a call's result or callee."""
    bits = _bits(term)
    if bits is None or isinstance(term, Constant):
        return None
    argument = entry_argument(ctx, term)
    if argument is not None:
        return _attribute_range(argument.attributes, bits)
    operation = term.owner
    if not isinstance(operation, Operation):
        return None
    result = _metadata_range(operation.properties, bits)
    if operation.name is I_Call:
        source = operation.properties
        call = source.value if isinstance(source, LLVMSource) else None
        attributes = tuple(getattr(call, "return_attributes", ()))
        function = callee(operation)
        if function is not None:
            attributes += tuple(function.return_attributes)
        attribute = _attribute_range(attributes, bits)
        if attribute is not None:
            result = attribute if result is None else result.intersect(attribute)
    return result


def _binary_limits(
    name: object, left: Term, right: Term, flags: int, bits: int, prefer_signed: bool
) -> ConstantRange:
    """LLVM's setLimitsForBinOp."""
    mask = (1 << bits) - 1
    signed_min = 1 << (bits - 1)
    signed_max = signed_min - 1
    lower = upper = 0
    left_constant, right_constant = splat(left), splat(right)
    nsw, nuw, exact = (
        bool(flags & FLAG_NSW),
        bool(flags & FLAG_NUW),
        bool(flags & FLAG_EXACT),
    )
    if name is I_Sub and left_constant is not None:
        c = left_constant
        if prefer_signed and nsw and nuw:
            nuw = False
        if nuw:
            upper = c + 1
        elif nsw:
            if _to_signed(c, bits) < 0:
                lower = signed_min
                upper = c - signed_max
            else:
                lower = c - signed_max
                upper = signed_min
    elif name is I_Add and right_constant is not None and right_constant != 0:
        c = right_constant
        if prefer_signed and nsw and nuw:
            nuw = False
        if nuw:
            lower = c
        elif nsw:
            if _to_signed(c, bits) < 0:
                lower = signed_min
                upper = signed_max + c + 1
            else:
                lower = signed_min + c
                upper = signed_max + 1
    elif name is I_And:
        if right_constant is not None:
            upper = right_constant + 1
        if is_known_negation(left, right):
            upper = signed_min + 1
    elif name is I_Or and right_constant is not None:
        lower = right_constant
    elif name is I_AShr:
        if right_constant is not None and right_constant < bits:
            lower = (-(signed_min) >> right_constant) & mask
            upper = (signed_max >> right_constant) + 1
        elif left_constant is not None:
            c = left_constant
            shift = bits - 1
            if c != 0 and exact:
                shift = (c & -c).bit_length() - 1
            if _to_signed(c, bits) < 0:
                lower = c
                upper = (_to_signed(c, bits) >> shift) + 1
            else:
                lower = c >> shift
                upper = c + 1
    elif name is I_LShr:
        if right_constant is not None and right_constant < bits:
            upper = (mask >> right_constant) + 1
        elif left_constant is not None:
            c = left_constant
            shift = bits - 1
            if c != 0 and exact:
                shift = (c & -c).bit_length() - 1
            lower = c >> shift
            upper = c + 1
    elif name is I_Shl:
        if left_constant is not None:
            c = left_constant
            if nuw:
                lower = c
                leading_zeros = bits - c.bit_length()
                upper = ((c << leading_zeros) & mask) + 1
            elif nsw:
                if _to_signed(c, bits) < 0:
                    leading_ones = bits - (~c & mask).bit_length()
                    lower = (c << (leading_ones - 1)) & mask
                    upper = c + 1
                else:
                    leading_zeros = bits - c.bit_length()
                    lower = c
                    upper = ((c << (leading_zeros - 1)) & mask) + 1
            else:
                if c & 1:
                    lower = 1
                ones = c.bit_count()
                upper = ((mask << (bits - ones)) & mask) + 1
        elif right_constant is not None and right_constant < bits:
            upper = ((mask << right_constant) & mask) + 1
    elif name is I_SDiv:
        if right_constant is not None:
            c = _to_signed(right_constant, bits)
            if c == -1:
                lower = -signed_max
                upper = signed_max + 1
            elif bits - right_constant.bit_length() < bits - 1:
                low = _truncating_division(-signed_min, c)
                high = _truncating_division(signed_max, c)
                if low > high:
                    low, high = high, low
                lower, upper = low, high + 1
        elif left_constant is not None:
            c = _to_signed(left_constant, bits)
            if left_constant == signed_min:
                lower = left_constant
                upper = (left_constant >> 1) + 1
            else:
                upper = abs(c) + 1
                lower = -upper + 1
    elif name is I_UDiv:
        if right_constant is not None and right_constant != 0:
            upper = mask // right_constant + 1
        elif left_constant is not None:
            upper = left_constant + 1
    elif name is I_SRem:
        if right_constant is not None:
            upper = abs(_to_signed(right_constant, bits))
            lower = -upper + 1
        elif left_constant is not None:
            c = _to_signed(left_constant, bits)
            if c < 0:
                upper = 1
                lower = c
            else:
                upper = c + 1
    elif name is I_URem:
        if right_constant is not None:
            upper = right_constant
        elif left_constant is not None:
            upper = left_constant + 1
    return ConstantRange.non_empty(bits, lower, upper)


def _to_signed(value: int, bits: int) -> int:
    return value - (1 << bits) if value >> (bits - 1) else value


def _truncating_division(dividend: int, divisor: int) -> int:
    quotient = abs(dividend) // abs(divisor)
    return quotient if (dividend < 0) == (divisor < 0) else -quotient


_BINARY = frozenset(
    (I_Add, I_Sub, I_And, I_Or, I_AShr, I_LShr, I_Shl, I_SDiv, I_UDiv, I_SRem, I_URem)
)


def _intrinsic_range(term: Term, bits: int) -> ConstantRange | None:
    """LLVM's getRangeForIntrinsic for the intrinsics the rules use."""
    found = intrinsic(term)
    if found is None:
        return None
    name, arguments, _callee = found
    mask = (1 << bits) - 1
    signed_min = 1 << (bits - 1)
    if name in ("llvm.ctpop", "llvm.ctlz", "llvm.cttz"):
        return ConstantRange.non_empty(bits, 0, bits + 1)
    if name in ("llvm.umin", "llvm.umax", "llvm.smin", "llvm.smax"):
        constant = None
        for argument in arguments[:2]:
            constant = splat(argument)
            if constant is not None:
                break
        if constant is None:
            return None
        if name == "llvm.umin":
            return ConstantRange.non_empty(bits, 0, constant + 1)
        if name == "llvm.umax":
            return ConstantRange.non_empty(bits, constant, 0)
        if name == "llvm.smin":
            return ConstantRange.non_empty(bits, signed_min, constant + 1)
        return ConstantRange.non_empty(bits, constant, signed_min)
    if name == "llvm.abs":
        poison = splat(arguments[1]) if len(arguments) > 1 else None
        if poison == 1:
            return ConstantRange.non_empty(bits, 0, signed_min)
        return ConstantRange.non_empty(bits, 0, signed_min + 1)
    if name == "llvm.uadd.sat":
        constant = splat(arguments[1]) if len(arguments) > 1 else None
        if constant is not None:
            return ConstantRange.non_empty(bits, constant, 0)
    if name == "llvm.usub.sat":
        constant = splat(arguments[0]) if arguments else None
        if constant is not None:
            return ConstantRange.non_empty(bits, 0, constant + 1)
        constant = splat(arguments[1]) if len(arguments) > 1 else None
        if constant is not None:
            return ConstantRange.non_empty(bits, 0, (mask - constant) + 2)
    return None


def constant_range(
    ctx: SimplifyContext, term: Term, for_signed: bool, depth: int = 0
) -> ConstantRange:
    """LLVM's computeConstantRange."""
    bits = _bits(term)
    assert bits is not None
    if depth >= 6:
        return ConstantRange.full(bits)
    constant = as_constant(term)
    if constant is not None:
        return _constant_range(constant, bits)
    result = ConstantRange.full(bits)
    assert not isinstance(term, Constant)
    operation = term.owner
    name = operation.name
    if name in _BINARY:
        operands = binary_operands(term, name)
        assert operands is not None and isinstance(operation, Operation)
        result = _binary_limits(
            name,
            operands[0],
            operands[1],
            property_flags(operation.properties),
            bits,
            for_signed,
        )
    elif name is I_Select:
        assert isinstance(operation, Operation)
        true_range = constant_range(
            ctx, operation.operands[1].value, for_signed, depth + 1
        )
        false_range = constant_range(
            ctx, operation.operands[2].value, for_signed, depth + 1
        )
        result = true_range.union(false_range)
    elif name is I_Call:
        intrinsic_range = _intrinsic_range(term, bits)
        if intrinsic_range is not None:
            result = intrinsic_range
    annotated = annotated_range(ctx, term)
    if annotated is not None:
        result = result.intersect(annotated)
    return result


def allowed_icmp_region(predicate: Predicate, other: ConstantRange) -> ConstantRange:
    """The values X with `X predicate Y` for some Y in `other`
    (makeAllowedICmpRegion)."""
    bits = other.bits
    if other.is_empty:
        return other
    mask = other.mask
    signed_min = 1 << (bits - 1)
    if predicate is Predicate.EQ:
        return other
    if predicate is Predicate.NE:
        element = other.single_element
        if element is not None:
            return ConstantRange.single(bits, element).inverse()
        return ConstantRange.full(bits)
    if predicate is Predicate.ULT:
        maximum = other.unsigned_max()
        if maximum == 0:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, 0, maximum)
    if predicate is Predicate.SLT:
        maximum = other.signed_max() & mask
        if maximum == signed_min:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, signed_min, maximum)
    if predicate is Predicate.ULE:
        return ConstantRange.non_empty(bits, 0, other.unsigned_max() + 1)
    if predicate is Predicate.SLE:
        return ConstantRange.non_empty(
            bits, signed_min, (other.signed_max() + 1) & mask
        )
    if predicate is Predicate.UGT:
        minimum = other.unsigned_min()
        if minimum == mask:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, minimum + 1, 0)
    if predicate is Predicate.SGT:
        minimum = other.signed_min() & mask
        if minimum == signed_min - 1:
            return ConstantRange.empty(bits)
        return ConstantRange(bits, (minimum + 1) & mask, signed_min)
    if predicate is Predicate.UGE:
        return ConstantRange.non_empty(bits, other.unsigned_min(), 0)
    assert predicate is Predicate.SGE
    return ConstantRange.non_empty(bits, other.signed_min() & mask, signed_min)
