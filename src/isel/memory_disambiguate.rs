//! Bounded byte-address and read-preservation queries in unscheduled generic MIR (Python's
//! `isel/memory_disambiguate.py`).
//!
//! An address is one pointer base plus same-width affine integer terms and a modular
//! displacement. Only PtrAdd, Add/Sub, constant Mul/Shl and constants are opened; other values
//! remain opaque identity terms. Distinct copies of one global share a base. No object bounds,
//! noalias attributes or LLVM provenance are inferred. Narrow pointer-index arithmetic stays
//! opaque.
//!
//! `load_unchanged_at` proves that an ordinary load's byte range retains its contents at another
//! explicit state. Every required path must reach its original input through ordinary reads or
//! proven-disjoint ordinary stores in one block. Unknown effects, synchronization and the work
//! budget reject the query. `stored_load_value` uses the same walk to find a same-type reaching
//! value on every required path. Both queries share byte-address disambiguation. This proves
//! contents only: consumers must separately preserve
//! outgoing observations and check dependency cycles when contracting or moving memory
//! operations.
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::generic::GenericProps;
use crate::mir::state::{input_state, optional_input_state};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{Signed, ToPrimitive, Zero};
use std::collections::BTreeMap;
use std::collections::HashSet;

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

/// A load that may go when its value is unread: neither volatile nor atomic (Python's
/// `unordered_load`).
pub fn unordered_load<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> bool {
    cx.context.opcode(operation) == GenericOp::Load.id()
        && matches!(
            matchers::generic(cx.context, operation),
            GenericProps::Load(load) if !load.volatile && load.ordering.is_none()
        )
}

/// The bytes a value of the type occupies in memory, where the layout knows.
pub fn store_size<X>(cx: &RewriteContext<'_, X>, ty: &LlvmType) -> Option<u64> {
    cx.layout.store_size(&ty.to_llvm()?).ok()
}

const STATE_WORK_LIMIT: i64 = 64;

/// Whether an ordinary load would read the same bytes at `after`.
///
/// This proves contents, not permission to rewire state outputs. Every required path must reach
/// the original input without a possible clobber.
pub fn load_unchanged_at<X>(cx: &RewriteContext<'_, X>, load: OperationId, after: ValueId) -> bool {
    if !unordered_load(cx, load) {
        return false;
    }
    let Some(before) = optional_input_state(cx.context, load) else {
        return false;
    };
    if before == after {
        return true;
    }
    reaching_stores(cx, load, after, Some(before)).is_some_and(|stores| stores.is_empty())
}

/// First possible writes on every state path, or None for unknown history.
///
/// A known `before` ends a path without a clobber. With no such frontier, every path must reach
/// an ordinary store. Only proven-disjoint stores are crossed. Both public queries use this
/// same bounded traversal.
fn reaching_stores<X>(
    cx: &RewriteContext<'_, X>,
    load: OperationId,
    after: ValueId,
    before: Option<ValueId>,
) -> Option<Vec<OperationId>> {
    let pointer = matchers::data_inputs(cx.context, load)[0];
    let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
        panic!("a load reads through a pointer");
    };
    let bits = cx
        .layout
        .pointer_size_bits(address_space)
        .expect("a pointer width");
    let size = store_size(cx, &cx.value_type(cx.result(load)))?;
    let block = cx.context.operation(load).block;
    let mut pending = vec![after];
    let mut seen = HashSet::new();
    let mut stores = Vec::new();
    let mut remaining = STATE_WORK_LIMIT;
    while !pending.is_empty() {
        remaining -= 1;
        if remaining < 0 {
            return None;
        }
        let state = pending.pop().expect("a pending state");
        if Some(state) == before || !seen.insert(state) {
            continue;
        }
        let ValueProducer::Operation(owner) = cx.context.value(state).owner else {
            return None;
        };
        if cx.context.operation(owner).block != block {
            return None;
        }
        if cx.context.opcode(owner) == GenericOp::StateJoin.id() {
            let operands = cx.context.operation(owner).operands();
            if (pending.len() + operands.len()) as i64 > remaining {
                return None;
            }
            for &operand in operands {
                pending.push(matchers::operand_value(cx.context, operand));
            }
            continue;
        }
        if unordered_load(cx, owner) {
            pending.push(optional_input_state(cx.context, owner)?);
            continue;
        }
        if cx.context.opcode(owner) != GenericOp::Store.id() {
            return None;
        }
        let GenericProps::Store(record) = matchers::generic(cx.context, owner) else {
            return None;
        };
        if record.volatile || record.ordering.is_some() {
            return None;
        }
        let inputs = matchers::data_inputs(cx.context, owner);
        let (value, destination) = (inputs[0], inputs[1]);
        let distance = pointer_difference(cx, pointer, destination);
        let written_size = store_size(cx, &cx.value_type(value))?;
        if distance.is_some_and(|distance| {
            BigInt::from(size) <= distance && distance <= (BigInt::from(1) << bits) - written_size
        }) {
            pending.push(input_state(cx.context, owner));
        } else {
            stores.push(owner);
        }
    }
    Some(stores)
}

fn forwardable_type(ty: &LlvmType) -> bool {
    let element = match ty {
        LlvmType::Vector { scalable: true, .. } => return false,
        LlvmType::Vector { element, .. } => element,
        other => other,
    };
    matches!(
        element,
        LlvmType::Float | LlvmType::Double | LlvmType::Integer(8 | 16 | 32 | 64)
    )
}

/// A same-type SSA value every required reaching store wrote, if known.
///
/// Native byte-sized integer and float/double scalars or fixed vectors are supported, without
/// byte reinterpretation or aggregate-padding reasoning. This is a query; ordinary load
/// elimination remains the caller's job.
pub fn stored_load_value<X>(cx: &RewriteContext<'_, X>, load: OperationId) -> Option<ValueId> {
    if !unordered_load(cx, load) {
        return None;
    }
    let ty = cx.value_type(cx.result(load));
    let after = optional_input_state(cx.context, load)?;
    if !forwardable_type(&ty) {
        return None;
    }
    let stores = reaching_stores(cx, load, after, None)?;
    let pointer = matchers::data_inputs(cx.context, load)[0];
    let mut replacement: Option<ValueId> = None;
    for store in stores {
        let inputs = matchers::data_inputs(cx.context, store);
        let (value, destination) = (inputs[0], inputs[1]);
        if cx.value_type(value) != ty
            || !pointer_difference(cx, pointer, destination).is_some_and(|d| d.is_zero())
            || replacement.is_some_and(|replacement| replacement != value)
        {
            return None;
        }
        replacement = Some(value);
    }
    replacement
}

/// Second minus first, including seeded, equal-step pointer arguments.
///
/// Only a pair in one block is considered. Every incoming edge either proves the same concrete
/// displacement or passes that pair on with equal affine increments. At least one concrete seed
/// is required; no cyclic assumption alone proves a displacement. This is a query, not a
/// pointer/Phi rewrite.
pub fn pointer_difference<X>(
    cx: &RewriteContext<'_, X>,
    first: ValueId,
    second: ValueId,
) -> Option<BigInt> {
    let (a, b) = (memory_address(cx, first)?, memory_address(cx, second)?);
    if let Some(known) = address_difference(cx, &a, &b) {
        return Some(known);
    }
    if a.bits != b.bits || a.address_space != b.address_space || a.terms != b.terms {
        return None;
    }
    let (first_base, second_base) = (a.base, b.base);
    let ValueProducer::Block(block) = cx.context.value(first_base).owner else {
        return None;
    };
    if cx.context.value(second_base).owner != ValueProducer::Block(block)
        || cx.context.block(block).incoming().len() > 32
    {
        return None;
    }
    let (first_number, second_number) = (
        cx.context.value(first_base).number,
        cx.context.value(second_base).number,
    );
    let mut displacement: Option<BigInt> = None;
    let modulus = (BigInt::from(1) << a.bits) - 1;
    for &edge in cx.context.block(block).incoming() {
        let operands = cx.context.edge(edge).operands();
        let x = memory_address(
            cx,
            matchers::operand_value(cx.context, operands[first_number]),
        )?;
        let y = memory_address(
            cx,
            matchers::operand_value(cx.context, operands[second_number]),
        )?;
        if let Some(delta) = address_difference(cx, &x, &y) {
            if displacement.as_ref().is_some_and(|known| *known != delta) {
                return None;
            }
            displacement = Some(delta);
        } else if !(x.base == first_base
            && y.base == second_base
            && x.terms == y.terms
            && x.offset == y.offset)
        {
            return None;
        }
    }
    Some((displacement? + &b.offset - &a.offset) & modulus)
}
