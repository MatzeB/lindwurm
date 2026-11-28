//! Integer comparison predicates: LLVM's CmpInst predicate algebra, and comparing integers by a
//! predicate (Python's `isel/simplify/predicates.py`).
//!
//! Python's tables are dictionaries; a predicate missing from one raises KeyError there and
//! panics here.
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::mir::generic::Predicate;
use num_bigint::BigInt;

use Predicate::*;

pub const SIGNED: [Predicate; 4] = [Slt, Sgt, Sle, Sge];
pub const UNSIGNED: [Predicate; 4] = [Ult, Ugt, Ule, Uge];
pub const EQUALITY: [Predicate; 2] = [Eq, Ne];
pub const INTEGER: [Predicate; 10] = [Slt, Sgt, Sle, Sge, Ult, Ugt, Ule, Uge, Eq, Ne];

/// Whether `predicate` is one of the integer predicates.
pub fn is_integer(predicate: Predicate) -> bool {
    INTEGER.contains(&predicate)
}

/// The predicate with the operands exchanged.
pub fn swapped(predicate: Predicate) -> Predicate {
    match predicate {
        Eq => Eq,
        Ne => Ne,
        Slt => Sgt,
        Sgt => Slt,
        Sle => Sge,
        Sge => Sle,
        Ult => Ugt,
        Ugt => Ult,
        Ule => Uge,
        Uge => Ule,
        other => panic!("KeyError: no swapped integer predicate of {other:?}"),
    }
}

/// The predicate that holds exactly where this one does not.
pub fn inverse(predicate: Predicate) -> Predicate {
    match predicate {
        Eq => Ne,
        Ne => Eq,
        Slt => Sge,
        Sge => Slt,
        Sgt => Sle,
        Sle => Sgt,
        Ult => Uge,
        Uge => Ult,
        Ugt => Ule,
        Ule => Ugt,
        other => panic!("KeyError: no inverse integer predicate of {other:?}"),
    }
}

/// Signed ordering as unsigned; others unchanged.
pub fn unsigned(predicate: Predicate) -> Predicate {
    match predicate {
        Slt => Ult,
        Sgt => Ugt,
        Sle => Ule,
        Sge => Uge,
        other => other,
    }
}

/// Unsigned ordering as signed; others unchanged.
pub fn signed(predicate: Predicate) -> Predicate {
    match predicate {
        Ult => Slt,
        Ugt => Sgt,
        Ule => Sle,
        Uge => Sge,
        other => other,
    }
}

pub fn is_signed(predicate: Predicate) -> bool {
    SIGNED.contains(&predicate)
}

pub fn is_unsigned(predicate: Predicate) -> bool {
    UNSIGNED.contains(&predicate)
}

pub fn is_equality(predicate: Predicate) -> bool {
    EQUALITY.contains(&predicate)
}

pub fn is_relational(predicate: Predicate) -> bool {
    is_signed(predicate) || is_unsigned(predicate)
}

pub fn is_strict(predicate: Predicate) -> bool {
    matches!(predicate, Slt | Sgt | Ult | Ugt)
}

/// The strict form of a non-strict ordering; others unchanged.
pub fn strict(predicate: Predicate) -> Predicate {
    match predicate {
        Sle => Slt,
        Sge => Sgt,
        Ule => Ult,
        Uge => Ugt,
        other => other,
    }
}

pub fn true_when_equal(predicate: Predicate) -> bool {
    matches!(predicate, Eq | Sle | Sge | Ule | Uge)
}

/// `left predicate right` of two `bits`-wide integers, given modulo 2**bits or signed.
pub fn compare(predicate: Predicate, left: &BigInt, right: &BigInt, bits: u32) -> bool {
    let (left, right) = if is_signed(predicate) {
        (signed_low_bits(left, bits), signed_low_bits(right, bits))
    } else {
        let mask = super::context::mask(bits);
        (left & &mask, right & &mask)
    };
    match predicate {
        Eq => left == right,
        Ne => left != right,
        Slt | Ult => left < right,
        Sgt | Ugt => left > right,
        Sle | Ule => left <= right,
        _ => left >= right,
    }
}

/// LLVM's isImpliedByMatchingCmp for comparisons of the same operands: true if `premise`
/// implies `conclusion`, false if it implies its inverse, None if neither.
pub fn implied_by_matching(premise: Predicate, conclusion: Predicate) -> Option<bool> {
    if premise == conclusion {
        return Some(true);
    }
    if premise == inverse(conclusion) {
        return Some(false);
    }
    if implies_true(premise, conclusion) {
        return Some(true);
    }
    if implies_true(premise, inverse(conclusion)) {
        return Some(false);
    }
    None
}

/// Python's `_IMPLIES`.
fn implies(premise: Predicate) -> &'static [Predicate] {
    match premise {
        Eq => &[Uge, Ule, Sge, Sle],
        Ugt => &[Ne, Uge],
        Ult => &[Ne, Ule],
        Sgt => &[Ne, Sge],
        Slt => &[Ne, Sle],
        _ => &[],
    }
}

fn implies_true(premise: Predicate, conclusion: Predicate) -> bool {
    implies(premise).contains(&conclusion)
}

/// Floating predicates as LLVM encodes them: a set of the outcomes equal (1), greater (2), less
/// (4) and unordered (8) for which they hold (Python's `FP_MASK[predicate]`).
pub fn fp_mask(predicate: Predicate) -> u8 {
    match predicate {
        FcmpFalse => 0,
        Oeq => 1,
        Ogt => 2,
        Oge => 3,
        Olt => 4,
        Ole => 5,
        One => 6,
        Ord => 7,
        Uno => 8,
        Ueq => 9,
        Ugt => 10,
        Uge => 11,
        Ult => 12,
        Ule => 13,
        Une => 14,
        FcmpTrue => 15,
        other => panic!("KeyError: {other:?} is no floating predicate"),
    }
}

pub const FP_EQUAL: u8 = 1;
pub const FP_GREATER: u8 = 2;
pub const FP_LESS: u8 = 4;
pub const FP_UNORDERED: u8 = 8;

pub fn fp_predicate(mask: u8) -> Predicate {
    match mask {
        0 => FcmpFalse,
        1 => Oeq,
        2 => Ogt,
        3 => Oge,
        4 => Olt,
        5 => Ole,
        6 => One,
        7 => Ord,
        8 => Uno,
        9 => Ueq,
        10 => Ugt,
        11 => Uge,
        12 => Ult,
        13 => Ule,
        14 => Une,
        15 => FcmpTrue,
        other => panic!("KeyError: {other} is no floating predicate mask"),
    }
}

pub fn fp_inverse(predicate: Predicate) -> Predicate {
    fp_predicate(fp_mask(predicate) ^ 15)
}

pub fn fp_swapped(predicate: Predicate) -> Predicate {
    let mask = fp_mask(predicate);
    let swapped_mask = (mask & 9) | ((mask & FP_GREATER) << 1) | ((mask & FP_LESS) >> 1);
    fp_predicate(swapped_mask)
}

/// CmpInst::isUnordered: the unordered predicates but `true`.
pub fn fp_unordered(predicate: Predicate) -> bool {
    predicate != FcmpTrue && fp_mask(predicate) & 8 != 0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn algebra() {
        for p in INTEGER {
            assert_eq!(swapped(swapped(p)), p);
            assert_eq!(inverse(inverse(p)), p);
            assert_eq!(implied_by_matching(p, p), Some(true));
            assert_eq!(implied_by_matching(p, inverse(p)), Some(false));
        }
        assert_eq!(implied_by_matching(Eq, Ule), Some(true));
        assert_eq!(implied_by_matching(Ult, Eq), Some(false));
        assert_eq!(implied_by_matching(Ult, Slt), None);
        assert_eq!(fp_swapped(Olt), Ogt);
        assert_eq!(fp_inverse(Oeq), Une);
        assert!(fp_unordered(Ult) && !fp_unordered(FcmpTrue) && !fp_unordered(Olt));
        let b = |v: i64| BigInt::from(v);
        assert!(compare(Slt, &b(255), &b(0), 8));
        assert!(!compare(Ult, &b(255), &b(0), 8));
        assert!(compare(Eq, &b(-1), &b(255), 8));
    }
}
