//! `half` and `bfloat` as their i16 bits in generic MIR, for a target without arithmetic of them,
//! as LLVM's SoftPromoteHalf type action does (Python's `isel/half_promotion.py`).
//!
//! A target that has no 16-bit floating-point registers holds these values as integers: loads and
//! stores move i16, `bitcast` to and from i16 goes away, and what computes with them converts to
//! `float` and back:
//!
//! ```text
//!     %h = load half, ptr %p                %b = load i16, ptr %p
//!     %f = fpext half %h to double     ->   %f = fpext float (to_float %b) to double
//!     %c = fcmp olt half %h, %g             %c = fcmp olt float (fpext %h), (fpext %g)
//! ```
//!
//! The conversions are the target's ([`HalfConversions`]): by default the integer arithmetic of
//! `isel/half_bits.rs`, `to_float()` and `from_float()`; an instruction or a runtime call where the
//! target has one, as x86's F16C or `__extendhfsf2`. `fptrunc` of a `float` rounds once; one of a
//! `double` would round twice through `float` and needs the target's own conversion
//! (`__truncdfhf2`). Lanes the target has no vector conversion for convert one by one. `fcmp`
//! compares the exact `float` values; `fadd`, `fsub`, `fmul`, `fdiv`, `frem` and the math intrinsics
//! of [`THROUGH_FLOAT`] compute in `float` and round back, `llvm.fma` in `double`, where the product
//! and the sum are exact. `fneg`, `llvm.fabs` and `llvm.copysign` change the sign bit, a `select`
//! chooses between bits, and lanes are extracted, inserted and shuffled as bits. Casts from and to
//! integers go through `float`. Arguments, returns and block arguments keep their type.
//! [`half_promotion_rules`] gives the rewrite rules.
use std::rc::Rc;

use super::generic_build::{
    ResultType, build_constant_of, build_fconst, build_iconst, build_poison, build_splat,
    build_values,
};
use super::generic_simplify::constant_definition;
use super::half_bits::{from_float, is_half_type, to_float};
use super::rewrite::builder::replace_pure;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use super::simplify::constant::Const;
use super::simplify::context::read_constant;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::generic::{Cast, Plain};
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};

/// A conversion of a `half` or `bfloat` value of the type, or of lanes of them, from or to `float`:
/// `(cx, block, ty, value)`.
pub type Conversion = fn(&mut RewriteContext<'_, ()>, BlockId, &LlvmType, ValueId) -> ValueId;
/// A conversion of lanes that the target may not have: none where it has no conversion of them.
pub type VectorConversion =
    fn(&mut RewriteContext<'_, ()>, BlockId, &LlvmType, ValueId) -> Option<ValueId>;

/// How the target converts: `to_float(cx, block, ty, bits)` gives the `float` of the i16 `bits` of
/// a `ty` (`half` or `bfloat`) value, `from_float(cx, block, ty, value)` the i16 bits nearest to a
/// `float`, `from_double(cx, block, ty, value)` those nearest to a `double`, rounded once, or none
/// where the target has no such conversion, and `vector_to_float(cx, block, ty, bits)` and
/// `vector_from_float(cx, block, ty, value)` the same for `<N x i16>` bits and `<N x float>` lanes,
/// or none where the target converts these lanes one by one.
#[derive(Clone, Copy)]
pub struct HalfConversions {
    pub to_float: Conversion,
    pub from_float: Conversion,
    pub from_double: Option<VectorConversion>,
    pub vector_to_float: VectorConversion,
    pub vector_from_float: VectorConversion,
}

fn no_vectors(
    _cx: &mut RewriteContext<'_, ()>,
    _block: BlockId,
    _ty: &LlvmType,
    _bits: ValueId,
) -> Option<ValueId> {
    None
}

impl Default for HalfConversions {
    fn default() -> Self {
        Self {
            to_float: to_float::<()>,
            from_float: from_float::<()>,
            from_double: None,
            vector_to_float: no_vectors,
            vector_from_float: no_vectors,
        }
    }
}

fn element(ty: &LlvmType) -> &LlvmType {
    match ty {
        LlvmType::Vector { element, .. } => element,
        other => other,
    }
}

fn bits_type(ty: &LlvmType) -> LlvmType {
    match ty {
        LlvmType::Vector {
            count, scalable, ..
        } => LlvmType::Vector {
            count: *count,
            scalable: *scalable,
            element: Box::new(LlvmType::Integer(16)),
        },
        _ => LlvmType::Integer(16),
    }
}

fn float_type(ty: &LlvmType) -> LlvmType {
    wide_type(ty, LlvmType::Float)
}

/// `ty` with `element` lanes.
fn wide_type(ty: &LlvmType, element: LlvmType) -> LlvmType {
    match ty {
        LlvmType::Vector {
            count, scalable, ..
        } => LlvmType::Vector {
            count: *count,
            scalable: *scalable,
            element: Box::new(element),
        },
        _ => element,
    }
}

fn is_half(ty: &LlvmType) -> bool {
    is_half_type(element(ty))
}

/// The i16 bits, or lanes of them, of a `half` or `bfloat` `value`: what a bitcast made it from
/// where that has the bits' width, poison for an undefined value, a scalar constant's encoding,
/// else a bitcast.
pub fn bits_of<X>(cx: &mut RewriteContext<'_, X>, block: BlockId, mut value: ValueId) -> ValueId {
    let ty = bits_type(&cx.value_type(value));
    if matchers::matches(cx.context, value, &[GenericOp::Bitcast]) {
        let source = matchers::input_value(cx.context, value, 0);
        if cx.value_type(source) == ty {
            return source;
        }
        value = source;
    }
    if matchers::is_undef_or_poison(cx.context, value) {
        return build_poison(cx.context, cx.function, &ty);
    }
    let encoding = super::float_bits::float_constant_bits(cx, value);
    if let Some(encoding) = encoding
        && ty == LlvmType::Integer(16)
    {
        let signed = if encoding >> 15 != 0 {
            encoding as i64 - (1 << 16)
        } else {
            encoding as i64
        };
        return build_iconst(cx.context, cx.function, LlvmType::Integer(16), signed);
    }
    cx.build_value(block, GenericOp::Bitcast, &ty, &[value], Cast::new())
}

fn from_bits<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &LlvmType,
    bits: ValueId,
) -> ValueId {
    cx.build_value(block, GenericOp::Bitcast, ty, &[bits], Cast::new())
}

/// Remove the pure operation of `value` once nothing reads it: a `half` value left behind must
/// not reach the target's type checks.
fn drop_unread<X>(cx: &mut RewriteContext<'_, X>, value: ValueId) {
    let Some(owner) = matchers::defining_op(cx.context, value) else {
        return;
    };
    let opcode = cx.context.opcode(owner);
    if (opcode == GenericOp::Bitcast.id() || opcode == GenericOp::ShuffleVector.id())
        && cx
            .context
            .operation(owner)
            .results()
            .iter()
            .all(|&result| cx.context.value(result).uses().is_empty())
    {
        cx.context.invalidate_operation(owner);
    }
}

fn operand(cx: &RewriteContext<'_, ()>, operation: OperationId, index: usize) -> ValueId {
    matchers::operand_value(
        cx.context,
        cx.context.operation(operation).operands()[index],
    )
}

fn promote_load(cx: &mut RewriteContext<'_, ()>, load: OperationId) -> bool {
    let ty = cx.value_type(cx.result(load));
    if !is_half(&ty) {
        return false;
    }
    let (pointer, state) = (operand(cx, load, 0), operand(cx, load, 1));
    let block = cx.block_of(load);
    let properties = matchers::generic(cx.context, load).clone();
    let results = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [bits_type(&ty).result_type(), Type::State],
        &[pointer, state],
        properties,
    );
    let value = from_bits(cx, block, &ty, results[0]);
    let old = cx.context.operation(load).results().to_vec();
    cx.context.replace_uses_with(old[0], Some(value));
    cx.context.replace_uses_with(old[1], Some(results[1]));
    cx.context.invalidate_operation(load);
    true
}

/// The i16 lanes, of type `ty`, of a vector constant with its lanes written out.
fn constant_bits(
    cx: &mut RewriteContext<'_, ()>,
    value: ValueId,
    ty: &LlvmType,
) -> Option<ValueId> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return None;
    }
    let constant = read_constant(cx.context, value)?;
    let Const::Vector { lanes, .. } = &*constant else {
        return None;
    };
    let lanes = lanes
        .iter()
        .map(|lane| match &**lane {
            Const::Fp { bits, .. } => Some(Const::int(
                LlvmType::Integer(16),
                i64::from(*bits as u16 as i16),
            )),
            _ if lane.is_undef_or_poison() => Some(lane.undef_like(LlvmType::Integer(16))),
            _ => None,
        })
        .collect::<Option<Vec<_>>>()?;
    let bits = Const::Vector {
        ty: ty.clone(),
        lanes,
    };
    let (op, properties) = constant_definition(&bits, cx.data.as_ref());
    let entry = cx.function.entry(cx.context).expect("an entry block");
    Some(build_constant_of(
        cx.context,
        entry,
        op,
        ty.result_type(),
        properties,
    ))
}

fn promote_store(cx: &mut RewriteContext<'_, ()>, store: OperationId) -> bool {
    let value = operand(cx, store, 0);
    let ty = cx.value_type(value);
    if !is_half(&ty) {
        return false;
    }
    let bits = match constant_bits(cx, value, &bits_type(&ty)) {
        Some(constant) => constant,
        None => {
            let block = cx.block_of(store);
            bits_of(cx, block, value)
        }
    };
    let slot = cx.context.operation(store).operands()[0];
    cx.context.set_operand(slot, Some(bits));
    true
}

/// `convert` of each lane of `source` into `result_type`'s lanes, or none where a lane does not
/// convert.
fn lanes(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    source: ValueId,
    result_type: &LlvmType,
    mut convert: impl FnMut(&mut RewriteContext<'_, ()>, BlockId, ValueId) -> Option<ValueId>,
) -> Option<ValueId> {
    let source_type = cx.value_type(source);
    let LlvmType::Vector { count, element, .. } = &source_type else {
        unreachable!("a vector");
    };
    let mut result = build_poison(cx.context, cx.function, result_type);
    for lane in 0..*count {
        let index = build_iconst(cx.context, cx.function, LlvmType::Integer(64), lane);
        let value = cx.build_value(
            block,
            GenericOp::ExtractElement,
            &**element,
            &[source, index],
            Plain,
        );
        let converted = convert(cx, block, value)?;
        result = cx.build_value(
            block,
            GenericOp::InsertElement,
            result_type,
            &[result, converted, index],
            Plain,
        );
    }
    Some(result)
}

fn promote_fpext(
    conversions: &HalfConversions,
    cx: &mut RewriteContext<'_, ()>,
    extend: OperationId,
) -> bool {
    let source = operand(cx, extend, 0);
    let ty = cx.value_type(source);
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(extend);
    let encoding = super::float_bits::float_constant_bits(cx, source);
    if let Some(encoding) = encoding
        && !matches!(ty, LlvmType::Vector { .. })
    {
        // A constant converts exactly here, as LLVM folds it.
        let target = cx.value_type(cx.result(extend));
        let format = |ty: &LlvmType| {
            super::simplify::floating::float_format(ty).expect("a floating-point format")
        };
        let (bits, _) = crate::llvm_text::floating::convert(encoding, format(&ty), format(&target));
        let llvm = target.to_llvm().expect("an LLVM type");
        let text = crate::llvm_print::format_value_literal(llvm.get(), bits)
            .expect("a floating-point literal");
        let value = build_fconst(cx.context, cx.function, &target, text);
        replace_pure(cx.context, extend, value);
        return true;
    }
    let bits = bits_of(cx, block, source);
    let lane_type = element(&ty).clone();
    let wide = float_type(&ty);
    let mut result = if matches!(ty, LlvmType::Vector { .. }) {
        match (conversions.vector_to_float)(cx, block, &ty, bits) {
            Some(result) => result,
            None => lanes(cx, block, bits, &wide, |cx, block, lane| {
                Some((conversions.to_float)(cx, block, &lane_type, lane))
            })
            .expect("a conversion of each lane"),
        }
    } else {
        (conversions.to_float)(cx, block, &ty, bits)
    };
    let target = cx.value_type(cx.result(extend));
    if target != wide {
        result = cx.build_value(block, GenericOp::Fpext, &target, &[result], Cast::new());
    }
    replace_pure(cx.context, extend, result);
    drop_unread(cx, source);
    true
}

/// `fptrunc` of `float` lanes or of `double` ones where the target rounds those once; through
/// `float` a `double` would round twice.
fn promote_fptrunc(
    conversions: &HalfConversions,
    cx: &mut RewriteContext<'_, ()>,
    truncate: OperationId,
) -> bool {
    let ty = cx.value_type(cx.result(truncate));
    if !is_half(&ty) {
        return false;
    }
    let source = operand(cx, truncate, 0);
    let block = cx.block_of(truncate);
    let lane_type = element(&ty).clone();
    let single = *element(&cx.value_type(source)) == LlvmType::Float;
    let scalar = |cx: &mut RewriteContext<'_, ()>, block: BlockId, value: ValueId| {
        if single {
            Some((conversions.from_float)(cx, block, &lane_type, value))
        } else {
            conversions.from_double?(cx, block, &lane_type, value)
        }
    };
    let bits = if matches!(ty, LlvmType::Vector { .. }) {
        let vector = if single {
            (conversions.vector_from_float)(cx, block, &ty, source)
        } else {
            None
        };
        match vector {
            Some(bits) => Some(bits),
            None => lanes(cx, block, source, &bits_type(&ty), scalar),
        }
    } else {
        scalar(cx, block, source)
    };
    let Some(bits) = bits else {
        return false;
    };
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, truncate, value);
    true
}

/// `fcmp` of the two values extended to `float`, which holds them exactly; the extensions become
/// conversions in their turn.
fn promote_fcmp(cx: &mut RewriteContext<'_, ()>, compare: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, compare);
    let (first, second) = (inputs[0], inputs[1]);
    let ty = cx.value_type(first);
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(compare);
    let wide = float_type(&ty);
    let first = cx.build_value(block, GenericOp::Fpext, &wide, &[first], Cast::new());
    let second = cx.build_value(block, GenericOp::Fpext, &wide, &[second], Cast::new());
    let result_type = cx.value_type(cx.result(compare));
    let properties = matchers::generic(cx.context, compare).clone();
    let value = cx.build_value(
        block,
        GenericOp::Fcmp,
        &result_type,
        &[first, second],
        properties,
    );
    replace_pure(cx.context, compare, value);
    true
}

/// A shuffle of `half` lanes moves their bits.
fn promote_shuffle(cx: &mut RewriteContext<'_, ()>, shuffle: OperationId) -> bool {
    let ty = cx.value_type(cx.result(shuffle));
    if !is_half(&ty) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, shuffle);
    let (first, second, indices) = (inputs[0], inputs[1], inputs[2]);
    let block = cx.block_of(shuffle);
    let first_bits = bits_of(cx, block, first);
    let second_bits = bits_of(cx, block, second);
    let properties = matchers::generic(cx.context, shuffle).clone();
    let bits = cx.build_value(
        block,
        GenericOp::ShuffleVector,
        bits_type(&ty),
        &[first_bits, second_bits, indices],
        properties,
    );
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, shuffle, value);
    drop_unread(cx, first);
    drop_unread(cx, second);
    true
}

/// A `half` lane is the i16 lane of the vector's bits.
fn promote_extract(cx: &mut RewriteContext<'_, ()>, extract: OperationId) -> bool {
    let ty = cx.value_type(cx.result(extract));
    if !is_half(&ty) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, extract);
    let (vector, index) = (inputs[0], inputs[1]);
    let block = cx.block_of(extract);
    let lanes = bits_of(cx, block, vector);
    let bits = cx.build_value(
        block,
        GenericOp::ExtractElement,
        LlvmType::Integer(16),
        &[lanes, index],
        Plain,
    );
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, extract, value);
    drop_unread(cx, vector);
    true
}

/// The bits of a `half` go into the i16 lane of the vector's bits.
fn promote_insert(cx: &mut RewriteContext<'_, ()>, insert: OperationId) -> bool {
    let ty = cx.value_type(cx.result(insert));
    if !is_half(&ty) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, insert);
    let (vector, lane, index) = (inputs[0], inputs[1], inputs[2]);
    let block = cx.block_of(insert);
    let lanes = bits_of(cx, block, vector);
    let lane_bits = bits_of(cx, block, lane);
    let bits = cx.build_value(
        block,
        GenericOp::InsertElement,
        bits_type(&ty),
        &[lanes, lane_bits, index],
        Plain,
    );
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, insert, value);
    drop_unread(cx, vector);
    drop_unread(cx, lane);
    true
}

/// `fptosi` and `fptoui` of the exact `float`.
fn promote_to_integer(cx: &mut RewriteContext<'_, ()>, cast: OperationId) -> bool {
    let source = matchers::data_inputs(cx.context, cast)[0];
    let ty = cx.value_type(source);
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(cast);
    let wide = cx.build_value(
        block,
        GenericOp::Fpext,
        float_type(&ty),
        &[source],
        Cast::new(),
    );
    let slot = cx.context.operation(cast).operands()[0];
    cx.context.set_operand(slot, Some(wide));
    true
}

/// `sitofp` and `uitofp` through `float`, as LLVM: exact for `half`, whose largest value a `float`
/// holds with all bits below it; a `bfloat` of an integer of more than 24 bits rounds twice.
fn promote_from_integer(cx: &mut RewriteContext<'_, ()>, cast: OperationId) -> bool {
    let ty = cx.value_type(cx.result(cast));
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(cast);
    let op = GenericOp::from_id(cx.context.opcode(cast)).expect("a generic operation");
    let inputs = matchers::data_inputs(cx.context, cast);
    let properties = matchers::generic(cx.context, cast).clone();
    let wide = cx.build_value(block, op, float_type(&ty), &inputs, properties);
    let value = cx.build_value(block, GenericOp::Fptrunc, &ty, &[wide], Cast::new());
    replace_pure(cx.context, cast, value);
    true
}

/// Intrinsics of one to three `half` values computed in `float` and rounded back, as LLVM promotes
/// them.
pub const THROUGH_FLOAT: [&str; 31] = [
    "acos",
    "asin",
    "atan",
    "atan2",
    "ceil",
    "cos",
    "cosh",
    "exp",
    "exp10",
    "exp2",
    "floor",
    "log",
    "log10",
    "log2",
    "maximum",
    "maximumnum",
    "maxnum",
    "minimum",
    "minimumnum",
    "minnum",
    "nearbyint",
    "pow",
    "rint",
    "round",
    "roundeven",
    "sin",
    "sinh",
    "sqrt",
    "tan",
    "tanh",
    "trunc",
];

/// The intrinsic `stem` of `arguments`, all of the type `ty`, which is its result's too, with the
/// arbitrary state the transfer gives such a call.
fn call(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    stem: &str,
    ty: &LlvmType,
    arguments: &[ValueId],
    flags: crate::mir::generic::Flags,
) -> ValueId {
    let arg = cx.value_type(arguments[0]);
    let signature = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: vec![arg.clone(); arguments.len()],
        variadic: false,
    };
    let lanes = match &arg {
        LlvmType::Vector { count, .. } => format!("v{count}"),
        _ => String::new(),
    };
    let format = match element(&arg) {
        LlvmType::Float => "f32",
        LlvmType::Double => "f64",
        other => unreachable!("a promotion to {other}"),
    };
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let operation = cx.build_external_call(
        block,
        &format!("{stem}.{lanes}{format}"),
        &signature,
        arguments,
        Some(state),
        Some(crate::isel::call_state::unordered_attributes()),
    );
    if let Some(props) = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(operation)
        && let crate::mir::GenericProps::BuiltinCall(record) = props.generic_mut()
    {
        record.flags = flags;
    }
    cx.result(operation)
}

/// The intrinsics of [`THROUGH_FLOAT`] in `float`. `llvm.fma` in `double`, whose one rounding back
/// needs the target's `from_double`; `llvm.fmuladd` as the two operations, which round one by one,
/// as llc.
fn promote_math(
    conversions: &HalfConversions,
    cx: &mut RewriteContext<'_, ()>,
    operation: OperationId,
) -> bool {
    let ty = cx.value_type(cx.result(operation));
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(operation);
    let name = cx.callee_name(operation).expect("an intrinsic");
    let intrinsic = name.split('.').nth(1).expect("an intrinsic's name");
    let arguments = cx.call_arguments(operation);
    if intrinsic == "fmuladd" {
        let product = cx.build_value(
            block,
            GenericOp::Fmul,
            &ty,
            &arguments[..2],
            crate::mir::generic::BinOp::new(),
        );
        let sum = cx.build_value(
            block,
            GenericOp::Fadd,
            &ty,
            &[product, arguments[2]],
            crate::mir::generic::BinOp::new(),
        );
        replace_pure(cx.context, operation, sum);
        return true;
    }
    let mut element = LlvmType::Float;
    if intrinsic == "fma" {
        if conversions.from_double.is_none() {
            return false;
        }
        element = LlvmType::Double;
    }
    let wide = wide_type(&ty, element);
    let extended: Vec<ValueId> = arguments
        .iter()
        .map(|&value| cx.build_value(block, GenericOp::Fpext, &wide, &[value], Cast::new()))
        .collect();
    let flags = if super::expand::FLOAT_MINMAX_OPERATIONS
        .iter()
        .any(|&(_, stem)| stem == intrinsic)
    {
        super::rewrite::matchers::call_view(cx.context, operation)
            .unwrap()
            .flags
    } else {
        crate::mir::generic::Flags(0)
    };
    let result = call(
        cx,
        block,
        &format!("llvm.{intrinsic}"),
        &wide,
        &extended,
        flags,
    );
    let value = cx.build_value(block, GenericOp::Fptrunc, &ty, &[result], Cast::new());
    replace_pure(cx.context, operation, value);
    true
}

/// `llvm.fabs` clears the sign bit, `llvm.copysign` takes the second argument's.
fn promote_sign(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(operation);
    let bits_type = bits_type(&ty);
    let arguments = cx.call_arguments(operation);
    let mut parts = Vec::new();
    for (&value, mask) in arguments.iter().zip([0x7fff, -0x8000]) {
        let bits = bits_of(cx, block, value);
        let mask = build_splat(cx.context, cx.function, &bits_type, mask);
        parts.push(cx.build_value(
            block,
            GenericOp::And,
            &bits_type,
            &[bits, mask],
            crate::mir::generic::BinOp::new(),
        ));
    }
    let mut bits = parts[0];
    if parts.len() == 2 {
        bits = cx.build_value(
            block,
            GenericOp::Or,
            &bits_type,
            &parts,
            crate::mir::generic::BinOp::new(),
        );
    }
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, operation, value);
    for &value in &arguments {
        drop_unread(cx, value);
    }
    true
}

/// `fadd`, `fsub`, `fmul` and `fdiv` in `float`, rounded back: `float` has more than twice the
/// precision plus two bits, so rounding twice gives the correctly rounded result, as LLVM
/// promotes them. The exact `frem` is a `half` itself.
fn promote_arithmetic(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(operation);
    let wide = float_type(&ty);
    let inputs = matchers::data_inputs(cx.context, operation);
    let first = cx.build_value(block, GenericOp::Fpext, &wide, &[inputs[0]], Cast::new());
    let second = cx.build_value(block, GenericOp::Fpext, &wide, &[inputs[1]], Cast::new());
    let opcode = cx.context.opcode(operation);
    let op = GenericOp::from_id(opcode).expect("a generic operation");
    let properties = matchers::generic(cx.context, operation).clone();
    let result = cx.build_value(block, op, &wide, &[first, second], properties);
    let value = cx.build_value(block, GenericOp::Fptrunc, &ty, &[result], Cast::new());
    replace_pure(cx.context, operation, value);
    true
}

/// `fneg` flips the sign bit.
fn promote_fneg(cx: &mut RewriteContext<'_, ()>, negate: OperationId) -> bool {
    let ty = cx.value_type(cx.result(negate));
    if !is_half(&ty) {
        return false;
    }
    let block = cx.block_of(negate);
    let source = matchers::data_inputs(cx.context, negate)[0];
    let bits_type = bits_type(&ty);
    let bits = bits_of(cx, block, source);
    let sign = build_splat(cx.context, cx.function, &bits_type, -0x8000);
    let flipped = cx.build_value(
        block,
        GenericOp::Xor,
        &bits_type,
        &[bits, sign],
        crate::mir::generic::BinOp::new(),
    );
    let value = from_bits(cx, block, &ty, flipped);
    replace_pure(cx.context, negate, value);
    drop_unread(cx, source);
    true
}

/// A select of `half` values chooses between their bits.
fn promote_select(cx: &mut RewriteContext<'_, ()>, select: OperationId) -> bool {
    let ty = cx.value_type(cx.result(select));
    if !is_half(&ty) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, select);
    let (condition, first, second) = (inputs[0], inputs[1], inputs[2]);
    let block = cx.block_of(select);
    let first_bits = bits_of(cx, block, first);
    let second_bits = bits_of(cx, block, second);
    let properties = matchers::generic(cx.context, select).clone();
    let bits = cx.build_value(
        block,
        GenericOp::Select,
        bits_type(&ty),
        &[condition, first_bits, second_bits],
        properties,
    );
    let value = from_bits(cx, block, &ty, bits);
    replace_pure(cx.context, select, value);
    drop_unread(cx, first);
    drop_unread(cx, second);
    true
}

/// `bitcast (bitcast x to half) to i16` is x, and so for lanes; one of a vector of another kind
/// becomes a bitcast of it, the `half` one left unread.
fn fold_bits(cx: &mut RewriteContext<'_, ()>, bitcast: OperationId) -> bool {
    let source = operand(cx, bitcast, 0);
    if !is_half(&cx.value_type(source))
        || !matchers::matches(cx.context, source, &[GenericOp::Bitcast])
    {
        return false;
    }
    let inner = matchers::input_value(cx.context, source, 0);
    if cx.value_type(inner) == cx.value_type(cx.result(bitcast)) {
        replace_pure(cx.context, bitcast, inner);
    } else {
        let slot = cx.context.operation(bitcast).operands()[0];
        cx.context.set_operand(slot, Some(inner));
    }
    let owner = matchers::defining_op(cx.context, source).expect("the bitcast");
    let first = cx.context.operation(owner).results()[0];
    if cx.context.value(first).uses().is_empty() {
        cx.context.invalidate_operation(owner);
    }
    true
}

/// Replace only a half or bfloat overload, keeping any integer suffix.
fn float_name(name: &str) -> String {
    name.split('.')
        .map(|part| {
            for suffix in ["bf16", "f16"] {
                if let Some(prefix) = part.strip_suffix(suffix)
                    && (prefix.is_empty()
                        || prefix.strip_prefix('v').is_some_and(|n| {
                            !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit())
                        }))
                {
                    return format!("{prefix}f32");
                }
            }
            part.to_owned()
        })
        .collect::<Vec<_>>()
        .join(".")
}

fn promote_scaling(cx: &mut RewriteContext<'_, ()>, op: OperationId) -> bool {
    let ty = cx.value_type(cx.result(op));
    if !is_half(&ty)
        || !matchers::call_view(cx.context, op)
            .unwrap()
            .bundles
            .is_empty()
    {
        return false;
    }
    let args = cx.call_arguments(op);
    let block = cx.block_of(op);
    let wide = float_type(&ty);
    let name = float_name(&cx.callee_name(op).unwrap());
    let extended = cx.build_value(block, GenericOp::Fpext, &wide, &[args[0]], Cast::new());
    let promoted =
        super::math_intrinsics::build_math_call(cx, block, &name, &wide, &[extended, args[1]]);
    let result = cx.build_value(block, GenericOp::Fptrunc, &ty, &[promoted], Cast::new());
    replace_pure(cx.context, op, result);
    true
}

fn promote_minmax_reduction(cx: &mut RewriteContext<'_, ()>, op: OperationId) -> bool {
    let ty = cx.value_type(cx.result(op));
    if !is_half_type(&ty) {
        return false;
    }
    let source = cx.call_arguments(op)[0];
    let block = cx.block_of(op);
    let wide = float_type(&cx.value_type(source));
    let extended = cx.build_value(block, GenericOp::Fpext, &wide, &[source], Cast::new());
    let name = cx.callee_name(op).unwrap();
    let promoted = call(
        cx,
        block,
        name.rsplit_once('.').unwrap().0,
        &LlvmType::Float,
        &[extended],
        super::rewrite::matchers::call_view(cx.context, op)
            .unwrap()
            .flags,
    );
    let result = cx.build_value(block, GenericOp::Fptrunc, &ty, &[promoted], Cast::new());
    replace_pure(cx.context, op, result);
    true
}

/// A conversion to an integer by an intrinsic, of the source extended to `float`, which is exact.
fn promote_integer_conversion_intrinsic(
    cx: &mut RewriteContext<'_, ()>,
    operation: OperationId,
) -> bool {
    let source = cx.call_arguments(operation)[0];
    let view = matchers::call_view(cx.context, operation).expect("a call");
    if !is_half(&cx.value_type(source)) || !view.bundles.is_empty() {
        return false;
    }
    let block = cx.block_of(operation);
    let float = float_type(&cx.value_type(source));
    let extended = cx.build_value(block, GenericOp::Fpext, &float, &[source], Cast::new());
    let name = float_name(&cx.callee_name(operation).expect("an intrinsic"));
    let signature = LlvmType::Function {
        result: Box::new(cx.value_type(cx.result(operation))),
        parameters: vec![float],
        variadic: false,
    };
    cx.declare_function(&name, &signature);
    let properties = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(operation);
    let Some(GenericProps::BuiltinCall(call)) = properties.map(|p| p.generic_mut()) else {
        panic!("an intrinsic's properties");
    };
    call.callee_name = name.into();
    call.callee_return_attributes = Vec::new();
    call.callee_argument_attributes = Vec::new();
    let slot = cx.context.operation(operation).operands()[0];
    cx.context.set_operand(slot, Some(extended));
    true
}

/// LLVM 21's half conversions read or return the i16 encoding.
fn upgrade_fp16_conversion(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let source = cx.call_arguments(operation)[0];
    let result_type = cx.value_type(cx.result(operation));
    let source_type = cx.value_type(source);
    let float = |ty: &LlvmType| matches!(ty, LlvmType::Float | LlvmType::Double);
    let i16 = LlvmType::Integer(16);
    let half = LlvmType::Half;
    let block = cx.block_of(operation);
    let name = cx.callee_name(operation).expect("an intrinsic");
    let result = if name.starts_with("llvm.convert.from.fp16.") {
        if source_type != i16 || !float(&result_type) {
            return false;
        }
        let bits = cx.build_value(block, GenericOp::Bitcast, &half, &[source], Cast::new());
        cx.build_value(block, GenericOp::Fpext, &result_type, &[bits], Cast::new())
    } else {
        if !float(&source_type) || result_type != i16 {
            return false;
        }
        let value = cx.build_value(block, GenericOp::Fptrunc, &half, &[source], Cast::new());
        cx.build_value(block, GenericOp::Bitcast, &i16, &[value], Cast::new())
    };
    replace_pure(cx.context, operation, result);
    true
}

/// The rules that hold `half` and `bfloat` as bits, converting with `conversions`.
pub fn half_promotion_rules(conversions: HalfConversions) -> Vec<RewriteRule<()>> {
    let conversions = Rc::new(conversions);
    let extend = conversions.clone();
    let truncate = conversions.clone();
    let math = conversions;
    let math_names: Vec<String> = THROUGH_FLOAT
        .iter()
        .chain(&["fma", "fmuladd"])
        .map(|name| format!("llvm.{name}."))
        .collect();
    let math_names: Vec<&str> = math_names.iter().map(String::as_str).collect();
    vec![
        RewriteRule::new("_upgrade_fp16_conversion", upgrade_fp16_conversion)
            .on_callee_prefixes(&["llvm.convert.from.fp16.", "llvm.convert.to.fp16."]),
        RewriteRule::new("promote_load", promote_load).on_operations(&[GenericOp::Load]),
        RewriteRule::new("promote_store", promote_store).on_operations(&[GenericOp::Store]),
        RewriteRule::new("_promote_fpext", move |cx, op| {
            promote_fpext(&extend, cx, op)
        })
        .on_operations(&[GenericOp::Fpext]),
        RewriteRule::new("_promote_fptrunc", move |cx, op| {
            promote_fptrunc(&truncate, cx, op)
        })
        .on_operations(&[GenericOp::Fptrunc]),
        RewriteRule::new("_promote_fcmp", promote_fcmp).on_operations(&[GenericOp::Fcmp]),
        RewriteRule::new("_promote_shuffle", promote_shuffle)
            .on_operations(&[GenericOp::ShuffleVector]),
        RewriteRule::new("_promote_arithmetic", promote_arithmetic).on_operations(&[
            GenericOp::Fadd,
            GenericOp::Fsub,
            GenericOp::Fmul,
            GenericOp::Fdiv,
            GenericOp::Frem,
        ]),
        RewriteRule::new("_promote_extract", promote_extract)
            .on_operations(&[GenericOp::ExtractElement]),
        RewriteRule::new("_promote_insert", promote_insert)
            .on_operations(&[GenericOp::InsertElement]),
        RewriteRule::new("_promote_to_integer", promote_to_integer)
            .on_operations(&[GenericOp::Fptosi, GenericOp::Fptoui]),
        RewriteRule::new("_promote_from_integer", promote_from_integer)
            .on_operations(&[GenericOp::Sitofp, GenericOp::Uitofp]),
        RewriteRule::new("_promote_math", move |cx, op| promote_math(&math, cx, op))
            .on_callee_prefixes(&math_names),
        RewriteRule::new("promote_scaling", promote_scaling)
            .on_callee_prefixes(&["llvm.ldexp.", "llvm.powi."]),
        RewriteRule::new("promote_minmax_reduction", promote_minmax_reduction).on_callee_prefixes(
            &[
                "llvm.vector.reduce.fmax.",
                "llvm.vector.reduce.fmin.",
                "llvm.vector.reduce.fmaximum.",
                "llvm.vector.reduce.fminimum.",
            ],
        ),
        RewriteRule::new("_promote_sign", promote_sign)
            .on_callee_prefixes(&["llvm.fabs.", "llvm.copysign."]),
        RewriteRule::new("_promote_fneg", promote_fneg).on_operations(&[GenericOp::Fneg]),
        RewriteRule::new("promote_select", promote_select).on_operations(&[GenericOp::Select]),
        RewriteRule::new("_fold_bits", fold_bits).on_operations(&[GenericOp::Bitcast]),
        RewriteRule::new(
            "promote_integer_conversion_intrinsic",
            promote_integer_conversion_intrinsic,
        )
        .on_callee_prefixes(&[
            "llvm.fptosi.sat.",
            "llvm.fptoui.sat.",
            "llvm.lrint.",
            "llvm.llrint.",
            "llvm.lround.",
            "llvm.llround.",
        ]),
    ]
}
