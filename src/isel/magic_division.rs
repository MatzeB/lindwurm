//! Division by a constant as multiplication: the numbers for it (Python's
//! `isel/magic_division.py`; its docstring has the derivations and references). A target's
//! selection emits the instructions.
use num_bigint::BigInt;
use num_integer::Integer;
use num_traits::{One, Signed, Zero};

fn big(value: i128) -> BigInt {
    BigInt::from(value)
}

fn bit_length(value: &BigInt) -> u64 {
    value.abs().bits()
}

pub fn is_power_of_two(value: &BigInt) -> bool {
    value.is_positive() && (value & &(value - BigInt::one())).is_zero()
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct UnsignedDivision {
    pub magic: BigInt,
    pub shift: u32,
    /// Multiply `x + 1` rather than `x` (the round-down method).
    pub increment: bool,
    /// Shift the dividend right by this much first (an even divisor).
    pub pre_shift: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SignedDivision {
    /// As a signed `width`-bit number.
    pub magic: BigInt,
    pub shift: u32,
}

/// The magic number for dividing by the unsigned `d`, `2 <= d < 2^width` and no power of two,
/// for dividends up to `largest` (default `2^width - 1`).
pub fn unsigned_division(d: &BigInt, width: u32, largest: Option<&BigInt>) -> UnsignedDivision {
    let top: BigInt = (BigInt::one() << width) - BigInt::one();
    let largest = largest.cloned().unwrap_or_else(|| top.clone());
    assert!(
        *d >= big(2)
            && *d <= top
            && !is_power_of_two(d)
            && !largest.is_negative()
            && largest <= top
    );
    if let Some(plan) = round_up(d, width, &largest) {
        return plan;
    }
    if d.is_even() {
        let pre_shift = (d & -d).trailing_zeros().expect("an even divisor") as u32;
        let plan = round_up(&(d >> pre_shift), width, &(&largest >> pre_shift))
            .expect("an even divisor rounds up");
        return UnsignedDivision {
            magic: plan.magic,
            shift: plan.shift,
            increment: false,
            pre_shift,
        };
    }
    // Theorem 3: `c = floor(m / d)` with x + 1 is exact iff `(1 - 1 / j) / d <= c / m`,
    // j = largest - largest mod d + 1.
    let largest = largest.max(d.clone());
    let j = &largest - (&largest % d) + 1;
    for shift in 0..=bit_length(d) as u32 {
        let m = BigInt::one() << (width + shift);
        let down = &m / d;
        if down <= top && &down * d * &j >= &m * (&j - 1) {
            return UnsignedDivision {
                magic: down,
                shift,
                increment: true,
                pre_shift: 0,
            };
        }
    }
    unreachable!("no magic number for {d} in {width} bits")
}

/// The smallest `ceil(2^(width + shift) / d)` below `2^width` that divides every dividend up to
/// `largest`.
fn round_up(d: &BigInt, width: u32, largest: &BigInt) -> Option<UnsignedDivision> {
    if is_power_of_two(d) {
        return None;
    }
    // Theorem 1: exact for every x up to `largest` iff `c / m < (1 + 1 / k) / d` with
    // k = largest - (largest + 1) mod d.
    let largest = largest.clone().max(d - 1);
    let k = &largest - ((&largest + 1) % d);
    for shift in 0..=bit_length(d) as u32 {
        let m = BigInt::one() << (width + shift);
        let up = -((-&m).div_floor(d));
        if up < (BigInt::one() << width) && &up * d * &k < &m * (&k + 1) {
            return Some(UnsignedDivision {
                magic: up,
                shift,
                increment: false,
                pre_shift: 0,
            });
        }
    }
    None
}

/// `q = (x * magic) >> shift` for every `0 <= x <= largest`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BoundedDivision {
    pub magic: BigInt,
    pub shift: u32,
}

/// The smallest magic number that divides every dividend up to `largest` by `d`, `2 <= d` no
/// power of two.
pub fn bounded_unsigned_division(d: &BigInt, largest: &BigInt) -> BoundedDivision {
    assert!(*d >= big(2) && !is_power_of_two(d) && !largest.is_negative());
    // As in `round_up()`: below d - 1, k would be -1 and any magic number would pass.
    let largest = &largest.clone().max(d - 1);
    let k = largest - ((largest + 1) % d);
    let mut shift = bit_length(d) as u32 - 1;
    loop {
        let m = BigInt::one() << shift;
        let up = -((-&m).div_floor(d));
        if &up * d * &k < &m * (&k + 1) {
            return BoundedDivision { magic: up, shift };
        }
        shift += 1;
    }
}

/// Hacker's Delight, figure 10-1, in unbounded integers.
pub fn signed_division(d: &BigInt, width: u32) -> SignedDivision {
    let modulus = BigInt::one() << width;
    let two_n1 = BigInt::one() << (width - 1);
    let ad = d.abs();
    assert!(ad >= big(2) && !is_power_of_two(&ad));
    let t = &two_n1 + if d.is_negative() { 1 } else { 0 };
    let anc = &t - 1 - (&t % &ad);
    let mut p = width - 1;
    let (mut q1, mut r1) = two_n1.div_rem(&anc);
    let (mut q2, mut r2) = two_n1.div_rem(&ad);
    loop {
        p += 1;
        q1 = &q1 * 2;
        r1 = &r1 * 2;
        if r1 >= anc {
            q1 += 1;
            r1 -= &anc;
        }
        q2 = &q2 * 2;
        r2 = &r2 * 2;
        if r2 >= ad {
            q2 += 1;
            r2 -= &ad;
        }
        let delta = &ad - &r2;
        if !(q1 < delta || (q1 == delta && r1.is_zero())) {
            break;
        }
    }
    let mut magic = (&q2 + BigInt::one()).mod_floor(&modulus);
    if d.is_negative() {
        magic = (-&magic).mod_floor(&modulus);
    }
    if magic >= two_n1 {
        magic -= &modulus;
    }
    SignedDivision {
        magic,
        shift: p - width,
    }
}

/// `q = (x >> shift) * inverse` modulo `2^width`, for an `x` that `d` divides.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ExactDivision {
    pub shift: u32,
    pub inverse: BigInt,
}

/// The inverse modulo `m` of an odd `a`.
fn mod_inverse(a: &BigInt, m: &BigInt) -> BigInt {
    let extended = a.mod_floor(m).extended_gcd(m);
    extended.x.mod_floor(m)
}

pub fn exact_division(d: &BigInt, width: u32) -> ExactDivision {
    let modulus = BigInt::one() << width;
    assert!(!d.mod_floor(&modulus).is_zero());
    let shift = (d & -d).trailing_zeros().expect("a nonzero divisor") as u32;
    let odd = (d >> shift).mod_floor(&modulus);
    ExactDivision {
        shift,
        inverse: mod_inverse(&odd, &modulus),
    }
}

/// `ror((x * inverse + bias) mod 2^width, rotate) <= limit`, unsigned.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DivisibilityTest {
    pub inverse: BigInt,
    pub bias: BigInt,
    pub rotate: u32,
    pub limit: BigInt,
}

/// A modular inverse and range test for divisibility by nonzero `d`, or, unsigned, for a
/// remainder of `0 <= remainder < d`. An unsigned remainder `r` is `x - r` divisible where
/// `x >= r`: the bias subtracts `r * inverse`, and the quotients of `x - r` go up to
/// `(MAX - r) / d`. Where `x < r`, `x - r` wraps to above `MAX - r`, so a multiple there has a
/// quotient beyond that limit.
pub fn divisibility_test(
    d: &BigInt,
    width: u32,
    signed: bool,
    remainder: &BigInt,
) -> DivisibilityTest {
    let magnitude = d.abs();
    assert!(
        magnitude > BigInt::one()
            && magnitude < (BigInt::one() << width)
            && !is_power_of_two(&magnitude)
    );
    let rotate = (&magnitude & -&magnitude)
        .trailing_zeros()
        .expect("nonzero") as u32;
    let inverse = mod_inverse(&(&magnitude >> rotate), &(BigInt::one() << width));
    if signed {
        assert!(remainder.is_zero());
        let half = BigInt::one() << (width - 1);
        let low = &half / &magnitude;
        let high = (&half - 1) / &magnitude;
        return DivisibilityTest {
            inverse,
            bias: &low << rotate,
            rotate,
            limit: low + high,
        };
    }
    assert!(!remainder.is_negative() && *remainder < magnitude);
    let mask = (BigInt::one() << width) - 1;
    DivisibilityTest {
        bias: (-remainder * &inverse) & &mask,
        inverse,
        rotate,
        limit: (mask - remainder) / magnitude,
    }
}

/// `constant` as a signed number of `bits` bits: what a multiplication by it does to the low
/// `bits` bits of a product. 255 is -1 in 8 bits.
pub fn signed_low_bits(constant: &BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::one() << bits;
    let masked = constant.mod_floor(&modulus);
    if masked >= (BigInt::one() << (bits - 1)) {
        masked - modulus
    } else {
        masked
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unsigned_magic_numbers_divide_exhaustively_in_8_bits() {
        for d in 3..=255 {
            if d & (d - 1) == 0 {
                continue;
            }
            let plan = unsigned_division(&big(d), 8, None);
            for x in 0..=255i128 {
                let mut value = x >> plan.pre_shift;
                if plan.increment {
                    value = (value + 1).min(255);
                }
                let q = (&big(value) * &plan.magic) >> (8 + plan.shift);
                assert_eq!(q, big(x / d), "{x} / {d}");
            }
        }
    }

    #[test]
    fn bounded_magic_numbers_divide_exhaustively_in_8_bits() {
        for d in 3..=255i128 {
            if d & (d - 1) == 0 {
                continue;
            }
            for largest in 0..=255i128 {
                let plan = bounded_unsigned_division(&big(d), &big(largest));
                let magic = i128::try_from(&plan.magic).unwrap();
                for x in 0..=largest {
                    assert_eq!(
                        (x * magic) >> plan.shift,
                        x / d,
                        "{x} / {d} up to {largest}"
                    );
                }
            }
        }
    }

    #[test]
    fn signed_magic_numbers_and_exact_inverses() {
        let plan = signed_division(&big(7), 32);
        assert_eq!(plan.magic, big(0x92492493u32 as i32 as i128));
        assert_eq!(plan.shift, 2);
        let exact = exact_division(&big(12), 32);
        assert_eq!(exact.shift, 2);
        assert_eq!((&exact.inverse * 3) % (BigInt::one() << 32), BigInt::one());
        let test = divisibility_test(&big(5), 32, false, &BigInt::zero());
        assert_eq!(test.limit, big(0xFFFF_FFFFi128 / 5));
    }

    #[test]
    fn unsigned_remainder_all_values() {
        for width in [3u32, 4, 5, 8] {
            let modulus = 1i128 << width;
            let mask = modulus - 1;
            for divisor in 3..modulus {
                if divisor.count_ones() == 1 {
                    continue;
                }
                for remainder in 0..divisor {
                    let plan = divisibility_test(&big(divisor), width, false, &big(remainder));
                    let (inverse, bias, limit) = (
                        i128::try_from(&plan.inverse).unwrap(),
                        i128::try_from(&plan.bias).unwrap(),
                        i128::try_from(&plan.limit).unwrap(),
                    );
                    for value in 0..modulus {
                        let product = (value * inverse + bias) & mask;
                        let rotated =
                            ((product >> plan.rotate) | (product << (width - plan.rotate))) & mask;
                        assert_eq!(
                            rotated <= limit,
                            value % divisor == remainder,
                            "{value} % {divisor} == {remainder} at {width} bits"
                        );
                    }
                }
            }
        }
    }
}
