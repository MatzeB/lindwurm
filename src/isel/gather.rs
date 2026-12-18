//! Gathers a target keeps: `llvm.masked.gather` as `g.gather` (Python's `isel/gather.py`).
//!
//! [`form_gather`] replaces a call of `llvm.masked.gather` that the target's legality hook keeps
//! with the generic operation
//!
//! ```text
//!     %value, %state = g.gather [align=A, scale=S] %base, %index, %mask, %passthru, %state
//! ```
//!
//! which loads lane `i` from `base + sext(index[i]) * S` where the mask is set and takes the
//! pass-through operand's lane elsewhere, as LLVM's `MGATHER` node does. `%base` is a scalar
//! pointer, null for none, and `%index` a vector of i32 or i64 lanes.
//!
//! The pointer vector is taken apart through its chain of GEPs, as SelectionDAGBuilder's
//! `getUniformBase()` and CodeGenPrepare's splitting of GEPs do, but for any number of indices:
//!
//! - the scalar parts go into the base: the base pointer, scalar and splat indices, constant
//!   offsets;
//! - a single vector index with a stride of 1, 2, 4 or 8 becomes the index, its stride the scale;
//!   an index sign-extended from i32 lanes keeps those. Zero extensions with nonnegative sources
//!   and values proven to fit signed i32 also narrow;
//! - other vector indices are summed as byte offsets of i64 lanes, scale 1;
//! - pointers that are no GEP of a scalar base become the index as integers, with no base.
//!
//! Constant-expression vector GEPs are taken apart too: their scalar base and lane offsets are
//! materialized, so a table-row vector never needs a vector of absolute addresses.
use super::generic_analysis::known_bits::value_num_sign_bits as num_sign_bits;
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build_values};
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

const SCALES: [i128; 4] = [1, 2, 4, 8];

type R<T> = Result<T, String>;

/// The parts of a pointer vector: a scalar base, scalar and vector terms of index times byte
/// stride, and a constant offset.
#[derive(Default)]
struct Address {
    base: Option<ValueId>,
    scalars: Vec<(ValueId, i128)>,
    vectors: Vec<(ValueId, i128)>,
    constant: i128,
}

/// `value` as a signed integer of `bits` bits.
fn signed_index(value: i128, bits: u32) -> i128 {
    if bits >= 128 {
        return value;
    }
    let modulus = 1i128 << bits;
    let reduced = value.rem_euclid(modulus);
    if reduced >= modulus >> 1 {
        reduced - modulus
    } else {
        reduced
    }
}

/// The scalar every lane of `value` holds, where it is a splat of one:
/// `shufflevector (insertelement poison, %s, 0), poison, zeroinitializer`.
fn splat_scalar<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<ValueId> {
    if !matchers::matches(cx.context, value, &[GenericOp::ShuffleVector]) {
        return None;
    }
    let mask = matchers::vector_mask(cx.context, value)?;
    if mask.iter().any(|lane| !matches!(lane, Some(0) | None)) {
        return None;
    }
    let source = cx.input(value, 0);
    if !matchers::matches(cx.context, source, &[GenericOp::InsertElement]) {
        return None;
    }
    let position = cx.input(source, 2);
    if matchers::int_constant(cx.context, position).is_none_or(|c| *c != BigInt::from(0)) {
        return None;
    }
    Some(cx.input(source, 1))
}

/// The integer every lane of a constant vector holds.
pub(crate) fn splat_constant<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<i128> {
    if let Some(constant) = matchers::int_constant(cx.context, value) {
        return i128::try_from(constant).ok();
    }
    if !matchers::matches(cx.context, value, &[GenericOp::Constant])
        || matchers::is_zeroinitializer(cx.context, value)
    {
        return None;
    }
    let lanes = matchers::int_lanes(cx.context, value)?;
    let first = match lanes.first()? {
        matchers::IntLane::Value(v) => *v,
        _ => return None,
    };
    if !lanes.iter().all(|l| *l == matchers::IntLane::Value(first)) {
        return None;
    }
    // The text holds the signed value; read it back as one.
    let LlvmType::Vector { element, .. } = cx.value_type(value) else {
        return None;
    };
    let LlvmType::Integer(bits) = *element else {
        return None;
    };
    Some(signed_i128(first, bits))
}

fn signed_i128(value: u128, bits: u32) -> i128 {
    if bits >= 128 {
        return value as i128;
    }
    if value >> (bits - 1) & 1 == 1 {
        value as i128 - (1i128 << bits)
    } else {
        value as i128
    }
}

fn add_index<X>(
    cx: &RewriteContext<'_, X>,
    address: &mut Address,
    index: ValueId,
    stride: i128,
    bits: u32,
    mut vector: bool,
) {
    if let Some(constant) = splat_constant(cx, index) {
        let ty = cx.value_type(index);
        let element = match &ty {
            LlvmType::Vector { element, .. } => &**element,
            other => other,
        };
        let LlvmType::Integer(element_bits) = element else {
            return;
        };
        address.constant += signed_index(constant, *element_bits) * stride;
        return;
    }
    let mut index = index;
    if vector && let Some(scalar) = splat_scalar(cx, index) {
        index = scalar;
        vector = false;
    }
    let entry = (index, signed_index(stride, bits));
    if vector {
        address.vectors.push(entry)
    } else {
        address.scalars.push(entry)
    }
}

/// A constant vector GEP, `<4 x ptr> getelementptr (T, ptr @base, <4 x i64> <...>)`: its source
/// element type and operands, pointer first.
struct ConstGep {
    source: LlvmType,
    operands: Vec<Const>,
}

/// Split at the commas outside any brackets.
fn split_top_level(text: &str) -> Vec<&str> {
    let (mut parts, mut depth, mut start) = (Vec::new(), 0i32, 0);
    for (i, c) in text.char_indices() {
        match c {
            '(' | '[' | '{' | '<' => depth += 1,
            ')' | ']' | '}' | '>' => depth -= 1,
            ',' if depth == 0 => {
                parts.push(text[start..i].trim());
                start = i + 1;
            }
            _ => {}
        }
    }
    parts.push(text[start..].trim());
    parts
}

/// The type at the start of `text` and the rest.
fn split_type(text: &str) -> Option<(&str, &str)> {
    if text.starts_with('<') {
        let mut depth = 0;
        for (i, c) in text.char_indices() {
            match c {
                '<' => depth += 1,
                '>' => {
                    depth -= 1;
                    if depth == 0 {
                        return Some((&text[..=i], text[i + 1..].trim()));
                    }
                }
                _ => {}
            }
        }
        return None;
    }
    let (ty, rest) = text.split_once(' ')?;
    Some((ty, rest.trim()))
}

fn constant_gep<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<ConstGep> {
    let op = matchers::defining_op(cx.context, value)?;
    if cx.context.opcode(op) != GenericOp::Constant.id() {
        return None;
    }
    let GenericProps::LlvmSource(source) = matchers::generic(cx.context, op) else {
        return None;
    };
    let crate::mir::DataValue::String(text) = source.attributes.get("constant")? else {
        return None;
    };
    let (_, rest) = split_type(text.to_str()?)?;

    let rest = rest.strip_prefix("getelementptr")?.trim();
    let open = rest.find('(')?;
    let inner = rest[open + 1..].strip_suffix(')')?;
    let parts = split_top_level(inner);
    let source = LlvmType::parse(parts.first()?)?;
    let mut operands = Vec::new();
    for part in &parts[1..] {
        let (ty_text, value_text) = split_type(part)?;
        let ty = LlvmType::parse(ty_text)?;
        operands.push(match (&ty, value_text) {
            (LlvmType::Pointer { .. }, "null") => Const::Null(ty.clone()),
            (LlvmType::Pointer { .. }, name) if name.starts_with('@') => {
                Const::Global(ty.clone(), name[1..].trim_matches('"').to_string())
            }
            (LlvmType::Integer(_), number) => Const::Int(ty.clone(), number.parse().ok()?),
            (LlvmType::Vector { .. }, text) => Const::Text(ty.clone(), text.to_string()),
            // A constant expression, such as a scalar `getelementptr` of a global.
            (LlvmType::Pointer { .. }, text) => Const::Text(ty.clone(), text.to_string()),
            _ => return None,
        });
    }
    Some(ConstGep { source, operands })
}

/// Add a GEP's indices; return its pointer. A constant GEP's operands become constants first.
fn add_gep<X>(
    cx: &mut RewriteContext<'_, X>,
    address: &mut Address,
    gep: Result<OperationId, ConstGep>,
    bits: u32,
) -> R<ValueId> {
    let (inputs, mut current) = match gep {
        Ok(gep) => {
            let GenericProps::Gep(properties) = matchers::generic(cx.context, gep) else {
                return Err("a GEP".into());
            };
            let crate::mir::Type::Llvm(text) = &properties.source_element_type else {
                return Err("a GEP source type".into());
            };
            (
                matchers::data_inputs(cx.context, gep),
                LlvmType::from_mir_text(text),
            )
        }
        Err(constant) => {
            let inputs = constant
                .operands
                .into_iter()
                .map(|operand| {
                    crate::isel::generic_build::build_constant(cx.context, cx.function, &operand)
                })
                .collect();
            (inputs, constant.source)
        }
    };
    let (pointer, indices) = (inputs[0], &inputs[1..]);
    let layout = &cx.layout;
    let size_of = |ty: &LlvmType, store: bool| -> R<i128> {
        let llvm = ty.to_llvm().ok_or("a type with a size")?;
        let size = if store {
            layout.store_size(&llvm.types, llvm.get())
        } else {
            layout.alloc_size(&llvm.types, llvm.get())
        };
        size.map(i128::from).map_err(|e| format!("{e:?}"))
    };
    for (position, &index) in indices.iter().enumerate() {
        let vector = matches!(cx.value_type(index), LlvmType::Vector { .. });
        let stride;
        if position > 0 {
            current.resolve_named_in_layout(layout);
        }
        if position == 0 {
            stride = size_of(&current, false)?;
        } else if let LlvmType::Struct { fields, .. } = &current {
            let field = splat_constant(cx, index).ok_or("a constant field index")? as usize;
            let llvm = current.to_llvm().ok_or("a struct type")?;
            let offsets = layout
                .struct_layout(&llvm.types, llvm.get())
                .map_err(|e| format!("{e:?}"))?
                .field_offsets;
            address.constant += i128::from(offsets[field]);
            let next = fields[field].clone();
            current = next;
            continue;
        } else if let LlvmType::Array { element, .. } = &current {
            let element = (**element).clone();
            stride = size_of(&element, false)?;
            current = element;
        } else if let LlvmType::Vector { element, .. } = &current {
            let element = (**element).clone();
            stride = size_of(&element, true)?;
            current = element;
        } else {
            return Err("GEP index descends into a non-aggregate type".into());
        }
        if stride != 0 {
            add_index(cx, address, index, stride, bits, vector);
        }
    }
    Ok(pointer)
}

fn decompose<X>(cx: &mut RewriteContext<'_, X>, pointers: ValueId, bits: u32) -> R<Address> {
    let mut address = Address::default();
    let mut value = pointers;
    loop {
        if !matches!(cx.value_type(value), LlvmType::Vector { .. }) {
            address.base = Some(value);
            return Ok(address);
        }
        if let Some(scalar) = splat_scalar(cx, value) {
            address.base = Some(scalar);
            return Ok(address);
        }
        if matchers::matches(cx.context, value, &[GenericOp::Gep]) {
            let gep = matchers::defining_op(cx.context, value).expect("an operation");
            value = add_gep(cx, &mut address, Ok(gep), bits)?;
            continue;
        }
        if let Some(constant) = constant_gep(cx, value) {
            value = add_gep(cx, &mut address, Err(constant), bits)?;
            continue;
        }
        // Pointers of their own: their integer values are one more term.
        address.vectors.push((value, 1));
        return Ok(address);
    }
}

struct Emitter {
    call: OperationId,
}

fn vector_of(ty: &LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(ty.clone()),
    }
}

fn splat_text(ty: &LlvmType, value: i128, count: u64) -> String {
    let lanes: Vec<String> = (0..count).map(|_| format!("{ty} {value}")).collect();
    format!("<{}>", lanes.join(", "))
}

/// `value`'s integer lanes, or scalar, sign-extended or truncated to `bits`; pointers as
/// integers.
fn extended<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    value: ValueId,
    bits: u32,
) -> R<ValueId> {
    let ty = cx.value_type(value);
    let (lanes, element) = match &ty {
        LlvmType::Vector { count, element, .. } => (Some(*count), (**element).clone()),
        other => (None, other.clone()),
    };
    let mut target = LlvmType::Integer(bits);
    if let Some(count) = lanes {
        target = vector_of(&target, count);
    }
    match element {
        LlvmType::Pointer { .. } => Ok(cx.build_value(
            cx.block_of(emitter.call),
            GenericOp::Ptrtoint,
            &target,
            &[value],
            crate::mir::generic::Cast::new(),
        )),
        LlvmType::Integer(width) => {
            if width == bits {
                return Ok(value);
            }
            let op = if width < bits {
                GenericOp::Sext
            } else {
                GenericOp::Trunc
            };
            Ok(cx.build_value(
                cx.block_of(emitter.call),
                op,
                &target,
                &[value],
                crate::mir::generic::generic_properties(op, Fields::new())
                    .expect("a well-formed record"),
            ))
        }
        _ => Err("an integer or pointer".into()),
    }
}

fn scaled<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    value: ValueId,
    stride: i128,
    bits: u32,
) -> R<ValueId> {
    if stride == 1 {
        return Ok(value);
    }
    let ty = cx.value_type(value);
    let element = LlvmType::Integer(bits);
    let factor = match &ty {
        LlvmType::Vector { count, .. } => {
            Const::Text(ty.clone(), splat_text(&element, stride, *count))
        }
        _ => Const::Int(element, BigInt::from(stride)),
    };
    let factor = crate::isel::generic_build::build_constant(cx.context, cx.function, &factor);
    Ok(cx.build_value(
        cx.block_of(emitter.call),
        GenericOp::Mul,
        &ty,
        &[value, factor],
        crate::mir::generic::BinOp::new(),
    ))
}

/// The scalar base: pointer, scalar terms and the constant offset.
fn base_of<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    address: &Address,
    bits: u32,
) -> R<ValueId> {
    let mut base = match address.base {
        Some(base) => base,
        None => crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Null(LlvmType::Pointer { address_space: 0 }),
        ),
    };
    let ty = cx.value_type(base);
    for &(value, stride) in &address.scalars {
        let wide = extended(cx, emitter, value, bits)?;
        let offset = scaled(cx, emitter, wide, stride, bits)?;
        base = cx.build_value(
            cx.block_of(emitter.call),
            GenericOp::PtrAdd,
            &ty,
            &[base, offset],
            crate::mir::generic::Plain,
        );
    }
    if address.constant != 0 {
        let offset = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Int(
                LlvmType::Integer(bits),
                BigInt::from(signed_index(address.constant, bits)),
            ),
        );
        base = cx.build_value(
            cx.block_of(emitter.call),
            GenericOp::PtrAdd,
            &ty,
            &[base, offset],
            crate::mir::generic::Plain,
        );
    }
    Ok(base)
}

/// Subtract zero-extended narrow lanes in i32, where the difference fits a signed gather index.
/// Two unsigned values of at most 31 bits differ by at most 2**31 - 1, including negative
/// differences.
fn narrow_difference<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    value: ValueId,
) -> R<Option<ValueId>> {
    if !matchers::matches(cx.context, value, &[GenericOp::Sub]) {
        return Ok(None);
    }
    let op = matchers::defining_op(cx.context, value).expect("an operation");
    let mut sources = Vec::new();
    for operand in matchers::data_inputs(cx.context, op) {
        if !matchers::matches(cx.context, operand, &[GenericOp::Zext]) {
            return Ok(None);
        }
        let source = cx.input(operand, 0);
        match cx.value_type(source) {
            LlvmType::Vector { element, .. } if matches!(*element, LlvmType::Integer(bits) if bits < 32) =>
                {}
            _ => return Ok(None),
        }
        sources.push(source);
    }
    let LlvmType::Vector { count, .. } = cx.value_type(value) else {
        return Ok(None);
    };
    let narrow = vector_of(&LlvmType::Integer(32), count);
    let mut inputs = Vec::new();
    for source in sources {
        inputs.push(cx.build_value(
            cx.block_of(emitter.call),
            GenericOp::Zext,
            &narrow,
            &[source],
            crate::mir::generic::Cast::new(),
        ));
    }
    Ok(Some(cx.build_value(
        cx.block_of(emitter.call),
        GenericOp::Sub,
        &narrow,
        &inputs,
        crate::mir::generic::BinOp::new(),
    )))
}

/// The index vector and its scale.
fn index_of<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    address: &Address,
    lanes: u64,
    bits: u32,
    narrow_arithmetic: bool,
) -> R<(ValueId, i128)> {
    if address.vectors.len() == 1 && SCALES.contains(&address.vectors[0].1) {
        let (value, stride) = address.vectors[0];
        let LlvmType::Vector { element, .. } = cx.value_type(value) else {
            return Err("a vector".into());
        };
        if matchers::matches(cx.context, value, &[GenericOp::Sext]) {
            let source = cx.input(value, 0);
            if let LlvmType::Vector {
                element: source_element,
                ..
            } = cx.value_type(source)
                && *source_element == LlvmType::Integer(32)
            {
                return Ok((source, stride));
            }
        }
        if let LlvmType::Integer(width) = *element
            && width > 32
        {
            if let Some(narrowed) = narrow_difference(cx, emitter, value)? {
                return Ok((narrowed, stride));
            }
            let function = cx.function;
            let fits = num_sign_bits(cx.context, Some(function), value, 0) > width - 32;
            if matchers::matches(cx.context, value, &[GenericOp::Zext]) {
                let source = cx.input(value, 0);
                if let LlvmType::Vector {
                    element: source_element,
                    ..
                } = cx.value_type(source)
                    && *source_element == LlvmType::Integer(32)
                {
                    let op = matchers::defining_op(cx.context, value).expect("an operation");
                    let nneg = matches!(
                        matchers::generic(cx.context, op),
                        GenericProps::Cast(c) if c.flags.0 & 16 != 0
                    );
                    if fits || nneg {
                        // A negative source is poison: sext and zext agree on every defined
                        // lane. Unrestricted unsigned i32 does not fit the gather's signed
                        // dword index.
                        return Ok((source, stride));
                    }
                }
            }
            if fits {
                if narrow_arithmetic {
                    return Ok((narrow_index_arithmetic(cx, emitter, value)?, stride));
                }
                return Ok((extended(cx, emitter, value, 32)?, stride));
            }
        }
        if let LlvmType::Integer(width) = *element
            && width <= 32
        {
            return Ok((extended(cx, emitter, value, 32)?, stride));
        }
        return Ok((extended(cx, emitter, value, bits)?, stride));
    }
    let mut index: Option<ValueId> = None;
    for &(value, stride) in &address.vectors {
        let wide = extended(cx, emitter, value, bits)?;
        let term = scaled(cx, emitter, wide, stride, bits)?;
        index = Some(match index {
            None => term,
            Some(previous) => {
                let ty = cx.value_type(term);
                cx.build_value(
                    cx.block_of(emitter.call),
                    GenericOp::Add,
                    &ty,
                    &[previous, term],
                    crate::mir::generic::BinOp::new(),
                )
            }
        });
    }
    let index = match index {
        Some(index) => index,
        None => {
            let i32_type = LlvmType::Integer(32);
            let zero = Const::Text(vector_of(&i32_type, lanes), splat_text(&i32_type, 0, lanes));
            crate::isel::generic_build::build_constant(cx.context, cx.function, &zero)
        }
    };
    Ok((index, 1))
}

/// Do low-bit arithmetic in the dword gather index before it is split.
///
/// The final qword index is already known to fit a signed dword. Pull its truncation through a
/// one-use chain with constants; the wider recurrence may have other users, but its low dwords
/// can feed every unrolled step.
fn narrow_index_arithmetic<X>(
    cx: &mut RewriteContext<'_, X>,
    emitter: &Emitter,
    value: ValueId,
) -> R<ValueId> {
    let LlvmType::Vector { count, .. } = cx.value_type(value) else {
        return Err("a vector".into());
    };
    // Python's `ConstantVector`: the lanes written out.
    let lane_constant = |cx: &RewriteContext<'_, X>, value: ValueId| {
        matchers::vector_constant_lane(cx.context, value, 0).is_some()
    };
    let mut value = value;
    let mut steps: Vec<(GenericOp, ValueId)> = Vec::new();
    while cx.context.value(value).uses().len() == 1
        && matchers::matches(cx.context, value, &[GenericOp::Add, GenericOp::And])
    {
        let operation = matchers::defining_op(cx.context, value).expect("an operation");
        let inputs = matchers::data_inputs(cx.context, operation);
        let (mut left, mut right) = (inputs[0], inputs[1]);
        if lane_constant(cx, left) {
            (left, right) = (right, left);
        }
        if !lane_constant(cx, right) {
            break;
        }
        let op = GenericOp::from_id(cx.context.opcode(operation)).expect("a generic operation");
        steps.push((op, right));
        value = left;
    }
    let mut narrowed = extended(cx, emitter, value, 32)?;
    let dwords = vector_of(&LlvmType::Integer(32), count);
    for (op, constant) in steps.into_iter().rev() {
        let constant = extended(cx, emitter, constant, 32)?;
        narrowed = cx.build_value(
            cx.block_of(emitter.call),
            op,
            &dwords,
            &[narrowed, constant],
            crate::mir::generic::BinOp::new(),
        );
    }
    Ok(narrowed)
}

/// Remove the pure vector arithmetic a gather's pointers leave unread.
fn remove_unread<X>(cx: &mut RewriteContext<'_, X>, value: ValueId) {
    use GenericOp::*;
    let mut pending = vec![value];
    while let Some(value) = pending.pop() {
        let ValueProducer::Operation(operation) = cx.context.value(value).owner else {
            continue;
        };
        if !cx.context.is_live(operation)
            || !cx.context.value(value).uses().is_empty()
            || ![
                Gep,
                Add,
                And,
                Sub,
                Mul,
                Shl,
                Sext,
                Zext,
                ShuffleVector,
                InsertElement,
            ]
            .iter()
            .any(|o| o.id() == cx.context.opcode(operation))
            || cx
                .context
                .operation(operation)
                .results()
                .iter()
                .any(|&r| !cx.context.value(r).uses().is_empty())
        {
            continue;
        }
        let inputs = matchers::data_inputs(cx.context, operation);
        cx.context.invalidate_operation(operation);
        pending.extend(inputs);
    }
}

/// Replace the gather `call`, whose parts masked memory gives, with `g.gather`.
pub fn form_gather<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    pointers: ValueId,
    align: i64,
    mask: ValueId,
    passthru: ValueId,
    ty: &LlvmType,
) -> R<()> {
    let LlvmType::Vector {
        element: pointer_element,
        ..
    } = cx.value_type(pointers)
    else {
        return Err("a pointer vector".into());
    };
    let LlvmType::Pointer { address_space } = *pointer_element else {
        return Err("pointer lanes".into());
    };
    let bits = cx
        .layout
        .index_size_bits(address_space)
        .map_err(|e| format!("{e:?}"))? as u32;
    let emitter = Emitter { call };
    let address = decompose(cx, pointers, bits)?;
    let base = base_of(cx, &emitter, &address, bits)?;
    let LlvmType::Vector { count, .. } = ty else {
        return Err("a vector type".into());
    };
    let (index, scale) = index_of(cx, &emitter, &address, *count, bits, true)?;
    let state = input_state(cx.context, call);
    let block = cx.block_of(call);
    let results = build_values(
        cx.context,
        block,
        GenericOp::Gather,
        [ty.result_type(), crate::mir::Type::State],
        &[base, index, mask, passthru, state],
        crate::mir::generic::Gather {
            align,
            ..crate::mir::generic::Gather::new(scale as i64)
        },
    );
    let old = cx.result(call);
    cx.context.replace_uses_with(old, Some(results[0]));
    let old_state = state_result(cx.context, call);
    cx.context.replace_uses_with(old_state, Some(results[1]));
    cx.context.invalidate_operation(call);
    remove_unread(cx, pointers);
    Ok(())
}

/// Decompose a constant-mask scatter like a gather, with qword indices: the stores of the lanes
/// `active` names, as `g.scatter` with the mask's bits from lane 0.
pub fn form_scatter<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    pointers: ValueId,
    align: i64,
    active: &[bool],
    stored: ValueId,
) -> R<()> {
    let emitter = Emitter { call };
    let address = decompose(cx, pointers, 64)?;
    let base = base_of(cx, &emitter, &address, 64)?;
    let (mut index, scale) = index_of(cx, &emitter, &address, active.len() as u64, 64, false)?;
    let LlvmType::Vector { element, .. } = cx.value_type(index) else {
        return Err("a vector of indices".into());
    };
    if *element != LlvmType::Integer(64) {
        index = extended(cx, &emitter, index, 64)?;
    }
    let mask = active
        .iter()
        .enumerate()
        .filter(|&(_, &bit)| bit)
        .fold(0i64, |mask, (lane, _)| mask | (1 << lane));
    let state = input_state(cx.context, call);
    let block = cx.block_of(call);
    let results = build_values(
        cx.context,
        block,
        GenericOp::Scatter,
        [crate::mir::Type::State],
        &[base, index, stored, state],
        crate::mir::generic::Scatter {
            align,
            mask,
            ..crate::mir::generic::Scatter::new(scale as i64)
        },
    );
    let old_state = state_result(cx.context, call);
    cx.context.replace_uses_with(old_state, Some(results[0]));
    cx.context.invalidate_operation(call);
    remove_unread(cx, pointers);
    Ok(())
}
