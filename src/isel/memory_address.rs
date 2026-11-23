//! Bounded byte-address comparisons in unscheduled generic MIR (Python's
//! `isel/memory_address.py`).
//!
//! An address is one pointer base plus same-width affine integer terms and a modular
//! displacement. Only PtrAdd, Add/Sub, constant Mul/Shl and constants are opened; other values
//! remain opaque identity terms. Distinct copies of one global share a base. No object bounds,
//! noalias attributes or LLVM provenance are inferred. Narrow pointer-index arithmetic stays
//! opaque.
use super::rewrite::{RewriteContext, matchers};
use crate::ir::ValueId;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{Signed, ToPrimitive, Zero};
use std::collections::BTreeMap;

pub struct MemoryAddress {
    pub base: ValueId,
    pub bits: u32,
    pub address_space: u32,
    pub offset: BigInt,
    pub terms: BTreeMap<ValueId, BigInt>,
}

fn index_terms<X>(
    cx: &RewriteContext<'_, X>,
    address: &mut MemoryAddress,
    value: ValueId,
    mut budget: i64,
) -> Option<i64> {
    let mut pending = vec![(value, BigInt::from(1))];
    while let Some((value, scale)) = pending.pop() {
        budget -= 1;
        if budget < 0 || cx.value_type(value) != LlvmType::Integer(address.bits) {
            return None;
        }
        if let Some(constant) = matchers::int_constant(cx.context, value) {
            address.offset += &scale * constant;
            continue;
        }
        if matchers::matches(cx.context, value, &[GenericOp::Add, GenericOp::Sub]) {
            let (left, right) = (cx.input(value, 0), cx.input(value, 1));
            let negated = matchers::matches(cx.context, value, &[GenericOp::Sub]);
            pending.push((left, scale.clone()));
            pending.push((right, if negated { -scale } else { scale }));
            continue;
        }
        if matchers::matches(cx.context, value, &[GenericOp::Mul, GenericOp::Shl]) {
            let (mut left, mut right) = (cx.input(value, 0), cx.input(value, 1));
            let shift = matchers::matches(cx.context, value, &[GenericOp::Shl]);
            let mut amount = matchers::int_constant(cx.context, right).cloned();
            if amount.is_none() && !shift {
                std::mem::swap(&mut left, &mut right);
                amount = matchers::int_constant(cx.context, right).cloned();
            }
            if let Some(mut amount) = amount {
                if shift {
                    if amount.is_negative() || amount >= BigInt::from(address.bits) {
                        return None;
                    }
                    amount = BigInt::from(1) << amount.to_u32().expect("a shift below the width");
                }
                pending.push((left, scale * amount));
                continue;
            }
        }
        *address.terms.entry(value).or_default() += scale;
    }
    Some(budget)
}

/// The pointer's bounded affine address, or None when the budget runs out.
pub fn memory_address<X>(cx: &RewriteContext<'_, X>, pointer: ValueId) -> Option<MemoryAddress> {
    let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
        panic!("a memory address needs a pointer");
    };
    let bits = cx
        .layout
        .pointer_size_bits(address_space)
        .expect("a pointer width") as u32;
    let mut address = MemoryAddress {
        base: pointer,
        bits,
        address_space,
        offset: BigInt::zero(),
        terms: BTreeMap::new(),
    };
    if cx.layout.index_size_bits(address_space).ok() != Some(u64::from(bits)) {
        return Some(address);
    }
    let mut budget = 64;
    while matchers::matches(cx.context, address.base, &[GenericOp::PtrAdd]) {
        let (base, index) = (cx.input(address.base, 0), cx.input(address.base, 1));
        budget = index_terms(cx, &mut address, index, budget - 1)?;
        address.base = base;
    }
    let mask = (BigInt::from(1) << bits) - 1;
    address.offset &= &mask;
    address.terms = std::mem::take(&mut address.terms)
        .into_iter()
        .map(|(value, coefficient)| (value, coefficient & &mask))
        .filter(|(_, coefficient)| !coefficient.is_zero())
        .collect();
    Some(address)
}

/// Second minus first modulo their pointer width, if the bases/terms agree.
pub fn address_difference<X>(
    cx: &RewriteContext<'_, X>,
    first: &MemoryAddress,
    second: &MemoryAddress,
) -> Option<BigInt> {
    if first.bits != second.bits
        || first.address_space != second.address_space
        || first.terms != second.terms
    {
        return None;
    }
    if first.base != second.base {
        let symbol = matchers::global_symbol(cx.context, first.base)?;
        if matchers::global_symbol(cx.context, second.base) != Some(symbol) {
            return None;
        }
    }
    Some((&second.offset - &first.offset) & ((BigInt::from(1) << first.bits) - 1))
}

/// Prove two byte ranges disjoint, including modular address wraparound.
pub fn disjoint_ranges<X>(
    cx: &RewriteContext<'_, X>,
    first: &MemoryAddress,
    first_size: u64,
    second: &MemoryAddress,
    second_size: u64,
) -> bool {
    address_difference(cx, first, second).is_some_and(|distance| {
        BigInt::from(first_size) <= distance
            && distance <= (BigInt::from(1) << first.bits) - second_size
    })
}
