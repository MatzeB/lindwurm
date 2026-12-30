//! LLVM's ConstantRange, and computeConstantRange of generic MIR terms (Python's
//! `isel/simplify/constant_range.py`).
//!
//! A [`ConstantRange`] is the half-open interval [lower, upper) of `bits`-wide integers modulo
//! 2**bits, which may wrap around; lower == upper means the full set when both are the maximum
//! and the empty set when both are 0, as in LLVM. The set operations follow LLVM's (smallest
//! preferred range).
//!
//! [`constant_range`] is computeConstantRange: what setLimitsForBinOp knows of binary operations
//! with a constant operand, intrinsic results, selects, range metadata and range attributes of
//! arguments and calls.
use super::binary::is_known_negation;
use super::constant::Const;
use super::context::{
    FLAG_EXACT, FLAG_NSW, FLAG_NUW, IntLane, Props, Sx, Term, argument_attributes, as_constant,
    binary_operands, declared_function, entry_argument, int_lanes, intrinsic, property_flags,
    scalar, splat, term_type,
};
use crate::ir::{OperationId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{DataValue, GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Signed, ToPrimitive, Zero};

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct ConstantRange {
    pub bits: u32,
    pub lower: BigInt,
    pub upper: BigInt,
}

fn ones(bits: u32) -> BigInt {
    (BigInt::one() << bits) - 1
}

impl ConstantRange {
    pub fn new(bits: u32, lower: BigInt, upper: BigInt) -> Self {
        Self { bits, lower, upper }
    }

    pub fn full(bits: u32) -> Self {
        Self::new(bits, ones(bits), ones(bits))
    }

    pub fn empty(bits: u32) -> Self {
        Self::new(bits, BigInt::zero(), BigInt::zero())
    }

    pub fn single(bits: u32, value: &BigInt) -> Self {
        let mask = ones(bits);
        Self::new(bits, value & &mask, (value + 1) & mask)
    }

    /// [lower, upper), or the full set if they are equal.
    pub fn non_empty(bits: u32, lower: &BigInt, upper: &BigInt) -> Self {
        let mask = ones(bits);
        let (lower, upper) = (lower & &mask, upper & &mask);
        if lower == upper {
            return Self::full(bits);
        }
        Self::new(bits, lower, upper)
    }

    pub fn mask(&self) -> BigInt {
        ones(self.bits)
    }

    pub fn signed_min_value(&self) -> BigInt {
        BigInt::one() << (self.bits - 1)
    }

    pub fn is_full(&self) -> bool {
        self.lower == self.upper && self.upper == self.mask()
    }

    pub fn is_empty(&self) -> bool {
        self.lower == self.upper && self.upper.is_zero()
    }

    pub fn is_upper_wrapped(&self) -> bool {
        self.lower > self.upper
    }

    pub fn is_wrapped(&self) -> bool {
        self.lower > self.upper && !self.upper.is_zero()
    }

    fn signed(&self, value: &BigInt) -> BigInt {
        if (value >> (self.bits - 1)).is_zero() {
            value.clone()
        } else {
            value - (BigInt::one() << self.bits)
        }
    }

    pub fn is_upper_sign_wrapped(&self) -> bool {
        self.signed(&self.lower) > self.signed(&self.upper)
    }

    pub fn is_sign_wrapped(&self) -> bool {
        self.is_upper_sign_wrapped() && self.upper != self.signed_min_value()
    }

    pub fn single_element(&self) -> Option<BigInt> {
        if (&self.lower + 1) & self.mask() == self.upper && !self.is_full() {
            return Some(self.lower.clone());
        }
        None
    }

    pub fn size(&self) -> BigInt {
        if self.is_full() {
            return BigInt::one() << self.bits;
        }
        (&self.upper - &self.lower) & self.mask()
    }

    pub fn unsigned_max(&self) -> BigInt {
        if self.is_full() || self.is_upper_wrapped() {
            return self.mask();
        }
        (&self.upper - 1) & self.mask()
    }

    pub fn unsigned_min(&self) -> BigInt {
        if self.is_full() || self.is_wrapped() {
            return BigInt::zero();
        }
        self.lower.clone()
    }

    /// As a signed number.
    pub fn signed_max(&self) -> BigInt {
        if self.is_full() || self.is_upper_sign_wrapped() {
            return (BigInt::one() << (self.bits - 1)) - 1;
        }
        self.signed(&((&self.upper - 1) & self.mask()))
    }

    /// As a signed number.
    pub fn signed_min(&self) -> BigInt {
        if self.is_full() || self.is_sign_wrapped() {
            return -(BigInt::one() << (self.bits - 1));
        }
        self.signed(&self.lower)
    }

    pub fn inverse(&self) -> Self {
        if self.is_full() {
            return Self::empty(self.bits);
        }
        if self.is_empty() {
            return Self::full(self.bits);
        }
        Self::new(self.bits, self.upper.clone(), self.lower.clone())
    }

    pub fn contains_value(&self, value: &BigInt) -> bool {
        let value = value & self.mask();
        if self.is_full() {
            return true;
        }
        if self.is_empty() {
            return false;
        }
        if self.lower <= self.upper {
            return self.lower <= value && value < self.upper;
        }
        value >= self.lower || value < self.upper
    }

    pub fn contains(&self, other: &Self) -> bool {
        if self.is_full() || other.is_empty() {
            return true;
        }
        if self.is_empty() || other.is_full() {
            return false;
        }
        if !self.is_upper_wrapped() {
            if other.is_upper_wrapped() {
                return false;
            }
            return self.lower <= other.lower && other.upper <= self.upper;
        }
        if !other.is_upper_wrapped() {
            return other.upper <= self.upper || self.lower <= other.lower;
        }
        other.upper <= self.upper && self.lower <= other.lower
    }

    fn preferred(first: &Self, second: &Self) -> Self {
        if first.size() < second.size() {
            first.clone()
        } else {
            second.clone()
        }
    }

    pub fn intersect(&self, other: &Self) -> Self {
        if self.is_empty() || other.is_full() {
            return self.clone();
        }
        if other.is_empty() || self.is_full() {
            return other.clone();
        }
        if !self.is_upper_wrapped() && other.is_upper_wrapped() {
            return other.intersect(self);
        }
        let bits = self.bits;
        let (lower, upper) = (&self.lower, &self.upper);
        let (other_lower, other_upper) = (&other.lower, &other.upper);
        let range = |lower: &BigInt, upper: &BigInt| Self::new(bits, lower.clone(), upper.clone());
        if !self.is_upper_wrapped() && !other.is_upper_wrapped() {
            if lower < other_lower {
                if upper <= other_lower {
                    return Self::empty(bits);
                }
                if upper < other_upper {
                    return range(other_lower, upper);
                }
                return other.clone();
            }
            if upper < other_upper {
                return self.clone();
            }
            if lower < other_upper {
                return range(lower, other_upper);
            }
            return Self::empty(bits);
        }
        if self.is_upper_wrapped() && !other.is_upper_wrapped() {
            if other_lower < upper {
                if other_upper < upper {
                    return other.clone();
                }
                if other_upper <= lower {
                    return range(other_lower, upper);
                }
                return Self::preferred(self, other);
            }
            if other_lower < lower {
                if other_upper <= lower {
                    return Self::empty(bits);
                }
                return range(lower, other_upper);
            }
            return other.clone();
        }
        if other_upper < upper {
            if other_lower < upper {
                return Self::preferred(self, other);
            }
            if other_lower < lower {
                return range(lower, other_upper);
            }
            return other.clone();
        }
        if other_upper <= lower {
            if other_lower < lower {
                return self.clone();
            }
            return range(other_lower, upper);
        }
        Self::preferred(self, other)
    }

    pub fn union(&self, other: &Self) -> Self {
        if self.is_full() || other.is_empty() {
            return self.clone();
        }
        if other.is_full() || self.is_empty() {
            return other.clone();
        }
        if !self.is_upper_wrapped() && other.is_upper_wrapped() {
            return other.union(self);
        }
        let bits = self.bits;
        let (lower, upper) = (&self.lower, &self.upper);
        let (other_lower, other_upper) = (&other.lower, &other.upper);
        let range = |lower: &BigInt, upper: &BigInt| Self::new(bits, lower.clone(), upper.clone());
        if !self.is_upper_wrapped() && !other.is_upper_wrapped() {
            if other_upper < lower || upper < other_lower {
                return Self::preferred(&range(lower, other_upper), &range(other_lower, upper));
            }
            let new_lower = lower.min(other_lower);
            let mask = self.mask();
            let new_upper = if ((other_upper - 1) & &mask) > ((upper - 1) & &mask) {
                other_upper
            } else {
                upper
            };
            if new_lower.is_zero() && new_upper.is_zero() {
                return Self::full(bits);
            }
            return range(new_lower, new_upper);
        }
        if !other.is_upper_wrapped() {
            if other_upper <= upper || other_lower >= lower {
                return self.clone();
            }
            if other_lower <= upper && lower <= other_upper {
                return Self::full(bits);
            }
            if upper < other_lower && other_upper < lower {
                return Self::preferred(&range(lower, other_upper), &range(other_lower, upper));
            }
            if upper < other_lower && lower <= other_upper {
                return range(other_lower, upper);
            }
            return range(lower, other_upper);
        }
        if other_lower <= upper || lower <= other_upper {
            return Self::full(bits);
        }
        range(lower.min(other_lower), upper.max(other_upper))
    }

    /// Whether every pair of values satisfies `predicate`.
    pub fn icmp(&self, predicate: Predicate, other: &Self) -> bool {
        if self.is_empty() || other.is_empty() {
            return true;
        }
        match predicate {
            Predicate::Eq => {
                let (left, right) = (self.single_element(), other.single_element());
                left.is_some() && left == right
            }
            Predicate::Ne => self.inverse().contains(other),
            Predicate::Ult => self.unsigned_max() < other.unsigned_min(),
            Predicate::Ule => self.unsigned_max() <= other.unsigned_min(),
            Predicate::Ugt => self.unsigned_min() > other.unsigned_max(),
            Predicate::Uge => self.unsigned_min() >= other.unsigned_max(),
            Predicate::Slt => self.signed_max() < other.signed_min(),
            Predicate::Sle => self.signed_max() <= other.signed_min(),
            Predicate::Sgt => self.signed_min() > other.signed_max(),
            _ => self.signed_min() >= other.signed_max(),
        }
    }
}

/// The set of X with `X predicate value` (makeExactICmpRegion).
pub fn exact_icmp_region(predicate: Predicate, bits: u32, value: &BigInt) -> ConstantRange {
    let mask = ones(bits);
    let value = value & &mask;
    let signed_min = BigInt::one() << (bits - 1);
    let range = ConstantRange::new;
    match predicate {
        Predicate::Eq => ConstantRange::single(bits, &value),
        Predicate::Ne => ConstantRange::single(bits, &value).inverse(),
        Predicate::Ult => {
            if value.is_zero() {
                return ConstantRange::empty(bits);
            }
            range(bits, BigInt::zero(), value)
        }
        Predicate::Slt => {
            if value == signed_min {
                return ConstantRange::empty(bits);
            }
            range(bits, signed_min, value)
        }
        Predicate::Ule => ConstantRange::non_empty(bits, &BigInt::zero(), &(value + 1)),
        Predicate::Sle => ConstantRange::non_empty(bits, &signed_min, &(value + 1)),
        Predicate::Ugt => {
            if value == mask {
                return ConstantRange::empty(bits);
            }
            range(bits, (value + 1) & mask, BigInt::zero())
        }
        Predicate::Sgt => {
            if value == &signed_min - 1 {
                return ConstantRange::empty(bits);
            }
            range(bits, (value + 1) & mask, signed_min)
        }
        Predicate::Uge => ConstantRange::non_empty(bits, &value, &BigInt::zero()),
        Predicate::Sge => ConstantRange::non_empty(bits, &value, &signed_min),
        other => panic!("AssertionError: {other:?} is no integer predicate"),
    }
}

fn bits_of(sx: &Sx<'_>, term: &Term) -> Option<u32> {
    match scalar(&term_type(sx, term)?) {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

fn constant_range_of(constant: &Const, bits: u32) -> ConstantRange {
    let Some(lanes) = int_lanes(constant) else {
        return ConstantRange::full(bits);
    };
    let mut result = ConstantRange::empty(bits);
    for lane in lanes {
        match lane {
            IntLane::Poison => continue,
            IntLane::Undef => return ConstantRange::full(bits),
            IntLane::Int(value) => result = result.union(&ConstantRange::single(bits, &value)),
        }
    }
    result
}

/// Python's `int()` of a decimal: surrounding whitespace, a sign and underscores between digits.
fn python_int(text: &str) -> Option<BigInt> {
    let text = text.trim();
    let (negative, digits) = match text.as_bytes().first() {
        Some(b'-') => (true, &text[1..]),
        Some(b'+') => (false, &text[1..]),
        _ => (false, text),
    };
    if digits.is_empty()
        || !digits.bytes().all(|c| c.is_ascii_digit() || c == b'_')
        || digits.starts_with('_')
        || digits.ends_with('_')
        || digits.contains("__")
    {
        return None;
    }
    let value: BigInt = digits.replace('_', "").parse().ok()?;
    Some(if negative { -value } else { value })
}

/// The width and bounds of a `range(iN lower, upper)` attribute.
pub fn parse_range(text: &str) -> Option<(u32, BigInt, BigInt)> {
    let text = text.trim_start();
    let split = text.find(char::is_whitespace)?;
    let (ty, bounds) = (&text[..split], text[split..].trim_start());
    if bounds.is_empty() {
        return None;
    }
    let parts: Vec<&str> = bounds.split(',').collect();
    let [lower, upper] = parts[..] else {
        return None;
    };
    let (lower, upper) = (python_int(lower)?, python_int(upper)?);
    let bits = ty.strip_prefix('i')?.parse().ok()?;
    Some((bits, lower, upper))
}

/// An attribute as Python's `Attribute` holds it: its name, argument and kind.
#[derive(Clone, Debug, PartialEq)]
pub struct AttributeView {
    pub name: crate::bytes::ByteString,
    pub argument: AttributeArgument,
    pub is_string: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub enum AttributeArgument {
    None,
    Integer(BigInt),
    Text(crate::bytes::ByteString),
    /// A type argument, as the MIR spells an LLVM IR type.
    Type(Option<crate::mir::LlvmType>),
}

/// An attribute of the MIR's call records, `Attribute(name=..., argument=..., is_string=...)`.
pub fn attribute_of_data(data: &DataValue) -> Option<AttributeView> {
    let DataValue::Constructor(_, fields) = data else {
        return None;
    };
    let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
    let Some(DataValue::String(name)) = field("name") else {
        return None;
    };
    let argument = match field("argument") {
        None | Some(DataValue::Null) => AttributeArgument::None,
        Some(DataValue::Number(n)) => AttributeArgument::Integer(n.parse().ok()?),
        Some(DataValue::String(text)) => AttributeArgument::Text(text.clone()),
        Some(DataValue::Type(ty)) => AttributeArgument::Type(super::context::logical_type(ty)),
        Some(_) => return None,
    };
    let is_string = matches!(field("is_string"), Some(DataValue::Bool(true)));
    Some(AttributeView {
        name: name.clone(),
        argument,
        is_string,
    })
}

/// An attribute of the LLVM IR as Python's parser gives it: integer arguments as integers, type
/// arguments as types, and other parenthesized arguments as the text between the parentheses.
pub fn attribute_of_llvm(
    types: &crate::llvm_ir::TypeTable,
    attribute: &crate::llvm_ir::Attribute,
) -> AttributeView {
    use crate::llvm_ir::Attribute as A;
    let named = |name: String, argument| AttributeView {
        name: name.into(),
        argument,
        is_string: false,
    };
    match attribute {
        A::String { name, value } => AttributeView {
            name: name.as_slice().into(),
            argument: value.as_ref().map_or(AttributeArgument::None, |v| {
                AttributeArgument::Text(v.as_slice().into())
            }),
            is_string: true,
        },
        A::Flag(kind) => named(kind.to_string(), AttributeArgument::None),
        A::Integer { kind, value } => named(
            kind.to_string(),
            AttributeArgument::Integer(BigInt::from(*value)),
        ),
        A::Type { kind, ty } => named(
            kind.to_string(),
            AttributeArgument::Type(crate::mir::LlvmType::from_llvm(types, &types[*ty])),
        ),
        A::Range {
            bit_width,
            lower,
            upper,
        } => named(
            "range".into(),
            AttributeArgument::Text(format!("i{bit_width} {}, {}", lower, upper).into()),
        ),
        A::AllocationKind(kinds) => named(
            "allockind".into(),
            AttributeArgument::Text(
                format!(
                    "\"{}\"",
                    kinds
                        .iter()
                        .map(|kind| kind.to_string())
                        .collect::<Vec<_>>()
                        .join(",")
                )
                .into(),
            ),
        ),
        other => named(
            other
                .kind()
                .map(|kind| kind.to_string())
                .unwrap_or_default(),
            AttributeArgument::Text(String::new().into()),
        ),
    }
}

fn attribute_range(attributes: &[AttributeView], bits: u32) -> Option<ConstantRange> {
    for attribute in attributes {
        if attribute.name == "range"
            && let AttributeArgument::Text(text) = &attribute.argument
            && let Some((width, lower, upper)) = text.to_str().and_then(parse_range)
            && width == bits
        {
            return Some(ConstantRange::non_empty(bits, &lower, &upper));
        }
    }
    None
}

/// `!range !{iN lower, iN upper, ...}`, which llvm2mir keeps as the attribute `range`: the union
/// of the pairs.
fn metadata_range(sx: &Sx<'_>, operation: OperationId, bits: u32) -> Option<ConstantRange> {
    let values = matchers::range_bounds(sx.mir, operation)?;
    if values.is_empty() {
        return None;
    }
    let mut result = ConstantRange::empty(bits);
    for pair in values.windows(2).step_by(2) {
        result = result.union(&ConstantRange::non_empty(
            bits,
            &BigInt::from(pair[0]),
            &BigInt::from(pair[1]),
        ));
    }
    Some(result)
}

/// The return attributes of a call record and those of its callee it carries
/// (`g.call_properties(operation).return_attributes`, `.callee_return_attributes`).
pub fn call_return_attributes<'a>(
    sx: &Sx<'a>,
    operation: OperationId,
) -> Option<(&'a [DataValue], &'a [DataValue])> {
    Some(match sx.generic(operation) {
        GenericProps::Call(r) => (&r.return_attributes, &r.callee_return_attributes),
        GenericProps::BuiltinCall(r) => (&r.return_attributes, &r.callee_return_attributes),
        GenericProps::InlineAsmCall(r) => (&r.return_attributes, &r.callee_return_attributes),
        _ => return None,
    })
}

/// The LLVM function an ordinary call calls directly (Python's `callee()` of an `I_Call`).
pub fn direct_callee(sx: &Sx<'_>, operation: OperationId) -> Option<crate::llvm_ir::FunctionId> {
    let name = matchers::direct_callee(sx.mir, operation)?;
    declared_function(sx, name)
}

/// LLVM's getRange: the range metadata of an instruction, or the range attribute of an argument
/// or of a call's result or callee.
pub fn annotated_range(sx: &Sx<'_>, term: &Term) -> Option<ConstantRange> {
    let bits = bits_of(sx, term)?;
    let Term::Value(value) = term else {
        return None;
    };
    if let Some(index) = entry_argument(sx, term) {
        let attributes: Vec<AttributeView> = match (argument_attributes(sx, index), sx.data) {
            (Some(attributes), Some(data)) => attributes
                .iter()
                .map(|a| attribute_of_llvm(data.types(), a))
                .collect(),
            _ => Vec::new(),
        };
        return attribute_range(&attributes, bits);
    }
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return None;
    };
    let mut result = metadata_range(sx, operation, bits);
    let name = GenericOp::from_id(sx.opcode(operation));
    if matches!(
        name,
        Some(GenericOp::Call | GenericOp::BuiltinCall | GenericOp::InlineAsmCall)
    ) {
        let (own, callee) = call_return_attributes(sx, operation).expect("call properties");
        let mut attributes: Vec<AttributeView> = own.iter().filter_map(attribute_of_data).collect();
        if name == Some(GenericOp::BuiltinCall) {
            attributes.extend(callee.iter().filter_map(attribute_of_data));
        } else if let Some(function) = direct_callee(sx, operation)
            && let Some(data) = sx.data
            && let Ok(function) = data.function(function)
        {
            attributes.extend(
                function
                    .return_attributes()
                    .iter()
                    .map(|a| attribute_of_llvm(data.types(), a)),
            );
        }
        if let Some(attribute) = attribute_range(&attributes, bits) {
            result = Some(match result {
                None => attribute,
                Some(result) => result.intersect(&attribute),
            });
        }
    }
    result
}

fn to_signed(value: &BigInt, bits: u32) -> BigInt {
    if (value >> (bits - 1)).is_zero() {
        value.clone()
    } else {
        value - (BigInt::one() << bits)
    }
}

fn truncating_division(dividend: &BigInt, divisor: &BigInt) -> BigInt {
    let quotient = dividend.abs() / divisor.abs();
    if dividend.is_negative() == divisor.is_negative() {
        quotient
    } else {
        -quotient
    }
}

/// The number of trailing zeros of a nonzero value, `(c & -c).bit_length() - 1`.
fn trailing_zeros(value: &BigInt) -> u32 {
    value.trailing_zeros().expect("a nonzero value") as u32
}

fn bit_length(value: &BigInt) -> u32 {
    value.bits() as u32
}

/// LLVM's setLimitsForBinOp.
#[allow(clippy::too_many_arguments)] // Python's _binary_limits()
fn binary_limits(
    sx: &Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    flags: u32,
    bits: u32,
    prefer_signed: bool,
) -> ConstantRange {
    let mask = ones(bits);
    let signed_min = BigInt::one() << (bits - 1);
    let signed_max = &signed_min - 1;
    let mut lower = BigInt::zero();
    let mut upper = BigInt::zero();
    let (left_constant, right_constant) = (splat(sx, left), splat(sx, right));
    let nsw = flags & FLAG_NSW != 0;
    let mut nuw = flags & FLAG_NUW != 0;
    let exact = flags & FLAG_EXACT != 0;
    use GenericOp::*;
    if name == Sub
        && let Some(c) = &left_constant
    {
        if prefer_signed && nsw && nuw {
            nuw = false;
        }
        if nuw {
            upper = c + 1;
        } else if nsw {
            if to_signed(c, bits).is_negative() {
                lower = signed_min.clone();
                upper = c - &signed_max;
            } else {
                lower = c - &signed_max;
                upper = signed_min.clone();
            }
        }
    } else if name == Add
        && let Some(c) = right_constant.as_ref().filter(|c| !c.is_zero())
    {
        if prefer_signed && nsw && nuw {
            nuw = false;
        }
        if nuw {
            lower = c.clone();
        } else if nsw {
            if to_signed(c, bits).is_negative() {
                lower = signed_min.clone();
                upper = &signed_max + c + 1;
            } else {
                lower = &signed_min + c;
                upper = &signed_max + 1;
            }
        }
    } else if name == And {
        if let Some(c) = &right_constant {
            upper = c + 1;
        }
        if is_known_negation(sx, left, right, false) {
            upper = &signed_min + 1;
        }
    } else if name == Or
        && let Some(c) = &right_constant
    {
        lower = c.clone();
    } else if name == Ashr {
        if let Some(amount) = right_constant
            .as_ref()
            .filter(|c| **c < BigInt::from(bits))
            .and_then(|c| c.to_usize())
        {
            lower = (-(&signed_min) >> amount) & &mask;
            upper = (&signed_max >> amount) + 1;
        } else if let Some(c) = &left_constant {
            let mut shift = bits - 1;
            if !c.is_zero() && exact {
                shift = trailing_zeros(c);
            }
            if to_signed(c, bits).is_negative() {
                lower = c.clone();
                upper = (to_signed(c, bits) >> shift) + 1;
            } else {
                lower = c >> shift;
                upper = c + 1;
            }
        }
    } else if name == Lshr {
        if let Some(amount) = right_constant
            .as_ref()
            .filter(|c| **c < BigInt::from(bits))
            .and_then(|c| c.to_usize())
        {
            upper = (&mask >> amount) + 1;
        } else if let Some(c) = &left_constant {
            let mut shift = bits - 1;
            if !c.is_zero() && exact {
                shift = trailing_zeros(c);
            }
            lower = c >> shift;
            upper = c + 1;
        }
    } else if name == Shl {
        if let Some(c) = &left_constant {
            if nuw {
                lower = c.clone();
                let leading_zeros = bits - bit_length(c);
                upper = ((c << leading_zeros) & &mask) + 1;
            } else if nsw {
                if to_signed(c, bits).is_negative() {
                    let leading_ones = bits - bit_length(&(&mask ^ c));
                    lower = (c << (leading_ones - 1)) & &mask;
                    upper = c + 1;
                } else {
                    let leading_zeros = bits - bit_length(c);
                    lower = c.clone();
                    upper = ((c << (leading_zeros - 1)) & &mask) + 1;
                }
            } else {
                if c.bit(0) {
                    lower = BigInt::one();
                }
                let ones = c.magnitude().count_ones() as u32;
                upper = ((&mask << (bits - ones)) & &mask) + 1;
            }
        } else if let Some(amount) = right_constant
            .as_ref()
            .filter(|c| **c < BigInt::from(bits))
            .and_then(|c| c.to_usize())
        {
            upper = ((&mask << amount) & &mask) + 1;
        }
    } else if name == Sdiv {
        if let Some(rc) = &right_constant {
            let c = to_signed(rc, bits);
            if c == -BigInt::one() {
                lower = -&signed_max;
                upper = &signed_max + 1;
            } else if bits - bit_length(rc) < bits - 1 {
                let mut low = truncating_division(&-(&signed_min), &c);
                let mut high = truncating_division(&signed_max, &c);
                if low > high {
                    std::mem::swap(&mut low, &mut high);
                }
                lower = low;
                upper = high + 1;
            }
        } else if let Some(lc) = &left_constant {
            let c = to_signed(lc, bits);
            if *lc == signed_min {
                lower = lc.clone();
                upper = (lc >> 1) + 1;
            } else {
                upper = c.abs() + 1;
                lower = -&upper + 1;
            }
        }
    } else if name == Udiv {
        if let Some(rc) = right_constant.as_ref().filter(|c| !c.is_zero()) {
            upper = &mask / rc + 1;
        } else if let Some(lc) = &left_constant {
            upper = lc + 1;
        }
    } else if name == Srem {
        if let Some(rc) = &right_constant {
            upper = to_signed(rc, bits).abs();
            lower = -&upper + 1;
        } else if let Some(lc) = &left_constant {
            let c = to_signed(lc, bits);
            if c.is_negative() {
                upper = BigInt::one();
                lower = c;
            } else {
                upper = c + 1;
            }
        }
    } else if name == Urem {
        if let Some(rc) = &right_constant {
            upper = rc.clone();
        } else if let Some(lc) = &left_constant {
            upper = lc + 1;
        }
    }
    ConstantRange::non_empty(bits, &lower, &upper)
}

const BINARY: [GenericOp; 11] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Ashr,
    GenericOp::Lshr,
    GenericOp::Shl,
    GenericOp::Sdiv,
    GenericOp::Udiv,
    GenericOp::Srem,
    GenericOp::Urem,
];

/// LLVM's getRangeForIntrinsic for the intrinsics the rules use.
fn intrinsic_range(sx: &Sx<'_>, term: &Term, bits: u32) -> Option<ConstantRange> {
    let (name, arguments) = intrinsic(sx, term)?;
    let argument = |index: usize| arguments.get(index).map(|&v| Term::Value(v));
    let splat_of = |index: usize| argument(index).and_then(|a| splat(sx, &a));
    let mask = ones(bits);
    let signed_min = BigInt::one() << (bits - 1);
    let zero = BigInt::zero();
    match name.as_str() {
        "llvm.ctpop" | "llvm.ctlz" | "llvm.cttz" => {
            return Some(ConstantRange::non_empty(
                bits,
                &zero,
                &BigInt::from(bits + 1),
            ));
        }
        "llvm.umin" | "llvm.umax" | "llvm.smin" | "llvm.smax" => {
            let mut constant = None;
            for index in 0..arguments.len().min(2) {
                constant = splat_of(index);
                if constant.is_some() {
                    break;
                }
            }
            let constant = constant?;
            return Some(match name.as_str() {
                "llvm.umin" => ConstantRange::non_empty(bits, &zero, &(constant + 1)),
                "llvm.umax" => ConstantRange::non_empty(bits, &constant, &zero),
                "llvm.smin" => ConstantRange::non_empty(bits, &signed_min, &(constant + 1)),
                _ => ConstantRange::non_empty(bits, &constant, &signed_min),
            });
        }
        "llvm.abs" => {
            let poison = if arguments.len() > 1 {
                splat_of(1)
            } else {
                None
            };
            if poison.is_some_and(|p| p.is_one()) {
                return Some(ConstantRange::non_empty(bits, &zero, &signed_min));
            }
            return Some(ConstantRange::non_empty(bits, &zero, &(&signed_min + 1)));
        }
        "llvm.uadd.sat" => {
            let constant = if arguments.len() > 1 {
                splat_of(1)
            } else {
                None
            };
            if let Some(constant) = constant {
                return Some(ConstantRange::non_empty(bits, &constant, &zero));
            }
        }
        "llvm.usub.sat" => {
            let constant = if arguments.is_empty() {
                None
            } else {
                splat_of(0)
            };
            if let Some(constant) = constant {
                return Some(ConstantRange::non_empty(bits, &zero, &(constant + 1)));
            }
            let constant = if arguments.len() > 1 {
                splat_of(1)
            } else {
                None
            };
            if let Some(constant) = constant {
                return Some(ConstantRange::non_empty(
                    bits,
                    &zero,
                    &((&mask - constant) + 2),
                ));
            }
        }
        _ => {}
    }
    None
}

/// LLVM's computeConstantRange.
pub fn constant_range(sx: &Sx<'_>, term: &Term, for_signed: bool, depth: usize) -> ConstantRange {
    let bits = bits_of(sx, term).expect("AssertionError: an integer term");
    if depth >= 6 {
        return ConstantRange::full(bits);
    }
    if let Some(constant) = as_constant(sx, term) {
        return constant_range_of(&constant, bits);
    }
    let mut result = ConstantRange::full(bits);
    let value = term.value().expect("AssertionError: not a constant");
    let name = match sx.mir.value(value).owner {
        ValueProducer::Operation(operation) => {
            GenericOp::from_id(sx.opcode(operation)).map(|name| (operation, name))
        }
        ValueProducer::Block(_) => None,
    };
    if let Some((operation, name)) = name {
        if BINARY.contains(&name) {
            let (left, right) = binary_operands(sx, term, name).expect("a binary operation");
            result = binary_limits(
                sx,
                name,
                &left,
                &right,
                property_flags(sx, Props::Op(operation)),
                bits,
                for_signed,
            );
        } else if name == GenericOp::Select {
            let true_range = constant_range(
                sx,
                &Term::Value(sx.operand(operation, 1)),
                for_signed,
                depth + 1,
            );
            let false_range = constant_range(
                sx,
                &Term::Value(sx.operand(operation, 2)),
                for_signed,
                depth + 1,
            );
            result = true_range.union(&false_range);
        } else if name == GenericOp::BuiltinCall
            && let Some(range) = intrinsic_range(sx, term, bits)
        {
            result = range;
        }
    }
    if let Some(annotated) = annotated_range(sx, term) {
        result = result.intersect(&annotated);
    }
    result
}

/// The values X with `X predicate Y` for some Y in `other` (makeAllowedICmpRegion).
pub fn allowed_icmp_region(predicate: Predicate, other: &ConstantRange) -> ConstantRange {
    let bits = other.bits;
    if other.is_empty() {
        return other.clone();
    }
    let mask = other.mask();
    let signed_min = BigInt::one() << (bits - 1);
    let range = ConstantRange::new;
    match predicate {
        Predicate::Eq => other.clone(),
        Predicate::Ne => match other.single_element() {
            Some(element) => ConstantRange::single(bits, &element).inverse(),
            None => ConstantRange::full(bits),
        },
        Predicate::Ult => {
            let maximum = other.unsigned_max();
            if maximum.is_zero() {
                return ConstantRange::empty(bits);
            }
            range(bits, BigInt::zero(), maximum)
        }
        Predicate::Slt => {
            let maximum = other.signed_max() & &mask;
            if maximum == signed_min {
                return ConstantRange::empty(bits);
            }
            range(bits, signed_min, maximum)
        }
        Predicate::Ule => {
            ConstantRange::non_empty(bits, &BigInt::zero(), &(other.unsigned_max() + 1))
        }
        Predicate::Sle => {
            ConstantRange::non_empty(bits, &signed_min, &((other.signed_max() + 1) & &mask))
        }
        Predicate::Ugt => {
            let minimum = other.unsigned_min();
            if minimum == mask {
                return ConstantRange::empty(bits);
            }
            range(bits, minimum + 1, BigInt::zero())
        }
        Predicate::Sgt => {
            let minimum = other.signed_min() & &mask;
            if minimum == &signed_min - 1 {
                return ConstantRange::empty(bits);
            }
            range(bits, (minimum + 1) & &mask, signed_min)
        }
        Predicate::Uge => ConstantRange::non_empty(bits, &other.unsigned_min(), &BigInt::zero()),
        Predicate::Sge => {
            ConstantRange::non_empty(bits, &(other.signed_min() & &mask), &signed_min)
        }
        other => panic!("AssertionError: {other:?} is no integer predicate"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn r(bits: u32, lower: i64, upper: i64) -> ConstantRange {
        ConstantRange::new(bits, BigInt::from(lower), BigInt::from(upper))
    }

    #[test]
    fn set_operations() {
        let b = BigInt::from;
        assert_eq!(
            ConstantRange::non_empty(8, &b(3), &b(3)),
            ConstantRange::full(8)
        );
        assert_eq!(r(8, 10, 20).intersect(&r(8, 15, 30)), r(8, 15, 20));
        assert_eq!(r(8, 10, 20).union(&r(8, 15, 30)), r(8, 10, 30));
        assert_eq!(r(8, 250, 5).intersect(&r(8, 0, 10)), r(8, 0, 5));
        assert_eq!(r(8, 0, 0).union(&r(8, 1, 2)), r(8, 1, 2));
        assert!(r(8, 250, 5).contains_value(&b(2)));
        assert!(!r(8, 250, 5).contains_value(&b(100)));
        assert_eq!(r(8, 250, 5).signed_min(), b(-6));
        assert!(r(8, 0, 10).icmp(Predicate::Ult, &r(8, 10, 20)));
        assert_eq!(exact_icmp_region(Predicate::Sgt, 8, &b(-1)), r(8, 0, 128));
        assert_eq!(
            allowed_icmp_region(Predicate::Ult, &r(8, 5, 10)),
            r(8, 0, 9)
        );
        assert_eq!(parse_range("i8 0, 9"), Some((8, b(0), b(9))));
        assert_eq!(parse_range("i32 -1, 1_0"), Some((32, b(-1), b(10))));
        assert_eq!(parse_range("i8 0"), None);
        assert_eq!(parse_range("i32 -4, 5"), Some((32, b(-4), b(5))));
        assert_eq!(parse_range("iBAD 0, 1"), None);
        assert_eq!(parse_range("i 0, 1"), None);
        // Python's `>>` floors, as num-bigint does.
        assert_eq!(b(-5) >> 1usize, b(-3));
    }
}
