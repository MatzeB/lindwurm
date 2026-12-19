//! Check that the types of generic MIR operations agree as their opcodes say (Python's
//! `isel/generic_type_verify.py`).
//!
//! [`generic_type_errors`] lists what is wrong with an operation's types, [`edge_type_error`] what
//! is wrong with the value an edge passes a block argument. The rules are LLVM's for the
//! instruction an opcode stands for: `add` takes and gives one type, `icmp` gives `i1` or a vector
//! of `i1` as long as its operands, `trunc` narrows an integer of as many lanes, `extract_value`
//! gives the member its indices name.
//!
//! Types are logical: a legalized carrier (`i32<i8>`) counts as its source type. Where scalar
//! legalization chose the width of an operation (`operation_bits`), the source types no longer have
//! to match, as the operands may have been extended or masked to the carrier, and the operands and
//! the result instead share one carrier at least that wide. A value without a generic type, as on
//! a boundary to machine MIR, is not compared. Data operands are those that are not states: state
//! threading has its own check (`mir/verify`).
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::{GenericProps, Indices};
use crate::mir::{Context, GenericOp, LlvmType, OperationProperties, Type};

/// The LLVM type a generic value type stands for, or None for another.
pub fn logical_type(ty: &Type) -> Option<LlvmType> {
    match ty {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        Type::Scalar {
            bits, source: None, ..
        } => Some(LlvmType::Integer(*bits)),
        Type::Scalar {
            source: Some(source),
            ..
        } => Some(LlvmType::from_mir_text(source)),
        Type::Fixed(inner, _) => logical_type(inner),
        _ => None,
    }
}

fn is_carrier(ty: &Type) -> bool {
    matches!(ty.unconstrained(), Type::Scalar { .. })
}

fn carrier_bits(ty: &Type) -> Option<u32> {
    match ty.unconstrained() {
        Type::Scalar { bits, .. } => Some(*bits),
        Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Integer(bits) => Some(bits),
            _ => None,
        },
        _ => None,
    }
}

fn scalar(ty: &LlvmType) -> &LlvmType {
    match ty {
        LlvmType::Vector { element, .. } => element,
        other => other,
    }
}

fn lanes(ty: &LlvmType) -> Option<(u64, bool)> {
    match ty {
        LlvmType::Vector {
            count, scalable, ..
        } => Some((*count, *scalable)),
        _ => None,
    }
}

fn float_bits(ty: &LlvmType) -> Option<u32> {
    Some(match ty {
        LlvmType::Half | LlvmType::BFloat => 16,
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::X86Fp80 => 80,
        LlvmType::Fp128 | LlvmType::PpcFp128 => 128,
        _ => return None,
    })
}

fn is_int(ty: &LlvmType) -> bool {
    matches!(scalar(ty), LlvmType::Integer(_))
}

fn is_float(ty: &LlvmType) -> bool {
    float_bits(scalar(ty)).is_some()
}

fn is_pointer(ty: &LlvmType) -> bool {
    matches!(scalar(ty), LlvmType::Pointer { .. })
}

/// The width of an integer or floating-point scalar or vector.
fn bits(ty: &LlvmType) -> Option<u64> {
    let bits = match scalar(ty) {
        LlvmType::Integer(bits) => *bits,
        other => float_bits(other)?,
    };
    Some(u64::from(bits) * lanes(ty).map_or(1, |(count, _)| count))
}

/// `i1`, or a vector of `i1` with as many lanes as `like`.
fn is_condition(ty: &LlvmType, like: &LlvmType) -> bool {
    match lanes(like) {
        None => *ty == LlvmType::Integer(1),
        Some(count) => {
            matches!(ty, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1))
                && lanes(ty) == Some(count)
        }
    }
}

/// The member that `indices` name, or None if they name none. An identified struct type is
/// resolved through the bodies the module's data gives; `Err` where one is unknown, which is then
/// not compared.
fn member(ty: &LlvmType, indices: &[i64]) -> Result<Option<LlvmType>, ()> {
    let mut ty = ty.clone();
    for &index in indices {
        if let LlvmType::Named(_) = ty {
            let resolved = ty.resolved().into_owned();
            if matches!(resolved, LlvmType::Named(_)) {
                return Err(());
            }
            ty = resolved;
        }
        let Ok(index) = usize::try_from(index) else {
            return Ok(None);
        };
        ty = match ty {
            LlvmType::Struct { fields, .. } => match fields.get(index) {
                Some(field) => field.clone(),
                None => return Ok(None),
            },
            LlvmType::Array { count, element } => {
                if index as u64 >= count {
                    return Ok(None);
                }
                *element
            }
            _ => return Ok(None),
        };
    }
    Ok(Some(ty))
}

fn name(ty: Option<&LlvmType>) -> String {
    ty.map_or_else(|| "?".to_string(), |ty| ty.to_string())
}

fn names(types: &[&LlvmType]) -> String {
    types
        .iter()
        .map(|ty| ty.to_string())
        .collect::<Vec<_>>()
        .join(", ")
}

/// The data operands and results of one operation, with logical types; None where some value has
/// no generic type.
struct Shape {
    values: Vec<ValueId>,
    operands: Vec<Option<LlvmType>>,
    results: Vec<Option<LlvmType>>,
}

impl Shape {
    fn new(c: &Context, operation: OperationId) -> Self {
        let values: Vec<ValueId> = c
            .operation(operation)
            .operands()
            .iter()
            .filter_map(|&operand| c.operand(operand).value)
            .filter(|&value| c.value(value).ty != Type::State)
            .collect();
        let operands = values
            .iter()
            .map(|&value| logical_type(&c.value(value).ty))
            .collect();
        let results = c
            .operation(operation)
            .results()
            .iter()
            .filter(|&&result| c.value(result).ty != Type::State)
            .map(|&result| logical_type(&c.value(result).ty))
            .collect();
        Self {
            values,
            operands,
            results,
        }
    }

    /// The types of the data operands and results if there are that many and all have generic
    /// types, else None, reporting a wrong count.
    fn arity(
        &self,
        errors: &mut Vec<String>,
        operands: usize,
        results: usize,
    ) -> Option<(Vec<LlvmType>, Vec<LlvmType>)> {
        if self.operands.len() != operands || self.results.len() != results {
            errors.push(format!(
                "Expected {operands} data operands and {results} results, got {} and {}",
                self.operands.len(),
                self.results.len()
            ));
            return None;
        }
        let operands: Option<Vec<LlvmType>> = self.operands.iter().cloned().collect();
        let results: Option<Vec<LlvmType>> = self.results.iter().cloned().collect();
        Some((operands?, results?))
    }
}

/// The width an operation computes in: its `operation_bits`, or, when that is missing, the
/// logical width of the result, for a comparison that of its operands (Python's
/// `implied_operation_bits`).
fn operation_bits(c: &Context, operation: OperationId) -> Option<u32> {
    let own = c
        .operation(operation)
        .properties::<OperationProperties>()
        .and_then(|properties| match properties.generic() {
            GenericProps::BinOp(record) => record.operation_bits,
            GenericProps::Compare(record) => record.operation_bits,
            GenericProps::Cast(record) => record.operation_bits,
            _ => None,
        });
    if let Some(bits) = own {
        return u32::try_from(bits).ok();
    }
    let op = c.operation(operation);
    let first = if c.opcode(operation) == GenericOp::Icmp.id() {
        op.operands()
            .first()
            .and_then(|&operand| c.operand(operand).value)
    } else {
        op.results().first().copied()
    }?;
    // An integer's own width, or a pointer carrier's.
    match &c.value(first).ty.unconstrained() {
        Type::Scalar { bits, source, .. } => match source.as_deref().map(LlvmType::from_mir_text) {
            Some(LlvmType::Integer(width)) => Some(width),
            _ => Some(*bits),
        },
        Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Integer(bits) => Some(bits),
            _ => None,
        },
        _ => None,
    }
}

/// Once scalar legalization has given an integer operation carriers, its operands and, with
/// `result`, its result share one carrier at least as wide as the operation computes, and one source
/// width (`check_source_widths()`). True if a value has a carrier, which then replaces the type
/// checks: an extended i1 counts as an integer of the carrier's width.
fn widened(
    c: &Context,
    operation: OperationId,
    shape: &Shape,
    result: bool,
    errors: &mut Vec<String>,
) -> bool {
    let mut values = shape.values.clone();
    if result {
        values.push(c.operation(operation).results()[0]);
    }
    if !values.iter().any(|&value| is_carrier(&c.value(value).ty)) {
        return false;
    }
    let width = operation_bits(c, operation);
    let carriers: Vec<Option<u32>> = values
        .iter()
        .map(|&value| carrier_bits(&c.value(value).ty))
        .collect();
    let known: Vec<u32> = carriers.iter().flatten().copied().collect();
    let distinct = known.windows(2).any(|pair| pair[0] != pair[1]);
    if distinct || width.is_some_and(|width| known.first().is_some_and(|&bits| bits < width)) {
        let width = width.map_or_else(|| "None".to_string(), |w| w.to_string());
        errors.push(format!(
            "Operands and result of a {width}-bit operation need one carrier of at least {width} \
             bits, got {}",
            carriers
                .iter()
                .map(|bits| bits.map_or_else(|| "?".to_string(), |bits| format!("i{bits}")))
                .collect::<Vec<_>>()
                .join(", ")
        ));
    } else {
        check_source_widths(c, operation, shape, errors);
    }
    true
}

/// The integers an operation combines in carriers have one source width nevertheless:
/// simplification reads values at that width, and takes a constant -64 of an i7 for 64 beside an
/// i32. Shift amounts are numbers of their own. The mask that clears the bits above a value's source
/// width is a constant of the carrier: its result declares the zero extension.
fn check_source_widths(
    c: &Context,
    operation: OperationId,
    shape: &Shape,
    errors: &mut Vec<String>,
) {
    let opcode = c.opcode(operation);
    let result = &c.value(c.operation(operation).results()[0]).ty;
    if opcode == GenericOp::And.id()
        && is_carrier(result)
        && crate::isel::legalize::declared_extension(result).is_some()
    {
        return;
    }
    let shifts = [GenericOp::Shl, GenericOp::Lshr, GenericOp::Ashr];
    let operands = if shifts.iter().any(|shift| shift.id() == opcode) {
        &shape.operands[..1]
    } else {
        &shape.operands[..]
    };
    let results = if opcode == GenericOp::Icmp.id() {
        &[][..]
    } else {
        &shape.results[..]
    };
    let mut widths = operands.iter().chain(results).filter_map(|ty| match ty {
        Some(LlvmType::Integer(bits)) => Some(*bits),
        _ => None,
    });
    let Some(first) = widths.next() else {
        return;
    };
    if widths.any(|bits| bits != first) {
        let all = |types: &[Option<LlvmType>]| names(&types.iter().flatten().collect::<Vec<_>>());
        errors.push(format!(
            "Integers of different widths: {} -> {}",
            all(&shape.operands),
            all(&shape.results)
        ));
    }
}

fn check_binary(c: &Context, operation: OperationId, op: GenericOp, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 2, 1) else {
        return;
    };
    if widened(c, operation, &shape, true, errors) {
        return;
    }
    let (left, right, result) = (&operands[0], &operands[1], &results[0]);
    if !(left == right && right == result) {
        errors.push(format!(
            "Operands and result need one type, got {} -> {result}",
            names(&[left, right])
        ));
    } else if FLOAT_BINARY.contains(&op) {
        if !is_float(result) {
            errors.push(format!("Expected a floating-point type, got {result}"));
        }
    } else if !is_int(result) {
        errors.push(format!("Expected an integer type, got {result}"));
    }
}

fn check_unary(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 1, 1) else {
        return;
    };
    if operands[0] != results[0] {
        errors.push(format!(
            "Operand and result need one type, got {} -> {}",
            operands[0], results[0]
        ));
    }
}

fn check_select(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 3, 1) else {
        return;
    };
    let (condition, if_true, if_false, result) =
        (&operands[0], &operands[1], &operands[2], &results[0]);
    if !(if_true == if_false && if_false == result) {
        errors.push(format!(
            "Both choices and the result need one type, got {} -> {result}",
            names(&[if_true, if_false])
        ));
    } else if *condition != LlvmType::Integer(1) && !is_condition(condition, result) {
        errors.push(format!(
            "Expected an i1 condition or one lane each, got {condition}"
        ));
    }
}

fn check_compare(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 2, 1) else {
        return;
    };
    let (left, right, result) = (&operands[0], &operands[1], &results[0]);
    if widened(c, operation, &shape, false, errors) {
        if *result != LlvmType::Integer(1) {
            errors.push(format!("Expected an i1 result, got {result}"));
        }
        check_compared_extensions(c, operation, &shape, errors);
        return;
    }
    if left != right {
        errors.push(format!(
            "Operands need one type, got {}",
            names(&[left, right])
        ));
    } else if !is_condition(result, left) {
        errors.push(format!(
            "Expected i1 or a vector of i1 as long as the operands, got {result}"
        ));
    }
}

/// The source bits of an integer carrier narrower than `width`.
fn narrow(c: &Context, value: ValueId, width: u32) -> Option<u32> {
    let Type::Scalar { bits, source, .. } = c.value(value).ty.unconstrained() else {
        return None;
    };
    let source_bits = match source.as_deref().map(LlvmType::from_mir_text) {
        None => *bits,
        Some(LlvmType::Integer(bits)) => bits,
        Some(_) => return None,
    };
    (source_bits < width).then_some(source_bits)
}

fn covers(c: &Context, value: ValueId, kind: crate::mir::ExtensionKind, width: u32) -> bool {
    crate::isel::legalize::value_extension(c, value)
        .is_some_and(|extension| extension.covers(kind, width))
}

/// A comparison wider than an operand's source bits reads the carrier above them, which must
/// hold that operand extended: by sign for a signed predicate, else the same way for both, as
/// either extension keeps equality and unsigned order (Python's `_check_compared_extensions`).
fn check_compared_extensions(
    c: &Context,
    operation: OperationId,
    shape: &Shape,
    errors: &mut Vec<String>,
) {
    use crate::mir::ExtensionKind;
    use crate::mir::generic::Predicate;
    let Some(width) = operation_bits(c, operation) else {
        return;
    };
    let narrow: Vec<ValueId> = shape
        .values
        .iter()
        .copied()
        .filter(|&value| narrow(c, value, width).is_some())
        .collect();
    if narrow.is_empty() {
        return;
    }
    let signed = matches!(
        c.operation(operation)
            .properties::<OperationProperties>()
            .map(|properties| properties.generic()),
        Some(GenericProps::Compare(record))
            if matches!(record.pred, Predicate::Slt | Predicate::Sle | Predicate::Sgt | Predicate::Sge)
    );
    let kinds: &[ExtensionKind] = if signed {
        &[ExtensionKind::Sign]
    } else {
        &[ExtensionKind::Zero, ExtensionKind::Sign]
    };
    if kinds
        .iter()
        .any(|&kind| narrow.iter().all(|&value| covers(c, value, kind, width)))
    {
        return;
    }
    let alike = if kinds.len() == 1 {
        "all sign-extended"
    } else {
        "zero- or sign-extended alike"
    };
    errors.push(format!(
        "A {width}-bit comparison reads its operands above their source bits, where they are \
         not {alike}"
    ));
}

/// A store wider than its value's source bits writes the carrier above them, which must hold
/// zeros, as LLVM stores the value zero-extended to its store size (Python's `_check_store`).
fn check_store(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let width = match c
        .operation(operation)
        .properties::<OperationProperties>()
        .map(|properties| properties.generic())
    {
        Some(GenericProps::Store(record)) => record.memory_bits,
        _ => None,
    };
    let (Some(width), Some(&operand)) = (width, c.operation(operation).operands().first()) else {
        return;
    };
    let Ok(width) = u32::try_from(width) else {
        return;
    };
    let Some(value) = c.operand(operand).value else {
        return;
    };
    if narrow(c, value, width).is_some()
        && !covers(c, value, crate::mir::ExtensionKind::Zero, width)
    {
        errors.push(format!(
            "A {width}-bit store writes its value's carrier above its source bits, which hold no \
             zero extension of it"
        ));
    }
}

/// trunc, zext, sext, fptrunc, fpext: as many lanes, narrower or wider.
fn check_resize(
    c: &Context,
    operation: OperationId,
    kind: fn(&LlvmType) -> bool,
    wider: bool,
    errors: &mut Vec<String>,
) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 1, 1) else {
        return;
    };
    let (source, result) = (&operands[0], &results[0]);
    if !(kind(source) && kind(result)) || lanes(source) != lanes(result) {
        errors.push(format!("Cannot convert {source} to {result}"));
        return;
    }
    let (from, to) = (
        bits(source).expect("a width"),
        bits(result).expect("a width"),
    );
    if (wider && to <= from) || (!wider && to >= from) {
        errors.push(format!(
            "Expected a {} result, got {source} -> {result}",
            if wider { "wider" } else { "narrower" }
        ));
    }
}

/// Between integers, floating point and pointers, lane by lane.
fn check_conversion(
    c: &Context,
    operation: OperationId,
    from: fn(&LlvmType) -> bool,
    to: fn(&LlvmType) -> bool,
    errors: &mut Vec<String>,
) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 1, 1) else {
        return;
    };
    let (source, result) = (&operands[0], &results[0]);
    if !from(source) || !to(result) || lanes(source) != lanes(result) {
        errors.push(format!("Cannot convert {source} to {result}"));
    }
}

fn check_bitcast(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 1, 1) else {
        return;
    };
    let (source, result) = (&operands[0], &results[0]);
    let valid = if is_pointer(source) || is_pointer(result) {
        is_pointer(source) && is_pointer(result) && lanes(source) == lanes(result)
    } else {
        match (bits(source), bits(result)) {
            (Some(from), Some(to)) => from == to,
            _ => true,
        }
    };
    if !valid {
        errors.push(format!("Cannot convert {source} to {result}"));
    }
}

fn check_extract_element(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 2, 1) else {
        return;
    };
    let (vector, index, result) = (&operands[0], &operands[1], &results[0]);
    if !matches!(vector, LlvmType::Vector { element, .. } if **element == *result) {
        errors.push(format!("Expected a lane of {vector}, got {result}"));
    } else if !matches!(index, LlvmType::Integer(_)) {
        errors.push(format!("Expected an integer lane index, got {index}"));
    }
}

fn check_insert_element(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 3, 1) else {
        return;
    };
    let (vector, element, index, result) = (&operands[0], &operands[1], &operands[2], &results[0]);
    if !matches!(vector, LlvmType::Vector { element: lane, .. } if **lane == *element)
        || vector != result
    {
        errors.push(format!(
            "Expected a lane of the vector and the vector, got {} -> {result}",
            names(&[vector, element])
        ));
    } else if !matches!(index, LlvmType::Integer(_)) {
        errors.push(format!("Expected an integer lane index, got {index}"));
    }
}

fn check_shuffle(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 3, 1) else {
        return;
    };
    let (first, second, mask, result) = (&operands[0], &operands[1], &operands[2], &results[0]);
    let valid = match (first, result, mask) {
        (
            LlvmType::Vector { element, .. },
            LlvmType::Vector {
                element: result_element,
                count: result_count,
                ..
            },
            LlvmType::Vector {
                count: mask_count, ..
            },
        ) => first == second && element == result_element && mask_count == result_count,
        _ => false,
    };
    if !valid {
        errors.push(format!(
            "Expected two vectors of one type and a mask as long as the result, got {} -> \
             {result}",
            names(&[first, second, mask])
        ));
    }
}

fn indices(c: &Context, operation: OperationId) -> Vec<i64> {
    match c
        .operation(operation)
        .properties::<OperationProperties>()
        .map(|properties| properties.generic())
    {
        Some(GenericProps::Indices(Indices { indices })) => indices.clone(),
        _ => Vec::new(),
    }
}

fn index_text(indices: &[i64]) -> String {
    format!(
        "[{}]",
        indices
            .iter()
            .map(i64::to_string)
            .collect::<Vec<_>>()
            .join(", ")
    )
}

fn check_extract_value(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 1, 1) else {
        return;
    };
    let indices = indices(c, operation);
    let Ok(found) = member(&operands[0], &indices) else {
        return;
    };
    if found.as_ref() != Some(&results[0]) {
        errors.push(format!(
            "Member {} of {} is not {}",
            index_text(&indices),
            operands[0],
            results[0]
        ));
    }
}

fn check_insert_value(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 2, 1) else {
        return;
    };
    let (aggregate, value, result) = (&operands[0], &operands[1], &results[0]);
    let indices = indices(c, operation);
    let Ok(found) = member(aggregate, &indices) else {
        return;
    };
    if aggregate != result || found.as_ref() != Some(value) {
        errors.push(format!(
            "Expected {aggregate} and its member {}, got {value} -> {result}",
            index_text(&indices)
        ));
    }
}

fn check_pointer_add(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 2, 1) else {
        return;
    };
    let (base, offset, result) = (&operands[0], &operands[1], &results[0]);
    if base != result || !is_pointer(result) || !is_int(offset) {
        errors.push(format!(
            "Expected a pointer and an integer offset, got {} -> {result}",
            names(&[base, offset])
        ));
    }
}

fn check_fma(c: &Context, operation: OperationId, errors: &mut Vec<String>) {
    use super::simplify::context::*;
    let allowed =
        FLAG_REASSOC | FLAG_NNAN | FLAG_NINF | FLAG_NSZ | FLAG_ARCP | FLAG_CONTRACT | FLAG_AFN;
    if let crate::mir::generic::GenericProps::FMA(record) =
        super::rewrite::matchers::generic(c, operation)
        && record.flags.0 & !allowed != 0
    {
        errors.push("FMA flags must be fast-math flags".into());
    }
    let shape = Shape::new(c, operation);
    let Some((operands, results)) = shape.arity(errors, 3, 1) else {
        return;
    };
    let result = &results[0];
    if !is_float(result) || operands.iter().any(|operand| operand != result) {
        errors.push("FMA requires one floating-point type for the operands and result".into());
    }
}

const FLOAT_BINARY: [GenericOp; 5] = [
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Frem,
];

/// What is wrong with the types of `operation`, which its opcode does not relate so (Python's
/// `check_generic_types`).
pub fn generic_type_errors(c: &Context, operation: OperationId, op: GenericOp) -> Vec<String> {
    use GenericOp::*;
    let mut errors = Vec::new();
    let e = &mut errors;
    match op {
        Add | Sub | Mul | Udiv | Sdiv | Urem | Srem | Shl | Lshr | Ashr | And | Or | Xor
        | UmulHigh | Fadd | Fsub | Fmul | Fdiv | Frem => check_binary(c, operation, op, e),
        Fneg | Freeze | Bswap => check_unary(c, operation, e),
        Select => check_select(c, operation, e),
        Icmp | Fcmp => check_compare(c, operation, e),
        Trunc => check_resize(c, operation, is_int, false, e),
        Zext | Sext => check_resize(c, operation, is_int, true, e),
        Fptrunc => check_resize(c, operation, is_float, false, e),
        Fpext => check_resize(c, operation, is_float, true, e),
        Uitofp | Sitofp => check_conversion(c, operation, is_int, is_float, e),
        Fptoui | Fptosi => check_conversion(c, operation, is_float, is_int, e),
        Inttoptr => check_conversion(c, operation, is_int, is_pointer, e),
        Ptrtoint | Ptrtoaddr => check_conversion(c, operation, is_pointer, is_int, e),
        AddrSpaceCast => check_conversion(c, operation, is_pointer, is_pointer, e),
        Bitcast => check_bitcast(c, operation, e),
        ExtractElement => check_extract_element(c, operation, e),
        InsertElement => check_insert_element(c, operation, e),
        ShuffleVector => check_shuffle(c, operation, e),
        ExtractValue => check_extract_value(c, operation, e),
        InsertValue => check_insert_value(c, operation, e),
        PtrAdd => check_pointer_add(c, operation, e),
        Fma => check_fma(c, operation, e),
        Store => check_store(c, operation, e),
        _ => {}
    }
    errors
}

/// What is wrong with the edges of a `br` or a `switch`, whose edges their operands count: an
/// unconditional `br` has one edge and no operand, a conditional one an i1 condition and two
/// edges; a `switch` has its selector and a case value of the same type for each edge past the
/// first, the default (Python's `check_generic_branch`).
pub fn generic_branch_errors(c: &Context, operation: OperationId, op: GenericOp) -> Vec<String> {
    let mut errors = Vec::new();
    if op != GenericOp::Br && op != GenericOp::Switch {
        return errors;
    }
    let shape = Shape::new(c, operation);
    let block = c.operation(operation).block.expect("a placed terminator");
    let edges = c.block(block).outgoing().len();
    let operands = shape.operands.len();
    if op == GenericOp::Br {
        if operands > 1 {
            errors.push(format!(
                "A branch takes at most one condition, got {operands}"
            ));
        } else if edges != operands + 1 {
            let kind = if operands > 0 {
                "A conditional branch needs 2 edges"
            } else {
                "An unconditional branch needs 1 edge"
            };
            errors.push(format!("{kind}, got {edges}"));
        } else if let Some(Some(condition)) = shape.operands.first()
            && *condition != LlvmType::Integer(1)
        {
            errors.push(format!("Expected an i1 condition, got {condition}"));
        }
        return errors;
    }
    if operands == 0 || edges != operands {
        errors.push(format!(
            "A switch needs a selector and one case per edge past the default: {operands} \
             operands for {edges} edges"
        ));
    } else if let Some(Some(selector)) = shape.operands.first()
        && shape.operands[1..]
            .iter()
            .any(|case| case.as_ref().is_some_and(|case| case != selector))
    {
        errors.push(format!(
            "Cases need the selector's type, got {}",
            shape
                .operands
                .iter()
                .map(|ty| name(ty.as_ref()))
                .collect::<Vec<_>>()
                .join(", ")
        ));
    }
    errors
}

/// What is wrong with passing `value` to the block argument `argument`, of a generic type, which
/// takes values of its logical type, and of its carrier once both have one (Python's
/// `check_edge_type`). An argument in a fixed register is an ABI boundary, where the value may
/// come extended as the convention asks (a `zeroext i1` return passed as i8), so it is not
/// compared.
pub fn edge_type_error(c: &Context, argument: ValueId, value: ValueId) -> Option<String> {
    let ty = &c.value(argument).ty;
    if matches!(ty, Type::Fixed(..)) {
        return None;
    }
    let expected = logical_type(ty)?;
    let passed_type = &c.value(value).ty;
    let passed = logical_type(passed_type)?;
    if passed != expected {
        return Some(format!(
            "Block argument of type {} is passed {}",
            name(Some(&expected)),
            name(Some(&passed))
        ));
    }
    if let (Type::Scalar { bits, .. }, Type::Scalar { bits: other, .. }) =
        (ty, passed_type.unconstrained())
        && bits != other
    {
        return Some(format!(
            "Block argument carried in i{bits} is passed one in i{other}"
        ));
    }
    if let Type::Scalar {
        extension: Some(extension),
        ..
    } = ty
        && narrow(c, value, extension.extent_bits).is_some()
        && !covers(c, value, extension.kind, extension.extent_bits)
    {
        return Some(format!(
            "Block argument {}-extended to {} bits is passed a value without that extension",
            extension.kind.text(),
            extension.extent_bits
        ));
    }
    None
}
