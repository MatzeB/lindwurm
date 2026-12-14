//! insert_extract_value.md: the rules of `insertvalue` and `extractvalue` (Python's
//! `isel/simplify/insert_extract_value.py`).
//!
//! [`simplify_insertvalue`] and [`simplify_extractvalue`] are LLVM 23's simplifyInsertValueInst
//! and simplifyExtractValueInst: constant folding of aggregates (fields of zero, undef and
//! poison aggregates are such values of the field type; results take the form LLVM's uniquing
//! gives them), poison and undef insertions, inserting an extracted field back, extracting
//! through a chain of insertions, and the multiply-by-one overflow tuple. The index path is in
//! the properties (`indices`).
use super::constant::{C, Const};
use super::context::{
    Props, Simplified, Sx, Term, as_constant, constant_elements, intrinsic, is_poison, null_of,
    producer, splat, term_type, undef,
};
use super::icmp::{boolean, boolean_type};
use super::poison::guaranteed_not_poison;
use super::value_tracking::resolved_in;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_traits::{One, Zero};
use std::rc::Rc;

fn is_null(constant: &Const) -> bool {
    match constant {
        Const::Zero { .. } | Const::Null { .. } => true,
        Const::Int { value, .. } => value.is_zero(),
        Const::Fp { bits, .. } => *bits == 0,
        _ => false,
    }
}

/// The struct or array constant of `fields`, as LLVM's uniquing would give it: whole poison,
/// undef or zero where all fields are.
pub fn aggregate_constant(fields: Vec<C>, ty: &LlvmType) -> C {
    if !fields.is_empty() && fields.iter().all(|f| f.is_poison()) {
        return Const::poison(ty.clone());
    }
    if !fields.is_empty() && fields.iter().all(|f| f.is_undef_or_poison()) {
        return Const::undef(ty.clone());
    }
    if fields.iter().all(|f| is_null(f)) {
        return Const::zero_aggregate(ty.clone());
    }
    if matches!(ty, LlvmType::Struct { .. } | LlvmType::Named(_)) {
        return Rc::new(Const::Struct {
            ty: ty.clone(),
            fields,
        });
    }
    Rc::new(Const::Array {
        ty: ty.clone(),
        elements: fields,
    })
}

fn indices_of(sx: &Sx<'_>, properties: Props) -> Option<Vec<i64>> {
    // Python's `isinstance(properties, Operation)`: a property record is none.
    let Props::Op(operation) = properties else {
        return None;
    };
    let GenericProps::Indices(record) = sx.generic(operation) else {
        panic!("an operation without its indices");
    };
    Some(record.indices.clone())
}

fn field_types(data: Option<&crate::llvm_ir::Module>, ty: &LlvmType) -> Option<Vec<LlvmType>> {
    match resolved_in(data, ty) {
        LlvmType::Struct { fields, .. } => Some(fields),
        LlvmType::Array { count, element } => Some(vec![*element; count as usize]),
        _ => None,
    }
}

/// The fields of a constant struct or array.
fn fields(sx: &Sx<'_>, constant: &C) -> Option<Vec<C>> {
    constant_fields(sx.data, constant)
}

/// [`fields`] of a constant of the module with `data`.
pub fn constant_fields(data: Option<&crate::llvm_ir::Module>, constant: &C) -> Option<Vec<C>> {
    let types = field_types(data, constant.ty())?;
    match &**constant {
        Const::Poison { .. } => Some(types.into_iter().map(Const::poison).collect()),
        Const::Undef { .. } => Some(types.into_iter().map(Const::undef).collect()),
        Const::Zero { .. } => types.iter().map(null_of).collect(),
        Const::Struct { fields, .. } => Some(fields.clone()),
        Const::Array { elements, .. } => Some(elements.clone()),
        Const::DataArray { ty, bytes } => {
            let LlvmType::Array { element, .. } = ty else {
                return None;
            };
            if **element != LlvmType::Integer(8) {
                return None;
            }
            Some(
                bytes
                    .iter()
                    .map(|&byte| Const::int((**element).clone(), i64::from(byte as i8)))
                    .collect(),
            )
        }
        _ => None,
    }
}

/// extractvalue.constant: LLVM's ConstantFoldExtractValueInstruction.
fn extract(sx: &Sx<'_>, constant: &C, indices: &[i64]) -> Option<C> {
    let mut constant = constant.clone();
    for &index in indices {
        let fields = fields(sx, &constant)?;
        let index = usize::try_from(index).ok().filter(|&i| i < fields.len())?;
        constant = fields[index].clone();
    }
    Some(constant)
}

/// insertvalue.constant: LLVM's ConstantFoldInsertValueInstruction.
fn insert(sx: &Sx<'_>, aggregate: &C, value: &C, indices: &[i64]) -> Option<C> {
    let Some((&index, rest)) = indices.split_first() else {
        return Some(value.clone());
    };
    let mut fields = fields(sx, aggregate)?;
    let index = usize::try_from(index).ok().filter(|&i| i < fields.len())?;
    let inner = insert(sx, &fields[index], value, rest)?;
    fields[index] = inner;
    Some(aggregate_constant(fields, aggregate.ty()))
}

/// The undef matcher: undef or poison, also an aggregate or vector of nothing else.
fn recognized_undef(sx: &Sx<'_>, term: &Term) -> bool {
    if undef(sx, term) {
        return true;
    }
    if !sx.use_undef {
        return false;
    }
    let Some(constant) = as_constant(sx, term) else {
        return false;
    };
    let parts = match fields(sx, &constant) {
        Some(parts) => Some(parts),
        // A scalar is its own lane: no parts to look into.
        None if !constant.ty().is_vector() => return false,
        None => constant_elements(&constant),
    };
    parts.is_some_and(|parts| {
        !parts.is_empty()
            && parts.iter().all(|part| {
                part.is_undef_or_poison() || recognized_undef(sx, &Term::Const(part.clone()))
            })
    })
}

/// insertvalue.constant, insertvalue.holes and insertvalue.extract-roundtrip.
pub fn simplify_insertvalue(
    sx: &mut Sx<'_>,
    operands: &[Term],
    _ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let indices = indices_of(sx, properties)?;
    let (aggregate, value) = (&operands[0], &operands[1]);
    let (aggregate_value, value_constant) = (as_constant(sx, aggregate), as_constant(sx, value));
    if let (Some(aggregate_value), Some(value_constant)) = (&aggregate_value, &value_constant) {
        return insert(sx, aggregate_value, value_constant, &indices).map(Term::Const);
    }
    // insertvalue.holes
    if is_poison(sx, value)
        || (recognized_undef(sx, value) && guaranteed_not_poison(sx, aggregate, 0))
    {
        return Some(aggregate.clone());
    }
    // insertvalue.extract-roundtrip
    if let Some(extract) = producer(sx, value, GenericOp::ExtractValue)
        // Python passes `extract.properties`, which has no indices: this never holds.
        && indices_of(sx, Props::Record(extract)).as_ref()
            == Some(&indices)
    {
        let source = Term::Value(sx.operand(extract, 0));
        if term_type(sx, &source) == term_type(sx, aggregate) {
            if is_poison(sx, aggregate)
                || (recognized_undef(sx, aggregate) && guaranteed_not_poison(sx, &source, 0))
            {
                return Some(source);
            }
            if source.is(aggregate) {
                return Some(aggregate.clone());
            }
        }
    }
    None
}

/// extractvalue.constant, extractvalue.insert-chain and extractvalue.umul-overflow-one.
pub fn simplify_extractvalue(
    sx: &mut Sx<'_>,
    operands: &[Term],
    _ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let indices = indices_of(sx, properties)?;
    let aggregate = &operands[0];
    if let Some(constant) = as_constant(sx, aggregate) {
        return extract(sx, &constant, &indices).map(Term::Const);
    }
    // extractvalue.insert-chain: back through insertions of other fields
    let mut current = aggregate.clone();
    let mut seen: Vec<Term> = Vec::new();
    while let Some(insertion) = producer(sx, &current, GenericOp::InsertValue) {
        if seen.iter().any(|other| current.is(other)) {
            break;
        }
        seen.push(current.clone());
        // Python passes `insertion.properties`, which has no indices: the chain ends here.
        let Some(inserted) = indices_of(sx, Props::Record(insertion)) else {
            break;
        };
        let common = inserted.len().min(indices.len());
        if inserted[..common] == indices[..common] {
            if inserted.len() == indices.len() {
                return Some(Term::Value(sx.operand(insertion, 1)));
            }
            break;
        }
        current = Term::Value(sx.operand(insertion, 0));
    }
    // extractvalue.umul-overflow-one
    if let Some((name, arguments)) = intrinsic(sx, aggregate)
        && name == "llvm.umul.with.overflow"
        && indices.len() == 1
    {
        let (x, y) = (Term::Value(arguments[0]), Term::Value(arguments[1]));
        let other = if splat(sx, &y).is_some_and(|v| v.is_one()) {
            Some(x)
        } else if splat(sx, &x).is_some_and(|v| v.is_one()) {
            Some(y)
        } else {
            None
        };
        if let Some(other) = other {
            if indices[0] == 0 {
                return Some(other);
            }
            if let Some(operand_type) = term_type(sx, &other) {
                return Some(Term::Const(boolean(&boolean_type(&operand_type), false)));
            }
        }
    }
    None
}
