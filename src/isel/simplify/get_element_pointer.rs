//! get_element_pointer.md: the rules of `getelementptr` and `ptradd` (Python's
//! `isel/simplify/get_element_pointer.py`).
//!
//! [`simplify_gep`] is LLVM 23's simplifyGEPInst: no indices, zero indices, poison and undef,
//! zero-size elements, pointer differences, cancelled base addresses, and constant folding,
//! which, as LLVM's ConstantFoldConstant does, gives an offset from null or from an integer as
//! `inttoptr` and an offset from a global as a byte GEP constant expression with the flags its
//! range allows. The operands are the base and the indices; a `ptradd` ([`simplify_ptradd`]) is
//! a GEP over `i8`.
use super::constant::{C, Const, ConstExpr, ExprOpcode};
use super::context::{
    FLAG_NUW, Props, Simplified, Sx, Term, as_constant, binary_operands, is_all_ones, is_poison,
    is_zero, logical_type, mask, producer, property_flags, same, scalar, signed, splat, term_type,
    undef,
};
use super::value_tracking::{GlobalKind, global_value, resolved, strip_offsets, underlying_object};
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint};
use num_traits::{One, ToPrimitive, Zero};
use std::rc::Rc;

const I8: LlvmType = LlvmType::Integer(8);

/// `layout.alloc_size()`; None where Python's raises LayoutError.
fn alloc_size(sx: &Sx<'_>, ty: &LlvmType) -> Option<u64> {
    {
        let t = ty.to_llvm()?;
        sx.layout.alloc_size(&t.types, t.get())
    }
    .ok()
}

/// The field types of a struct type, named or literal; None for any other type.
fn struct_fields(sx: &Sx<'_>, ty: &LlvmType) -> Option<Vec<LlvmType>> {
    match resolved(sx, ty) {
        LlvmType::Struct { fields, .. } => Some(fields),
        _ => None,
    }
}

/// LLVM's getIndexedType: the type the last index selects.
fn indexed_type(sx: &Sx<'_>, source: &LlvmType, indices: &[Term]) -> Option<LlvmType> {
    let mut ty = source.clone();
    for index in &indices[1..] {
        if let Some(fields) = struct_fields(sx, &ty) {
            let field = splat(sx, index)?;
            let field = field.to_usize().filter(|&f| f < fields.len())?;
            ty = fields[field].clone();
        } else if let LlvmType::Array { element, .. } | LlvmType::Vector { element, .. } = ty {
            ty = *element;
        } else {
            return None;
        }
    }
    Some(ty)
}

fn scalable(sx: &Sx<'_>, source: &LlvmType, indices: &[Term]) -> bool {
    if let LlvmType::Vector { scalable: true, .. } = source {
        return true;
    }
    indices.iter().any(|index| {
        matches!(
            term_type(sx, index),
            Some(LlvmType::Vector { scalable: true, .. })
        )
    })
}

/// P if `term` is `ptrtoint P` or `ptrtoaddr P`.
fn address_of(sx: &Sx<'_>, term: &Term) -> Option<Term> {
    for name in [GenericOp::Ptrtoint, GenericOp::Ptrtoaddr] {
        if let Some(cast) = producer(sx, term, name) {
            return Some(Term::Value(sx.operand(cast, 0)));
        }
    }
    None
}

/// Q if `term` is `address(Q) - address(base)`.
fn difference_from(sx: &Sx<'_>, term: &Term, base: &Term) -> Option<Term> {
    let (to, from) = binary_operands(sx, term, GenericOp::Sub)?;
    let to_address = address_of(sx, &to)?;
    let from_address = address_of(sx, &from)?;
    if !same(sx, &from_address, base) {
        return None;
    }
    Some(to_address)
}

fn bits(ty: Option<&LlvmType>) -> Option<u32> {
    match ty.map(scalar) {
        Some(LlvmType::Integer(bits)) => Some(*bits),
        _ => None,
    }
}

/// gep.pointer-difference, -shift and -div.
fn pointer_difference(
    sx: &Sx<'_>,
    base: &Term,
    index: &Term,
    size: u64,
    ty: &LlvmType,
) -> Option<Simplified> {
    if size == 0 {
        return None; // Elements of no size: no difference divides by their size.
    }
    let pointer = term_type(sx, base).unwrap_or_else(|| ty.clone());
    let index_bits = bits(term_type(sx, index).as_ref());
    let (LlvmType::Pointer { address_space }, Some(index_bits)) = (scalar(&pointer), index_bits)
    else {
        return None;
    };
    if u64::from(index_bits) < sx.layout.index_size_bits(*address_space).ok()? {
        return None;
    }
    let mut candidates = Vec::new();
    if size == 1 {
        candidates.push(difference_from(sx, index, base));
    }
    if let Some((shifted, amount)) = binary_operands(sx, index, GenericOp::Ashr)
        && let Some(amount) = splat(sx, &amount)
        && amount < BigInt::from(64)
        && BigInt::from(size) == BigInt::one() << amount.to_usize().expect("below 64")
    {
        candidates.push(difference_from(sx, &shifted, base));
    }
    if let Some((dividend, divisor)) = binary_operands(sx, index, GenericOp::Sdiv)
        && splat(sx, &divisor) == Some(BigInt::from(size))
    {
        candidates.push(difference_from(sx, &dividend, base));
    }
    candidates.into_iter().flatten().find(|target| {
        term_type(sx, target).as_ref() == Some(ty)
            && underlying_object(sx, target).is(&underlying_object(sx, base))
            && (size == 1 || divisible(sx, target, base, size, index_bits))
    })
}

/// The offset of `target` from `base`, if it is a byte GEP of it.
fn byte_offset(sx: &Sx<'_>, target: &Term, base: &Term) -> Option<Term> {
    for name in [GenericOp::Gep, GenericOp::PtrAdd] {
        let Some(operation) = producer(sx, target, name) else {
            continue;
        };
        let operands = sx.operands(operation);
        if operands.len() != 2 {
            continue;
        }
        if !same(sx, &Term::Value(operands[0]), base) {
            continue;
        }
        if name == GenericOp::Gep {
            let GenericProps::Gep(record) = sx.generic(operation) else {
                panic!("a GEP without its properties");
            };
            if logical_type(&record.source_element_type) != Some(I8) {
                continue;
            }
        }
        return Some(Term::Value(operands[1]));
    }
    None
}

/// The values `term` may have, modulo 2^bits, when there are few: constants, known bits leaving
/// at most 8 bits open, and constant multiples, shifts and sums of such.
fn possible_values(sx: &Sx<'_>, term: &Term, bits: u32, depth: u32) -> Option<Vec<BigInt>> {
    let mask = mask(bits);
    if let Some(constant) = splat(sx, term) {
        return Some(vec![constant & mask]);
    }
    if depth < 4 {
        for name in [GenericOp::Mul, GenericOp::Shl, GenericOp::Add] {
            let Some((operand, factor)) = binary_operands(sx, term, name) else {
                continue;
            };
            let Some(factor) = splat(sx, &factor) else {
                continue;
            };
            let Some(inner) = possible_values(sx, &operand, bits, depth + 1) else {
                continue;
            };
            let mut values: Vec<BigInt> = inner
                .into_iter()
                .map(|value| match name {
                    GenericOp::Mul => (value * &factor) & &mask,
                    // Shifted beyond the width, every bit is gone.
                    GenericOp::Shl => match factor.to_u32().filter(|&f| f < bits) {
                        Some(amount) => (value << amount) & &mask,
                        None => BigInt::zero(),
                    },
                    _ => (value + &factor) & &mask,
                })
                .collect();
            values.sort();
            values.dedup();
            return Some(values);
        }
    }
    let known = known_bits(sx, term, 0)?;
    if known.bits != bits {
        return None;
    }
    let fixed = &known.zero | &known.one;
    let unknown: Vec<u32> = (0..bits)
        .filter(|&bit| !fixed.bit(u64::from(bit)))
        .collect();
    if unknown.len() > 8 {
        return None;
    }
    let mut values = Vec::new();
    for choice in 0u32..(1 << unknown.len()) {
        let mut value = known.one.clone();
        for (position, bit) in unknown.iter().enumerate() {
            if choice >> position & 1 != 0 {
                value |= BigUint::one() << *bit;
            }
        }
        values.push(BigInt::from(value));
    }
    Some(values)
}

/// Whether the byte difference of `target` and `base` is a multiple of `size`. LLVM's scaled
/// pointer-difference folds do not check this, which get_element_pointer.md records as a
/// correctness issue; we do.
fn divisible(sx: &Sx<'_>, target: &Term, base: &Term, size: u64, bits: u32) -> bool {
    let Some(offset) = byte_offset(sx, target, base) else {
        return false;
    };
    // Python's `size & (size - 1) == 0` holds for 0 too, whose `known.zero & -1 == -1` cannot.
    if size != 0
        && size & (size - 1) == 0
        && let Some(known) = known_bits(sx, &offset, 0)
    {
        let low = BigUint::from(size - 1);
        if (&known.zero & &low) == low {
            return true;
        }
    }
    let Some(values) = possible_values(sx, &offset, bits, 0) else {
        return false;
    };
    values.iter().all(|value| {
        if size == 0 {
            panic!("ZeroDivisionError: integer modulo by zero");
        }
        (signed(value, bits) % BigInt::from(size)).is_zero()
    })
}

fn expr(ty: &LlvmType, opcode: ExprOpcode, operands: Vec<C>) -> ConstExpr {
    ConstExpr {
        ty: ty.clone(),
        opcode,
        operands,
        nuw: false,
        nsw: false,
        source_element_type: None,
        inbounds: false,
        nusw: false,
        in_range: None,
        ptradd: false,
    }
}

fn inttoptr(value: &BigInt, bits: u32, ty: &LlvmType) -> C {
    let integer = Const::int(LlvmType::Integer(bits), signed(value, bits));
    Rc::new(Const::Expr(expr(ty, ExprOpcode::IntToPtr, vec![integer])))
}

/// ptradd.negated-address and ptradd.complement-address.
fn cancelled_base(
    sx: &Sx<'_>,
    base: &Term,
    indices: &[Term],
    last: &LlvmType,
    ty: &LlvmType,
) -> Option<Simplified> {
    let Some(LlvmType::Pointer { address_space }) = term_type(sx, base) else {
        return None;
    };
    if alloc_size(sx, last)? != 1 {
        return None;
    }
    let (final_index, leading) = indices.split_last().expect("indices");
    if !leading.iter().all(|index| is_zero(sx, index)) {
        return None;
    }
    let index_bits = sx.layout.index_size_bits(address_space).ok()? as u32;
    let final_type = term_type(sx, final_index)?;
    if final_type.is_vector() {
        return None;
    }
    if bits(Some(&final_type)) != Some(index_bits) {
        return None;
    }
    let Term::Value(base) = base else {
        panic!("AssertionError: a constant base");
    };
    let (stripped, offset) = strip_offsets(sx, *base, true, false);
    let stripped = Term::Value(stripped);
    let offset = offset & mask(index_bits);
    if let Some((zero, negated)) = binary_operands(sx, final_index, GenericOp::Sub)
        && is_zero(sx, &zero)
        && let Some(cast) = producer(sx, &negated, GenericOp::Ptrtoint)
        && same(sx, &Term::Value(sx.operand(cast, 0)), &stripped)
        && !offset.is_zero()
    {
        return Some(Term::Const(inttoptr(&offset, index_bits, ty)));
    }
    if let Some((complemented, ones)) = binary_operands(sx, final_index, GenericOp::Xor)
        && is_all_ones(sx, &ones)
        && let Some(cast) = producer(sx, &complemented, GenericOp::Ptrtoint)
        && same(sx, &Term::Value(sx.operand(cast, 0)), &stripped)
        && !offset.is_one()
    {
        return Some(Term::Const(inttoptr(
            &(offset - BigInt::one()),
            index_bits,
            ty,
        )));
    }
    None
}

/// The byte offset of constant indices; undef counts as 0.
fn constant_offset(sx: &Sx<'_>, source: &LlvmType, indices: &[C]) -> Option<BigInt> {
    let mut ty = source.clone();
    let mut offset = BigInt::zero();
    for (position, index) in indices.iter().enumerate() {
        let (amount, bits) = if index.is_undef_or_poison() {
            (BigInt::zero(), 1)
        } else {
            let amount = super::context::splat_of(index)?;
            (amount, bits(Some(index.ty()))?)
        };
        let value = if bits > 1 {
            signed(&amount, bits)
        } else {
            -&amount
        };
        if position == 0 {
            offset += &value * alloc_size(sx, &ty)?;
        } else if let Some(fields) = struct_fields(sx, &ty) {
            let layout = {
                let t = ty.to_llvm()?;
                sx.layout.struct_layout(&t.types, t.get())
            }
            .ok()?;
            let field = amount.to_usize()?;
            offset += *layout.field_offsets.get(field)?;
            ty = fields.get(field)?.clone();
        } else if let LlvmType::Array { element, .. } | LlvmType::Vector { element, .. } = ty {
            ty = *element;
            offset += &value * alloc_size(sx, &ty)?;
        } else {
            return None;
        }
    }
    Some(offset)
}

/// gep.constant: the GEP of constants, canonicalized.
#[allow(clippy::too_many_arguments)] // Python's _fold()
fn fold(
    sx: &Sx<'_>,
    base: &C,
    source: &LlvmType,
    indices: &[C],
    ty: &LlvmType,
    inbounds: bool,
    nuw: bool,
) -> Option<C> {
    let LlvmType::Pointer { address_space } = ty else {
        return None;
    };
    let offset = constant_offset(sx, source, indices)?;
    let index_bits = sx.layout.index_size_bits(*address_space).ok()? as u32;
    if let Const::Null { .. } = &**base {
        if offset.is_zero() {
            return Some(base.clone());
        }
        return Some(inttoptr(&offset, index_bits, ty));
    }
    if let Const::Expr(expression) = &**base
        && expression.opcode == ExprOpcode::IntToPtr
    {
        let integer = &expression.operands[0];
        if let Const::Int {
            ty: integer_type,
            value,
        } = &**integer
        {
            let bits = bits(Some(integer_type)).unwrap_or(index_bits);
            return Some(inttoptr(&(value + offset), bits, ty));
        }
        return None;
    }
    if let Some(glob) = global_value(sx, &Term::Const(base.clone()))
        && let GlobalKind::Variable(id) = glob.kind
    {
        if offset.is_zero() {
            return Some(base.clone());
        }
        let size = sx
            .data
            .and_then(|data| {
                let global = data.global(id).ok()?;
                sx.layout
                    .alloc_size(data.types(), data.ty(global.value_type))
                    .ok()
            })
            .map_or(BigInt::from(-1), BigInt::from);
        let within = BigInt::zero() <= offset && offset <= size;
        let inbounds = inbounds || within;
        let nuw = nuw || (inbounds && offset >= BigInt::zero());
        let index_type = LlvmType::Integer(index_bits);
        let mut gep = expr(
            ty,
            ExprOpcode::GetElementPtr,
            vec![
                base.clone(),
                Const::int(index_type, signed(&offset, index_bits)),
            ],
        );
        gep.nuw = nuw;
        gep.source_element_type = Some(I8);
        gep.inbounds = inbounds;
        return Some(Rc::new(Const::Expr(gep)));
    }
    None
}

#[allow(clippy::too_many_arguments)] // Python's _simplify()
fn simplify(
    sx: &mut Sx<'_>,
    base: &Term,
    indices: &[Term],
    source: &LlvmType,
    ty: &LlvmType,
    inbounds: bool,
    nuw: bool,
) -> Option<Simplified> {
    if indices.is_empty() {
        return Some(base.clone());
    }
    let last = indexed_type(sx, source, indices);
    // gep.identity: all indices zero, without a splat
    if term_type(sx, base).as_ref() == Some(ty) && indices.iter().all(|index| is_zero(sx, index)) {
        return Some(base.clone());
    }
    // gep.poison, gep.undef
    if is_poison(sx, base) || indices.iter().any(|index| is_poison(sx, index)) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    if undef(sx, base) {
        return Some(Term::Const(Const::undef(ty.clone())));
    }
    let scalable = scalable(sx, source, indices);
    if indices.len() == 1
        && !scalable
        && let Some(size) = alloc_size(sx, source)
    {
        // gep.zero-size
        if size == 0 && term_type(sx, base).as_ref() == Some(ty) {
            return Some(base.clone());
        }
        if let Some(result) = pointer_difference(sx, base, &indices[0], size, ty) {
            return Some(result);
        }
    }
    if !scalable
        && let Some(last) = &last
        && matches!(base, Term::Value(_))
        && let Some(result) = cancelled_base(sx, base, indices, last, ty)
    {
        return Some(result);
    }
    let base_constant = as_constant(sx, base)?;
    let index_constants: Vec<C> = indices
        .iter()
        .map(|index| as_constant(sx, index))
        .collect::<Option<_>>()?;
    let folded = fold(
        sx,
        &base_constant,
        source,
        &index_constants,
        ty,
        inbounds,
        nuw,
    )?;
    if Rc::ptr_eq(&folded, &base_constant) {
        return Some(base.clone());
    }
    Some(Term::Const(folded))
}

/// get_element_pointer.md for GEPs.
pub fn simplify_gep(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let Props::Op(operation) = properties else {
        return None;
    };
    let GenericProps::Gep(record) = sx.generic(operation) else {
        panic!("a GEP without its properties");
    };
    let source = logical_type(&record.source_element_type)?;
    let (inbounds, nuw) = (record.inbounds, record.nuw);
    simplify(sx, &operands[0], &operands[1..], &source, ty, inbounds, nuw)
}

/// get_element_pointer.md for ptradds, GEPs over `i8`.
pub fn simplify_ptradd(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let nuw = property_flags(sx, properties) & FLAG_NUW != 0;
    let end = operands.len().min(2);
    simplify(sx, &operands[0], &operands[1..end], &I8, ty, false, nuw)
}
