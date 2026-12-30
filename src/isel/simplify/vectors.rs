//! vectors.md: the rules of `insertelement`, `extractelement`, `shufflevector` and the generic
//! vector intrinsics (Python's `isel/simplify/vectors.py`).
//!
//! LLVM 23's simplifyInsertElementInst, simplifyExtractElementInst, simplifyShuffleVectorInst
//! with foldIdentityShuffles, the constant folding of the three instructions, VectorUtils'
//! getSplatValue, isSplatValue and findScalarElement, and the vector intrinsic cases of
//! simplifyIntrinsic ([`simplify_vector_call`]). Where LLVM's fold is not sound, the rule is
//! narrowed: an undef index is out of range only if its type can hold an out-of-range value, a
//! shuffle of a splat with an undef operand needs the splat not to be poison, and so does
//! `vector.insert` of a subvector into undef.
use super::constant::{C, Const};
use super::constant_range::constant_range;
use super::context::{
    Props, Simplified, Sx, Term, as_constant, constant_elements, int_lanes, intrinsic, is_zero,
    mask, null_of, producer, same, same_constant, term_type, undef, vector_constant,
};
use super::poison::guaranteed_not_poison;
use crate::ir::{OperationId, ValueProducer};
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint};
use num_traits::{ToPrimitive, Zero};
use std::rc::Rc;

/// isSplatValue looks through these, and select (MaxAnalysisRecursionDepth).
const BINARY: [GenericOp; 18] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::Udiv,
    GenericOp::Sdiv,
    GenericOp::Urem,
    GenericOp::Srem,
    GenericOp::Shl,
    GenericOp::Lshr,
    GenericOp::Ashr,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Frem,
];
const SPLAT_DEPTH: usize = 6;

/// A vector type's lane count, whether it is scalable, and its element type.
fn vector_parts(ty: &LlvmType) -> Option<(u64, bool, &LlvmType)> {
    match ty {
        LlvmType::Vector {
            count,
            scalable,
            element,
        } => Some((*count, *scalable, element)),
        _ => None,
    }
}

/// A lane index as a Rust index; one past any vector for a value too large.
fn as_index(lane: &BigInt) -> usize {
    lane.to_usize().unwrap_or(usize::MAX)
}

fn operand(sx: &Sx<'_>, op: OperationId, index: usize) -> Term {
    Term::Value(sx.operand(op, index))
}

// Constants

fn is_null(constant: &C) -> bool {
    if constant.is_undef_or_poison() {
        return false;
    }
    null_of(constant.ty()).is_some_and(|null| same_constant(constant, &null))
}

/// Constant::getAggregateElement of a vector constant.
pub fn element_of(constant: &C, index: usize) -> Option<C> {
    let (_, _, element) = vector_parts(constant.ty())?;
    match &**constant {
        Const::Undef { .. } | Const::Poison { .. } => {
            return Some(constant.undef_like(element.clone()));
        }
        Const::Zero { .. } => return null_of(element),
        Const::Splat { lane, .. } => return Some(lane.clone()),
        _ => {}
    }
    let lanes = constant_elements(constant)?;
    lanes.get(index).cloned()
}

/// Constant::getSplatValue without poison lanes.
pub fn splat_constant(constant: &C) -> Option<C> {
    let (_, _, element) = vector_parts(constant.ty())?;
    match &**constant {
        Const::Zero { .. } => return null_of(element),
        Const::Splat { .. } => return element_of(constant, 0),
        Const::Undef { .. } | Const::Poison { .. } => return None,
        _ => {}
    }
    let lanes = constant_elements(constant)?;
    let first = lanes.first()?;
    if !lanes.iter().all(|lane| same_constant(lane, first)) {
        return None;
    }
    Some(first.clone())
}

/// ConstantVector::getSplat.
fn splat_of(ty: &LlvmType, element: &C) -> C {
    let (count, scalable, _) = vector_parts(ty).expect("a vector type");
    if !scalable {
        return vector_constant(vec![element.clone(); count as usize], ty);
    }
    if element.is_poison() {
        return Const::poison(ty.clone());
    }
    if element.is_undef_or_poison() {
        return Const::undef(ty.clone());
    }
    if is_null(element) {
        return Const::zero_aggregate(ty.clone());
    }
    Rc::new(Const::Splat {
        ty: ty.clone(),
        lane: element.clone(),
    })
}

/// The unsigned value of a constant integer index.
fn index(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let constant = as_constant(sx, term)?;
    if !matches!(*constant, Const::Int { .. }) {
        return None;
    }
    int_lanes(&constant)?.first()?.int().cloned()
}

/// The upper bound of the function's `vscale_range`, if it has one.
fn vscale_max(sx: &Sx<'_>) -> Option<u64> {
    let (data, source) = (sx.data?, sx.source?);
    let attributes = data.function_attributes(source.function).ok()?;
    for attribute in attributes {
        if let crate::llvm_ir::Attribute::VScaleRange { maximum, .. } = attribute {
            return maximum.map(u64::from);
        }
    }
    None
}

/// Whether an undef `index` can be chosen out of range: its type holds a value past the last
/// lane. LLVM assumes so whatever the type.
fn undef_index_out_of_range(sx: &Sx<'_>, vector: &LlvmType, index: &Term) -> bool {
    let Some(LlvmType::Integer(bits)) = term_type(sx, index) else {
        return false;
    };
    let (mut lanes, scalable, _) = vector_parts(vector).expect("a vector type");
    if scalable {
        let Some(maximum) = vscale_max(sx) else {
            // A vector has fewer than 2**32 lanes.
            return bits >= 32;
        };
        lanes *= maximum;
    }
    BigInt::from(1) << bits > BigInt::from(lanes)
}

// insertelement

/// ConstantFoldInsertElementInstruction.
fn fold_insert(sx: &Sx<'_>, vector: &C, value: &C, index_c: &C) -> Option<Simplified> {
    let ty = vector.ty();
    let (count, scalable, _) = vector_parts(ty).expect("AssertionError: a vector type");
    if index_c.is_undef_or_poison() {
        if undef_index_out_of_range(sx, ty, &Term::Const(index_c.clone())) {
            return Some(Term::Const(Const::poison(ty.clone())));
        }
        return None;
    }
    if matches!(**vector, Const::Zero { .. }) && is_null(value) {
        return Some(Term::Const(vector.clone()));
    }
    let position = index(sx, &Term::Const(index_c.clone()))?;
    if scalable {
        return None;
    }
    if position >= BigInt::from(count) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    let position = as_index(&position);
    let mut lanes = Vec::new();
    for lane in 0..count as usize {
        let element = if lane == position {
            Some(value.clone())
        } else {
            element_of(vector, lane)
        };
        lanes.push(element?);
    }
    Some(Term::Const(vector_constant(lanes, ty)))
}

/// insertelt.*: simplifyInsertElementInst.
pub fn simplify_insertelement(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (vector, value, index_term) = (&operands[0], &operands[1], &operands[2]);
    let (count, scalable, _) = vector_parts(ty)?;
    let (vector_c, value_c, index_c) = (
        as_constant(sx, vector),
        as_constant(sx, value),
        as_constant(sx, index_term),
    );
    // insertelt.constant
    if let (Some(vector_c), Some(value_c), Some(index_c)) = (&vector_c, &value_c, &index_c) {
        return fold_insert(sx, vector_c, value_c, index_c);
    }
    // insertelt.invalid-index
    if let Some(position) = index(sx, index_term)
        && !scalable
        && position >= BigInt::from(count)
    {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    if undef(sx, index_term) && undef_index_out_of_range(sx, ty, index_term) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    // insertelt.identity
    if value_c.as_ref().is_some_and(|c| c.is_poison())
        || (undef(sx, value) && guaranteed_not_poison(sx, vector, 0))
    {
        return Some(vector.clone());
    }
    if let (Some(vector_c), Some(value_c)) = (&vector_c, &value_c)
        && let Some(splat) = splat_constant(vector_c)
        && same_constant(&splat, value_c)
    {
        return Some(vector.clone());
    }
    // insertelt.extract-roundtrip
    if let Some(extract) = producer(sx, value, GenericOp::ExtractElement)
        && same(sx, &operand(sx, extract, 0), vector)
        && same(sx, &operand(sx, extract, 1), index_term)
    {
        return Some(vector.clone());
    }
    None
}

// extractelement

/// getSplatValue: the scalar of a constant splat, or of a broadcast of lane zero.
pub fn splat_value(sx: &Sx<'_>, term: &Term) -> Option<Term> {
    if let Some(constant) = as_constant(sx, term) {
        return splat_constant(&constant).map(Term::Const);
    }
    let shuffle = producer(sx, term, GenericOp::ShuffleVector)?;
    let mask = shuffle_mask(sx, shuffle)?;
    if !mask.iter().all(|&lane| lane == 0 || lane == -1) {
        return None;
    }
    let insert = producer(sx, &operand(sx, shuffle, 0), GenericOp::InsertElement)?;
    if index(sx, &operand(sx, insert, 2)) != Some(BigInt::zero()) {
        return None;
    }
    Some(operand(sx, insert, 1))
}

/// findScalarElement.
pub fn find_scalar_element(sx: &Sx<'_>, term: &Term, lane: &BigInt) -> Option<Term> {
    let (mut term, mut lane) = (term.clone(), lane.clone());
    loop {
        let ty = term_type(sx, &term)?;
        let (count, scalable, element) = vector_parts(&ty)?;
        if !scalable && lane >= BigInt::from(count) {
            return Some(Term::Const(Const::poison(element.clone())));
        }
        if let Some(constant) = as_constant(sx, &term) {
            return element_of(&constant, as_index(&lane)).map(Term::Const);
        }
        if let Some(insert) = producer(sx, &term, GenericOp::InsertElement) {
            let position = index(sx, &operand(sx, insert, 2))?;
            if position == lane {
                return Some(operand(sx, insert, 1));
            }
            let source = operand(sx, insert, 0);
            if source.is(&term) {
                return None;
            }
            term = source;
            continue;
        }
        if let Some(shuffle) = producer(sx, &term, GenericOp::ShuffleVector)
            && !scalable
        {
            let source_type = term_type(sx, &operand(sx, shuffle, 0));
            let mask = shuffle_mask(sx, shuffle);
            let (Some((width, _, _)), Some(mask)) =
                (source_type.as_ref().and_then(vector_parts), mask)
            else {
                return None;
            };
            let selected = mask[as_index(&lane)];
            if selected < 0 {
                return Some(Term::Const(Const::poison(element.clone())));
            }
            let width = width as i64;
            if selected < width {
                (term, lane) = (operand(sx, shuffle, 0), BigInt::from(selected));
            } else {
                (term, lane) = (operand(sx, shuffle, 1), BigInt::from(selected - width));
            }
            continue;
        }
        if let Some(addition) = producer(sx, &term, GenericOp::Add) {
            let addend = as_constant(sx, &operand(sx, addition, 1));
            let element = addend.and_then(|addend| element_of(&addend, as_index(&lane)));
            if element.is_some_and(|element| is_null(&element)) {
                term = operand(sx, addition, 0);
                continue;
            }
        }
        if scalable && lane < BigInt::from(count) {
            return splat_value(sx, &term);
        }
        return None;
    }
}

/// ConstantFoldExtractElementInstruction.
fn fold_extract(sx: &Sx<'_>, vector: &C, index_c: &C) -> Option<Simplified> {
    let ty = vector.ty();
    let (count, scalable, element) = vector_parts(ty).expect("AssertionError: a vector type");
    if vector.is_poison()
        || (index_c.is_undef_or_poison()
            && undef_index_out_of_range(sx, ty, &Term::Const(index_c.clone())))
    {
        return Some(Term::Const(Const::poison(element.clone())));
    }
    if vector.is_undef_or_poison() {
        return Some(Term::Const(Const::undef(element.clone())));
    }
    let position = index(sx, &Term::Const(index_c.clone()))?;
    if !scalable {
        if position >= BigInt::from(count) {
            return Some(Term::Const(Const::poison(element.clone())));
        }
        return element_of(vector, as_index(&position)).map(Term::Const);
    }
    if position < BigInt::from(count) && matches!(**vector, Const::Zero { .. }) {
        return null_of(element).map(Term::Const);
    }
    None
}

/// extractelt.*: simplifyExtractElementInst.
pub fn simplify_extractelement(
    sx: &mut Sx<'_>,
    operands: &[Term],
    _ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (vector, index_term) = (&operands[0], &operands[1]);
    let ty = term_type(sx, vector)?;
    let (count, scalable, element) = vector_parts(&ty)?;
    let (vector_c, index_c) = (as_constant(sx, vector), as_constant(sx, index_term));
    if let Some(vector_c) = &vector_c {
        // extractelt.constant
        if let Some(index_c) = &index_c {
            return fold_extract(sx, vector_c, index_c);
        }
        if undef(sx, vector) {
            return Some(Term::Const(Const::undef(element.clone())));
        }
    }
    // extractelt.invalid-index
    if undef(sx, index_term) && undef_index_out_of_range(sx, &ty, index_term) {
        return Some(Term::Const(Const::poison(element.clone())));
    }
    if let Some(position) = index(sx, index_term) {
        if !scalable && position >= BigInt::from(count) {
            return Some(Term::Const(Const::poison(element.clone())));
        }
        // extractelt.splat
        if position < BigInt::from(count)
            && let Some(splat) = splat_value(sx, vector)
        {
            return Some(splat);
        }
        // extractelt.insert-chain, extractelt.scalar-tracking
        return find_scalar_element(sx, vector, &position);
    }
    if let Some(insert) = producer(sx, vector, GenericOp::InsertElement)
        && same(sx, &operand(sx, insert, 2), index_term)
    {
        return Some(operand(sx, insert, 1));
    }
    splat_value(sx, vector)
}

// shufflevector

/// The lanes of a shuffle mask constant, -1 for poison and undef.
fn mask_lanes(sx: &Sx<'_>, mask: &Term, count: usize) -> Option<Vec<i64>> {
    let constant = as_constant(sx, mask)?;
    match *constant {
        Const::Undef { .. } | Const::Poison { .. } => return Some(vec![-1; count]),
        Const::Zero { .. } => return Some(vec![0; count]),
        _ => {}
    }
    let lanes = int_lanes(&constant)?;
    Some(
        lanes
            .iter()
            .map(|lane| {
                lane.int()
                    .map_or(-1, |v| v.to_i64().expect("a 32-bit mask lane"))
            })
            .collect(),
    )
}

fn shuffle_mask(sx: &Sx<'_>, shuffle: OperationId) -> Option<Vec<i64>> {
    let result = sx.mir.operation(shuffle).results()[0];
    let ty = term_type(sx, &Term::Value(result))?;
    let (count, _, _) = vector_parts(&ty)?;
    mask_lanes(sx, &operand(sx, shuffle, 2), count as usize)
}

/// ConstantFoldShuffleVectorInstruction.
fn fold_shuffle(first: &C, second: &C, mask: &[i64], ty: &LlvmType) -> Option<C> {
    if mask.iter().all(|&lane| lane == -1) {
        return Some(Const::poison(ty.clone()));
    }
    let (width, scalable, source_element) =
        vector_parts(first.ty()).expect("AssertionError: a vector type");
    if mask.iter().all(|&lane| lane == 0) {
        let mut element = if !scalable {
            element_of(first, 0)
        } else {
            None
        };
        if scalable {
            if first.is_undef_or_poison() {
                element = element_of(first, 0);
            } else if matches!(**first, Const::Zero { .. }) {
                element = null_of(source_element);
            }
        }
        if let Some(element) = element {
            return Some(splat_of(ty, &element));
        }
    }
    if scalable {
        return None;
    }
    let width = width as i64;
    let mut lanes = Vec::new();
    for &lane in mask {
        if lane == -1 || lane >= 2 * width {
            lanes.push(Const::undef(source_element.clone()));
            continue;
        }
        let element = if lane < width {
            element_of(first, lane as usize)
        } else {
            element_of(second, (lane - width) as usize)
        };
        lanes.push(element?);
    }
    Some(vector_constant(lanes, ty))
}

/// How many shuffles a lane is followed through. LLVM stops after three, its limit for recursion that
/// branches; this walk does not. A part of a load that vector legalization widens in steps and slices
/// off again for a store takes four and more.
const SHUFFLE_CHAIN: usize = 8;

/// foldIdentityShuffles: the root vector lane `lane` of the result comes from, at the same
/// lane.
fn identity_root(
    sx: &Sx<'_>,
    lane: i64,
    first: &Term,
    second: &Term,
    selected: i64,
    root: Option<Term>,
) -> Option<Term> {
    let (mut first, mut second, mut selected) = (first.clone(), second.clone(), selected);
    for _ in 0..SHUFFLE_CHAIN {
        if selected == -1 {
            return None;
        }
        let source_type = term_type(sx, &first)?;
        let (width, _, _) = vector_parts(&source_type)?;
        let width = width as i64;
        let (mut element, mut source) = (selected, &first);
        if selected >= width {
            (element, source) = (selected - width, &second);
        }
        if let Some(shuffle) = producer(sx, source, GenericOp::ShuffleVector) {
            let mask = shuffle_mask(sx, shuffle)?;
            (first, second) = (operand(sx, shuffle, 0), operand(sx, shuffle, 1));
            selected = mask[element as usize];
            continue;
        }
        let root = root.unwrap_or_else(|| source.clone());
        if !same(sx, &root, source) || element != lane {
            return None;
        }
        return Some(root);
    }
    None
}

/// shuffle.*: simplifyShuffleVectorInst.
pub fn simplify_shufflevector(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (mut first, mut second) = (operands[0].clone(), operands[1].clone());
    let source = term_type(sx, &first)?;
    let (count, _, _) = vector_parts(ty)?;
    let (width, scalable, _) = vector_parts(&source)?;
    let mut mask = mask_lanes(sx, &operands[2], count as usize)?;
    // shuffle.constant
    if mask.iter().all(|&lane| lane == -1) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    let width = width as i64;
    if !scalable {
        // Inputs the mask does not select are poison.
        if !mask.iter().any(|&lane| 0 <= lane && lane < width) {
            first = Term::Const(Const::poison(source.clone()));
        }
        if !mask.iter().any(|&lane| lane >= width) {
            second = Term::Const(Const::poison(source.clone()));
        }
    }
    let (first_c, second_c) = (as_constant(sx, &first), as_constant(sx, &second));
    if let (Some(first_c), Some(second_c)) = (&first_c, &second_c) {
        return fold_shuffle(first_c, second_c, &mask, ty).map(Term::Const);
    }
    if !scalable && first_c.is_some() {
        std::mem::swap(&mut first, &mut second);
        mask = mask
            .iter()
            .map(|&lane| {
                if lane < 0 {
                    -1
                } else if lane < width {
                    lane + width
                } else {
                    lane - width
                }
            })
            .collect();
    }
    // shuffle.inserted-constant-splat
    if let Some(insert) = producer(sx, &first, GenericOp::InsertElement)
        && !scalable
        && let Some(inserted) = as_constant(sx, &operand(sx, insert, 1))
        && let Some(position) = index(sx, &operand(sx, insert, 2))
        && mask
            .iter()
            .all(|&lane| lane == -1 || BigInt::from(lane) == position)
    {
        let lanes: Vec<C> = mask
            .iter()
            .map(|&lane| {
                if lane == -1 {
                    Const::poison(inserted.ty().clone())
                } else {
                    inserted.clone()
                }
            })
            .collect();
        return Some(Term::Const(vector_constant(lanes, ty)));
    }
    // shuffle.existing-splat
    if let Some(inner) = producer(sx, &first, GenericOp::ShuffleVector)
        && undef(sx, &second)
        && *ty == source
        && let Some(inner_mask) = shuffle_mask(sx, inner)
        && inner_mask.iter().all(|&lane| lane == inner_mask[0])
        && !inner_mask.is_empty()
        && no_poison_for_undef(sx, &first, &second, &inner_mask)
    {
        return Some(first);
    }
    if scalable || mask.contains(&-1) {
        return None;
    }
    // shuffle.identity, shuffle.chain
    let mut root: Option<Term> = None;
    for (lane, &selected) in mask.iter().enumerate() {
        root = identity_root(sx, lane as i64, &first, &second, selected, root);
        match &root {
            Some(found) if term_type(sx, found).as_ref() == Some(ty) => {}
            _ => return None,
        }
    }
    root
}

/// Can the splat replace lanes selected from undef? The mask belongs to the inner
/// splat. A defined scalar suffices only when the splat has no poison lanes.
/// The outer shuffle's poison lanes can always be refined to splat lanes.
fn no_poison_for_undef(sx: &Sx<'_>, splat: &Term, other: &Term, mask: &[i64]) -> bool {
    if as_constant(sx, other).is_some_and(|c| c.is_poison()) || guaranteed_not_poison(sx, splat, 0)
    {
        return true;
    }
    let Some(scalar) = splat_value(sx, splat) else {
        return false;
    };
    !mask.contains(&-1) && guaranteed_not_poison(sx, &scalar, 0)
}

// Intrinsics

/// isSplatValue without a lane.
pub fn is_splat(sx: &Sx<'_>, term: &Term, depth: usize) -> bool {
    let ty = term_type(sx, term);
    let constant = as_constant(sx, term);
    if let (Some(LlvmType::Vector { .. }), Some(constant)) = (&ty, &constant) {
        return constant.is_undef_or_poison() || splat_constant(constant).is_some();
    }
    if let Some(shuffle) = producer(sx, term, GenericOp::ShuffleVector) {
        return shuffle_mask(sx, shuffle)
            .is_some_and(|mask| mask.iter().all(|&lane| lane == mask[0]) && !mask.is_empty());
    }
    let Term::Value(value) = term else {
        return false;
    };
    if depth >= SPLAT_DEPTH {
        return false;
    }
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return false;
    };
    let opcode = sx.opcode(operation);
    let operands: Vec<Term> = if BINARY.iter().any(|name| name.id() == opcode) {
        vec![operand(sx, operation, 0), operand(sx, operation, 1)]
    } else if opcode == GenericOp::Select.id() {
        sx.operands(operation)
            .into_iter()
            .map(Term::Value)
            .collect()
    } else {
        return false;
    };
    operands
        .iter()
        .all(|operand| is_splat(sx, operand, depth + 1))
}

/// The unsigned minimum and maximum of an integer, from its constant range and known bits
/// (computeConstantRangeIncludingKnownBits).
fn offset_bounds(sx: &Sx<'_>, term: &Term) -> Option<(BigInt, BigInt)> {
    let Some(LlvmType::Integer(bits)) = term_type(sx, term) else {
        return None;
    };
    let mask = mask(bits);
    let known_range = constant_range(sx, term, false, 0);
    let (mut low, mut high) = (known_range.unsigned_min(), known_range.unsigned_max());
    if let Some(known) = known_bits(sx, term, 0) {
        let to_int = |value: BigUint| BigInt::from(value);
        low = low.max(to_int(known.one.clone()));
        high = high.min(!to_int(known.zero.clone()) & &mask);
    }
    Some((low, high))
}

/// vector.splice.
fn splice(sx: &mut Sx<'_>, name: &str, arguments: &[Term], ty: &LlvmType) -> Option<Simplified> {
    let (first, second, offset) = (&arguments[0], &arguments[1], &arguments[2]);
    if name == "llvm.vector.splice.right"
        && let Some((found, found_arguments)) = intrinsic(sx, first)
        && found == "llvm.vector.splice.left"
        && as_constant(sx, &Term::Value(found_arguments[0])).is_some_and(|c| c.is_poison())
        && as_constant(sx, second).is_some_and(|c| c.is_poison())
        && same(sx, &Term::Value(found_arguments[2]), offset)
        && term_type(sx, &Term::Value(found_arguments[1])).as_ref() == Some(ty)
    {
        return Some(Term::Value(found_arguments[1]));
    }
    if undef(sx, offset) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    let offset_type = term_type(sx, offset);
    let bounds = offset_bounds(sx, offset);
    let (Some(LlvmType::Integer(bits)), Some((low, high))) = (offset_type, bounds) else {
        return None;
    };
    let mask = mask(bits);
    let (count, scalable, _) = vector_parts(ty).expect("a vector type");
    let mut lanes = BigInt::from(count);
    if scalable {
        lanes = match vscale_max(sx) {
            None => mask,
            Some(maximum) => (lanes * maximum).min(mask),
        };
    }
    if low > lanes {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    if high.is_zero() {
        return Some(if name == "llvm.vector.splice.left" {
            first.clone()
        } else {
            second.clone()
        });
    }
    None
}

/// vector.interleave.
fn interleave(sx: &Sx<'_>, arguments: &[Term], ty: &LlvmType, factor: usize) -> Option<Simplified> {
    if arguments.len() != factor {
        return None;
    }
    let mut tuple_value: Option<Term> = None;
    for (position, argument) in arguments.iter().enumerate() {
        let extract = producer(sx, argument, GenericOp::ExtractValue)?;
        let GenericProps::Indices(record) = sx.generic(extract) else {
            return None;
        };
        if record.indices != [position as i64] {
            return None;
        }
        let source = operand(sx, extract, 0);
        match &tuple_value {
            None => tuple_value = Some(source),
            Some(tuple) if !source.is(tuple) => return None,
            Some(_) => {}
        }
    }
    let (found, found_arguments) = intrinsic(sx, tuple_value.as_ref()?)?;
    if found != format!("llvm.vector.deinterleave{factor}") {
        return None;
    }
    let result = Term::Value(found_arguments[0]);
    (term_type(sx, &result).as_ref() == Some(ty)).then_some(result)
}

/// vector.active-lane-mask, with ConstantFoldCall for fixed masks.
fn active_lane_mask(sx: &Sx<'_>, arguments: &[Term], ty: &LlvmType) -> Option<Simplified> {
    let (begin, end) = (&arguments[0], &arguments[1]);
    let (count, scalable, element) = vector_parts(ty).expect("a vector type");
    if is_zero(sx, end) {
        return Some(Term::Const(splat_of(ty, &Const::int(element.clone(), 0))));
    }
    let (first, limit) = (index(sx, begin), index(sx, end));
    if !scalable {
        let (first, limit) = (first?, limit?);
        let wrap = BigInt::from(1) << 64;
        let lanes: Vec<C> = (0..count)
            .map(|i| {
                let active = (&first + BigInt::from(i)) % &wrap < limit;
                Const::int(element.clone(), u8::from(active))
            })
            .collect();
        return Some(Term::Const(vector_constant(lanes, ty)));
    }
    let maximum = vscale_max(sx)?;
    if first != Some(BigInt::zero()) {
        return None;
    }
    let limit = limit?;
    if limit >= BigInt::from(count) * maximum {
        return Some(Term::Const(splat_of(ty, &Const::int(element.clone(), 1))));
    }
    None
}

/// The vector intrinsics [`simplify_vector_call`] handles.
pub const VECTOR_INTRINSICS: [&str; 14] = [
    "llvm.vector.reverse",
    "llvm.experimental.vp.reverse",
    "llvm.vector.extract",
    "llvm.vector.insert",
    "llvm.vector.splice.left",
    "llvm.vector.splice.right",
    "llvm.get.active.lane.mask",
    "llvm.vector.interleave2",
    "llvm.vector.interleave3",
    "llvm.vector.interleave4",
    "llvm.vector.interleave5",
    "llvm.vector.interleave6",
    "llvm.vector.interleave7",
    "llvm.vector.interleave8",
];

/// The vector intrinsics of simplifyIntrinsic.
pub fn simplify_vector_call(
    sx: &mut Sx<'_>,
    name: &str,
    arguments: &[Term],
    ty: &LlvmType,
) -> Option<Simplified> {
    if !ty.is_vector() || arguments.is_empty() {
        return None;
    }
    if name == "llvm.vector.reverse" {
        // vector.reverse
        if let Some((found, found_arguments)) = intrinsic(sx, &arguments[0])
            && found == name
        {
            return Some(Term::Value(found_arguments[0]));
        }
        return is_splat(sx, &arguments[0], 0).then(|| arguments[0].clone());
    }
    if name == "llvm.experimental.vp.reverse" && arguments.len() == 3 {
        // vector.vp-reverse
        if let Some((found, found_arguments)) = intrinsic(sx, &arguments[0])
            && found == name
            && same(sx, &Term::Value(found_arguments[2]), &arguments[2])
        {
            return Some(Term::Value(found_arguments[0]));
        }
        return is_splat(sx, &arguments[0], 0).then(|| arguments[0].clone());
    }
    if name == "llvm.vector.extract" && arguments.len() == 2 {
        // vector.extract-roundtrip
        if let Some((found, found_arguments)) = intrinsic(sx, &arguments[0])
            && found == "llvm.vector.insert"
            && index(sx, &Term::Value(found_arguments[2])) == Some(BigInt::zero())
            && index(sx, &arguments[1]) == Some(BigInt::zero())
            && term_type(sx, &Term::Value(found_arguments[1])).as_ref() == Some(ty)
        {
            return Some(Term::Value(found_arguments[1]));
        }
        return None;
    }
    if name == "llvm.vector.insert" && arguments.len() == 3 {
        // vector.insert-roundtrip
        let (base, part, offset) = (&arguments[0], &arguments[1], &arguments[2]);
        let (found, found_arguments) = intrinsic(sx, part)?;
        if found != "llvm.vector.extract" || index(sx, offset) != Some(BigInt::zero()) {
            return None;
        }
        let whole = Term::Value(found_arguments[0]);
        if index(sx, &Term::Value(found_arguments[1])) != Some(BigInt::zero())
            || term_type(sx, &whole).as_ref() != Some(ty)
        {
            return None;
        }
        // The lanes of an undef base past the subvector must not become poison.
        if same(sx, base, &whole) || as_constant(sx, base).is_some_and(|c| c.is_poison()) {
            return Some(whole);
        }
        if undef(sx, base)
            && (term_type(sx, part).as_ref() == Some(ty) || guaranteed_not_poison(sx, &whole, 0))
        {
            return Some(whole);
        }
        return None;
    }
    if matches!(name, "llvm.vector.splice.left" | "llvm.vector.splice.right") {
        return if arguments.len() == 3 {
            splice(sx, name, arguments, ty)
        } else {
            None
        };
    }
    if name == "llvm.get.active.lane.mask" && arguments.len() == 2 {
        return active_lane_mask(sx, arguments, ty);
    }
    if let Some(factor) = name.strip_prefix("llvm.vector.interleave") {
        let factor = factor.parse().expect("ValueError: an interleave factor");
        return interleave(sx, arguments, ty, factor);
    }
    None
}
