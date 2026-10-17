//! Exact 64-bit modular sets used by parameter-access summaries.

/// A contiguous interval on the 64-bit integer ring. Endpoints use signed
/// offsets, but stepping through the interval wraps from i64::MAX to i64::MIN.
/// Empty and full sets have explicit constructors rather than equal-endpoint
/// ambiguity. Source spellings belong to the LLVM reader and printer.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct SummaryOffsetRange {
    lower: i64,
    upper_exclusive: i64,
}

impl SummaryOffsetRange {
    pub const EMPTY: Self = Self {
        lower: 0,
        upper_exclusive: 0,
    };
    pub const FULL: Self = Self {
        lower: -1,
        upper_exclusive: -1,
    };

    /// Construct a proper modular interval. Equal endpoints require an explicit
    /// choice of EMPTY or FULL and are rejected here.
    pub fn from_half_open(lower: i64, upper_exclusive: i64) -> Option<Self> {
        (lower != upper_exclusive).then_some(Self {
            lower,
            upper_exclusive,
        })
    }

    /// Construct a non-wrapping interval in signed offset order, including both
    /// endpoints. The entire signed domain produces FULL.
    pub fn from_signed_inclusive(lower: i64, upper: i64) -> Option<Self> {
        if lower > upper {
            return None;
        }
        if lower == i64::MIN && upper == i64::MAX {
            return Some(Self::FULL);
        }
        Self::from_half_open(lower, upper.wrapping_add(1))
    }

    pub fn is_empty(self) -> bool {
        self == Self::EMPTY
    }
    pub fn is_full(self) -> bool {
        self == Self::FULL
    }

    /// Proper interval endpoints; empty and full sets have no unique bounds.
    pub fn half_open_bounds(self) -> Option<(i64, i64)> {
        (!self.is_empty() && !self.is_full()).then_some((self.lower, self.upper_exclusive))
    }

    /// Number of possible offsets, including 2^64 for the full domain.
    pub fn cardinality(self) -> u128 {
        if self.is_full() {
            return 1_u128 << 64;
        }
        (self.upper_exclusive as u64).wrapping_sub(self.lower as u64) as u128
    }

    pub fn contains(self, offset: i64) -> bool {
        if self.is_full() {
            return true;
        }
        (offset as u64).wrapping_sub(self.lower as u64)
            < (self.upper_exclusive as u64).wrapping_sub(self.lower as u64)
    }

    /// The signed minimum/maximum, or None for an empty set. This is a bounding
    /// interval, which may include a hole for a signed-wrapping modular set.
    pub fn signed_bounds(self) -> Option<(i64, i64)> {
        if self.is_empty() {
            return None;
        }
        if self.is_full() {
            return Some((i64::MIN, i64::MAX));
        }
        let wraps_sign = self.lower > self.upper_exclusive;
        let lower = if wraps_sign && self.upper_exclusive != i64::MIN {
            i64::MIN
        } else {
            self.lower
        };
        let upper = if wraps_sign {
            i64::MAX
        } else {
            self.upper_exclusive.wrapping_sub(1)
        };
        Some((lower, upper))
    }
}

impl Default for SummaryOffsetRange {
    fn default() -> Self {
        Self::FULL
    }
}
