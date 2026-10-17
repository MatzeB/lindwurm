//! Checked modular integer intervals used by LLVM range metadata.
use super::{IntegerValue, Type};
use num_bigint::BigInt;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IntegerRangeError {
    InvalidBitWidth,
    Empty,
    OutOfRange,
    EmptyInterval,
    Unordered,
    Overlapping,
    Contiguous,
}

impl std::fmt::Display for IntegerRangeError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "invalid integer range: {self:?}")
    }
}
impl std::error::Error for IntegerRangeError {}

/// A nonempty, non-full union of half-open modular integer intervals.
/// Bounds use signed, width-normalized IntegerValues; interval order follows
/// signed lower bounds as required by LLVM !range. Intervals may wrap, but
/// cannot overlap or touch, including across the modular boundary.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct IntegerRangeSet {
    bit_width: u32,
    intervals: Vec<(IntegerValue, IntegerValue)>,
}

impl IntegerRangeSet {
    /// Validate an ordered union without sorting, merging or losing source
    /// interval boundaries. Equal bounds (empty/full sets) are rejected.
    /// Bounds must fit the width; unsigned spellings normalize to signed bits.
    pub fn from_intervals(
        bit_width: u32,
        intervals: Vec<(IntegerValue, IntegerValue)>,
    ) -> Result<Self, IntegerRangeError> {
        use IntegerRangeError as E;
        if !(1..=Type::MAX_INTEGER_BITS).contains(&bit_width) {
            return Err(E::InvalidBitWidth);
        }
        if intervals.is_empty() {
            return Err(E::Empty);
        }
        let intervals = intervals
            .into_iter()
            .map(|(lower, upper)| {
                if !lower.fits_bits(bit_width) || !upper.fits_bits(bit_width) {
                    return Err(E::OutOfRange);
                }
                let lower = lower.normalized_to_bits(bit_width).unwrap();
                let upper = upper.normalized_to_bits(bit_width).unwrap();
                if lower == upper {
                    return Err(E::EmptyInterval);
                }
                Ok((lower, upper))
            })
            .collect::<Result<Vec<_>, _>>()?;
        if intervals
            .windows(2)
            .any(|pair| pair[0].0.as_bigint() >= pair[1].0.as_bigint())
        {
            return Err(E::Unordered);
        }
        let modulus = BigInt::from(1u8) << bit_width;
        let unsigned = |bound: &IntegerValue| {
            if bound.is_negative() {
                bound.as_bigint() + &modulus
            } else {
                bound.to_bigint()
            }
        };
        let mut segments = vec![];
        for (index, (lower, upper)) in intervals.iter().enumerate() {
            let (lower, upper) = (unsigned(lower), unsigned(upper));
            if lower < upper {
                segments.push((lower, upper, index));
            } else {
                segments.push((lower, modulus.clone(), index));
                if upper != BigInt::from(0u8) {
                    segments.push((BigInt::from(0u8), upper, index));
                }
            }
        }
        segments.sort_by(|a, b| a.0.cmp(&b.0));
        for pair in segments.windows(2) {
            if pair[0].1 > pair[1].0 {
                return Err(E::Overlapping);
            }
            if pair[0].1 == pair[1].0 {
                return Err(E::Contiguous);
            }
        }
        let first = &segments[0];
        let last = segments.last().unwrap();
        if first.0 == BigInt::from(0u8) && last.1 == modulus && first.2 != last.2 {
            return Err(E::Contiguous);
        }
        Ok(Self {
            bit_width,
            intervals,
        })
    }

    pub fn bit_width(&self) -> u32 {
        self.bit_width
    }
    pub fn intervals(&self) -> &[(IntegerValue, IntegerValue)] {
        &self.intervals
    }

    /// Membership after wrapping the supplied integer to this set's width.
    pub fn contains(&self, value: &IntegerValue) -> bool {
        let value = value.normalized_to_bits(self.bit_width).unwrap();
        self.intervals.iter().any(|(lower, upper)| {
            let (lower, upper, value) = (lower.as_bigint(), upper.as_bigint(), value.as_bigint());
            if lower < upper {
                lower <= value && value < upper
            } else {
                lower <= value || value < upper
            }
        })
    }
}
