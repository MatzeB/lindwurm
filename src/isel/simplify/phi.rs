//! phi.md: the rules of PHIs, which are block arguments fed by edges here (Python's
//! `isel/simplify/phi.py`).
//!
//! [`simplify_phi`] is LLVM 23's simplifyPHINode: the common incoming value, ignoring the PHI
//! itself and literal poison and undef, which with poison or undef inputs must dominate the PHI
//! and, with undef inputs, not be poison; without a common value undef if an input is undef,
//! else poison.
use super::constant::Const;
use super::context::{
    Simplified, Sx, Term, dominates_phi, incoming, is_poison, same, undef, value_type,
};
use super::poison::guaranteed_not_poison;
use crate::ir::ValueId;

/// phi.common-input, phi.self-reference, phi.poison-input, phi.undef-input and
/// phi.no-common-input.
pub fn simplify_phi(sx: &mut Sx<'_>, phi: ValueId) -> Option<Simplified> {
    let mut common: Option<Term> = None;
    let (mut has_poison, mut has_undef) = (false, false);
    for (_source, value) in incoming(sx, phi) {
        if value == phi {
            continue;
        }
        let value = Term::Value(value);
        if is_poison(sx, &value) {
            has_poison = true;
            continue;
        }
        if undef(sx, &value) {
            has_undef = true;
            continue;
        }
        if let Some(common) = &common
            && !same(sx, &value, common)
        {
            return None;
        }
        common = Some(value);
    }
    let ty = value_type(sx, phi)?;
    let Some(common) = common else {
        return Some(Term::Const(if has_undef {
            Const::undef(ty)
        } else {
            Const::poison(ty)
        }));
    };
    if has_poison || has_undef {
        if !dominates_phi(sx, &common, phi) {
            return None;
        }
        if has_undef && !guaranteed_not_poison(sx, &common, 0) {
            return None;
        }
    }
    Some(common)
}
