//! Expand generic MIR before ABI planning and scalar legalization (Python's
//! `x86/isel/lower_generic.py`).
//!
//! Target choices (FMA availability and runtime calls) live here. `lower_x86_mir` runs the
//! lowering rules and the generic rewrites in one registry and one fixpoint
//! (`rewrite_generic_mir` with x86's limits), the lowering rules first where both have rules for
//! a key.
//!
//! Ported so far: the generic GEP and pointer-addition rules.
use super::features::{FeatureFMA, FeaturePOPCNT, FeatureSSE41};
use super::policy::X86Policy;
use crate::ir::{OperationId, ValueId};
use crate::isel::calls::build_call_properties;
use crate::isel::constant_expr::{operand_const, parse_constant_expr};
use crate::isel::expand::{
    expand_abs_difference, expand_byte_funnel_shift, expand_deposit_extract, expand_fmuladd,
    expand_integer_intrinsic, expand_is_fpclass, expand_minmax, expand_odd_bitreverse,
    expand_three_way_compare,
};
use crate::isel::generic_build::{ResultType, build, build_values};
use crate::isel::generic_build::{build_constant, build_iconst, build_poison, build_undef};
use crate::isel::generic_rewrite::{
    GenericExtra, GenericRewritePolicy, generic_rewrite_context, rewrite_generic_mir, rule_abs,
    rule_bswap, rule_combine_constant_adds, rule_combine_repeated_adds, rule_distribute_multiply,
    rule_double_fmul, rule_extend_through_add, rule_fold_constant_cast, rule_fold_constant_select,
    rule_fold_extension_chain, rule_fold_masked_extension, rule_fold_negation, rule_freeze,
    rule_gep, rule_icmp_merge_bit_tests, rule_mask_odd_truncation, rule_mul_cheap_factor_split,
    rule_narrow_demanded_multiply, rule_narrow_extended_comparison, rule_narrow_loaded_bits,
    rule_narrow_ptradd, rule_narrow_shifted_load, rule_peel_ptradd_offset, rule_relative_load,
    rule_shift_free_width_mask, rule_shift_scaled_field_mask, rule_sign_extend_in_register,
};
use crate::isel::generic_rewrite::{GepIndex, decompose_indices};
use crate::isel::lower_memops::memory_intrinsic;
use crate::isel::rewrite::builder::{self, Const, replace_call, replace_pure};
use crate::isel::rewrite::{RewriteContext, Rewrites, apply_rewrites, module_layout, rewrites_of};
use crate::isel::rewrite::{RewriteRule, matchers};
use crate::mir::DataValue;
use crate::mir::generic::Fields;
use crate::mir::generic::{
    BinOp, Cast, Compare, FMA, GenericProps, Indices, Load, Plain, Predicate, Select,
};
use crate::mir::x86_ops::X86Op;
use crate::mir::{GenericOp, LlvmType, Module};
use num_bigint::BigInt;

/// `llvm.memcpy`, `llvm.memmove` and `llvm.memset` as calls of the C library's functions.
fn lower_memory_call(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    if crate::isel::lower_memops::is_volatile_memcpy(cx.context, operation, 64)
        .expect("a memory intrinsic")
    {
        return false;
    }
    // Nonvolatile address-space-zero routines with lengths of at most 64 bits.
    let Some(routine) = memory_intrinsic(cx, operation, 64, false).expect("a memory intrinsic")
    else {
        panic!(
            "Unsupported memory intrinsic {}",
            cx.callee_name(operation).unwrap_or_default()
        );
    };
    let arguments = cx.call_arguments(operation);
    let LlvmType::Integer(length_bits) = cx.value_type(arguments[2]) else {
        panic!("an integer length");
    };
    let pointer = LlvmType::Pointer { address_space: 0 };
    let (size_type, int_type) = (LlvmType::Integer(64), LlvmType::Integer(32));
    let (destination, mut source, mut length) = (arguments[0], arguments[1], arguments[2]);
    let block = cx.block_of(operation);
    if routine == "memset" {
        source = cx.build_value(block, GenericOp::Zext, &int_type, &[source], Cast::new());
    }
    if length_bits < 64 {
        length = cx.build_value(block, GenericOp::Zext, &size_type, &[length], Cast::new());
    }
    let function_type = LlvmType::Function {
        result: Box::new(pointer.clone()),
        parameters: vec![pointer.clone(), cx.value_type(source), size_type],
        variadic: false,
    };
    cx.declare_function(routine, &function_type);
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(pointer.clone(), routine.to_string()),
    );
    // An explicit `notail` stays: the libc call must not become a tail jump either.
    let notail = matchers::call_view(cx.context, operation)
        .is_some_and(|view| view.tail_kind == crate::mir::generic::TailCallKind::Notail);
    let tail_kind = if notail {
        crate::mir::generic::TailCallKind::Notail
    } else {
        crate::mir::generic::TailCallKind::None
    };
    let properties = build_call_properties(
        GenericOp::Call,
        Fields::new()
            .function_type(&function_type)
            .num_arguments(3)
            .tail_kind(tail_kind)
            .runtime_call(true),
        None,
    )
    .expect("a call");
    let block = cx.block_of(operation);
    let call = cx
        .build_call(
            block,
            &pointer,
            &[callee, destination, source, length],
            properties,
        )
        .expect("a call");
    replace_call(cx.context, operation, call);
    true
}

fn rule_lower_memory_call() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_MEMORY_CALL", lower_memory_call).on_callee_prefixes(&[
        "llvm.memcpy.",
        "llvm.memmove.",
        "llvm.memset.",
    ])
}

/// The text of the constant a `g.constant` holds.
fn constant_text(context: &crate::mir::Context, value: crate::ir::ValueId) -> Option<String> {
    let op = matchers::defining_op(context, value)?;
    let GenericProps::LlvmSource(source) = matchers::generic(context, op) else {
        return None;
    };
    match source.attributes.get("constant")? {
        DataValue::String(text) => Some(text.to_text()),
        _ => None,
    }
}

/// The lanes of a vector constant written `<type> <lane type value, ...>`.
fn vector_lanes(ty: &LlvmType, count: usize, element: &LlvmType, text: &str) -> Option<Vec<Const>> {
    let value = text.strip_prefix(&ty.mir_text())?.trim();
    let inner = value.strip_prefix('<')?.strip_suffix('>')?;
    let (mut parts, mut depth, mut start) = (Vec::new(), 0i32, 0);
    for (i, c) in inner.char_indices() {
        match c {
            '{' | '[' | '<' | '(' => depth += 1,
            '}' | ']' | '>' | ')' => depth -= 1,
            ',' if depth == 0 => {
                parts.push(&inner[start..i]);
                start = i + 1;
            }
            _ => {}
        }
    }
    parts.push(&inner[start..]);
    if parts.len() != count {
        return None;
    }
    parts
        .iter()
        .map(|part| {
            operand_const(
                element,
                part.trim().strip_prefix(&element.mir_text())?.trim(),
            )
        })
        .collect()
}

/// The lanes of a `getelementptr` of vectors: the scalar `getelementptr` of each lane's operands,
/// a scalar operand serving all lanes.
pub fn gep_lanes(count: usize, element: &LlvmType, text: &str) -> Option<Vec<Const>> {
    let expr = parse_constant_expr(text).filter(|e| e.opcode == "getelementptr")?;
    let source = expr.source_type.as_ref()?;
    let mut lanes = Vec::new();
    for lane in 0..count {
        let mut operands = Vec::new();
        for (operand_type, value) in &expr.operands {
            match operand_type {
                LlvmType::Vector { element: inner, .. } if value.starts_with("getelementptr") => {
                    // A vector GEP as operand: the lane of its lanes.
                    let nested = gep_lanes(
                        count,
                        inner,
                        &format!("{} {value}", operand_type.mir_text()),
                    )?;
                    let Const::Text(_, text) = nested.get(lane)? else {
                        return None;
                    };
                    operands.push(format!("{} {text}", inner.mir_text()));
                }
                LlvmType::Vector { element: inner, .. } if value == "zeroinitializer" => {
                    operands.push(format!(
                        "{} {}",
                        inner.mir_text(),
                        if matches!(**inner, LlvmType::Pointer { .. }) {
                            "null"
                        } else {
                            "0"
                        }
                    ));
                }
                LlvmType::Vector { element: inner, .. } => {
                    let items = value.strip_prefix('<')?.strip_suffix('>')?;
                    let item = crate::isel::constant_expr::split_top_level(items)
                        .get(lane)?
                        .trim()
                        .to_string();
                    let item = item.strip_prefix(&inner.mir_text())?.trim().to_string();
                    operands.push(format!("{} {item}", inner.mir_text()));
                }
                other => operands.push(format!("{} {value}", other.mir_text())),
            }
        }
        let flags = if expr.flags.is_empty() {
            String::new()
        } else {
            format!("{} ", expr.flags.join(" "))
        };
        lanes.push(Const::Text(
            element.clone(),
            format!(
                "getelementptr {flags}({}, {})",
                source.mir_text(),
                operands.join(", ")
            ),
        ));
    }
    Some(lanes)
}

/// The members of a struct constant, `zeroinitializer` or `{ type value, ... }`.
/// Python's `_zero`: the zero of a member type.
fn zero_member(t: &LlvmType) -> Const {
    match t {
        LlvmType::Integer(_) => Const::Int(t.clone(), BigInt::from(0)),
        LlvmType::Pointer { .. } => Const::Null(t.clone()),
        LlvmType::Float | LlvmType::Double | LlvmType::X86Fp80 => {
            Const::Float(t.clone(), "0x0p+0".to_string())
        }
        _ => Const::Text(t.clone(), "zeroinitializer".to_string()),
    }
}

/// The members of an array constant, which lowering builds with `insertvalue` as selection
/// takes aggregates (Python's `_aggregate_elements`): its elements, those of `zeroinitializer`,
/// or the bytes of an `i8` array spelled as a string.
fn array_elements(element: &LlvmType, count: u64, text: &str) -> Option<Vec<Const>> {
    use crate::isel::simplify::constant::Const as C;
    let constant = C::parse_typed(text)?;
    match &*constant {
        C::Array { elements, .. } => elements
            .iter()
            .map(|e| operand_const(e.ty(), &e.value_text()))
            .collect(),
        C::Zero { .. } => Some((0..count).map(|_| zero_member(element)).collect()),
        C::DataArray { bytes, .. } if *element == LlvmType::Integer(8) => Some(
            bytes
                .iter()
                .map(|&byte| Const::Int(element.clone(), BigInt::from(byte as i8)))
                .collect(),
        ),
        _ => None,
    }
}

fn struct_elements(ty: &LlvmType, fields: &[LlvmType], text: &str) -> Option<Vec<Const>> {
    let value = text.strip_prefix(&ty.mir_text())?.trim();
    if value == "zeroinitializer" {
        return Some(fields.iter().map(zero_member).collect());
    }
    let packed = value
        .strip_prefix("<{")
        .and_then(|rest| rest.strip_suffix("}>"));
    let inner = match packed {
        Some(inner) => inner,
        None => value.strip_prefix('{')?.strip_suffix('}')?,
    };
    // Split at the commas outside brackets.
    let (mut parts, mut depth, mut start) = (Vec::new(), 0i32, 0);
    for (i, c) in inner.char_indices() {
        match c {
            '{' | '[' | '<' | '(' => depth += 1,
            '}' | ']' | '>' | ')' => depth -= 1,
            ',' if depth == 0 => {
                parts.push(&inner[start..i]);
                start = i + 1;
            }
            _ => {}
        }
    }
    parts.push(&inner[start..]);
    if parts.len() != fields.len() {
        return None;
    }
    parts
        .iter()
        .zip(fields)
        .map(|(part, t)| {
            let rest = part.trim().strip_prefix(&t.mir_text())?.trim();
            operand_const(t, rest)
        })
        .collect()
}

/// Whether a lane is a `ptrtoint` constant expression.
fn is_pointer_integer(lane: &Const) -> bool {
    matches!(lane, Const::Text(_, text) if text.starts_with("ptrtoint "))
}

fn flag_bits(flags: &[String]) -> u32 {
    (if flags.iter().any(|f| f == "nsw") {
        1
    } else {
        0
    }) | (if flags.iter().any(|f| f == "nuw") {
        2
    } else {
        0
    })
}

/// Expand a scalar constant cast or `add`, `sub`, `xor` into the operation computing it, in the
/// block of the constant (Python's `expand_constant_expression` in isel/expand.py).
fn expand_constant_expression(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Option<ValueId> {
    use GenericOp::*;
    let value = cx.result(operation);
    let ty = cx.value_type(value);
    if matches!(ty, LlvmType::Vector { .. }) {
        return None;
    }
    let text = constant_text(cx.context, value)?;
    let expr = parse_constant_expr(&text)?;
    // Python expands a constant `ptrtoaddr` as `ptrtoint` (isel/expand.py).
    let casts: [(&str, GenericOp); 6] = [
        ("inttoptr", Inttoptr),
        ("ptrtoint", Ptrtoint),
        ("ptrtoaddr", Ptrtoint),
        ("bitcast", Bitcast),
        ("addrspacecast", AddrSpaceCast),
        ("trunc", Trunc),
    ];
    let binary: [(&str, GenericOp); 3] = [("add", Add), ("sub", Sub), ("xor", Xor)];
    let op = casts
        .iter()
        .chain(binary.iter())
        .find(|(name, _)| *name == expr.opcode)
        .map(|&(_, op)| op)?;
    let operands: Option<Vec<Const>> = expr
        .operands
        .iter()
        .map(|(t, v)| operand_const(t, v))
        .collect();
    let operands: Vec<ValueId> = operands?
        .iter()
        .map(|c| build_constant(cx.context, cx.function, c))
        .collect();
    let flags = crate::mir::generic::Flags(flag_bits(&expr.flags));
    let properties: GenericProps = if binary.iter().any(|&(_, binary)| binary == op) {
        BinOp {
            flags,
            ..BinOp::new()
        }
        .into()
    } else {
        Cast {
            flags,
            ..Cast::new()
        }
        .into()
    };
    let block = cx.block_of(operation);
    Some(cx.build_value(block, op, &ty, &operands, properties))
}

/// Expand a scalar constant expression into the operation computing it: casts, `add`, `sub`,
/// `xor`, and a `getelementptr` as pointer additions or, with variable indices, a GEP. Children
/// are constants again and are expanded in turn.
fn lower_constant(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    use GenericOp::*;
    let value = cx.result(operation);
    let ty = cx.value_type(value);
    let Some(text) = constant_text(cx.context, value) else {
        return false;
    };
    if let Some(replacement) = expand_constant_expression(cx, operation) {
        replace_pure(cx.context, operation, replacement);
        return true;
    }
    if let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &ty
    {
        // Select symbolic lanes through scalar address lowering: the lanes of a vector of
        // pointers, and the `ptrtoint` lanes of an integer vector. Expand casts before building
        // insertions so simplification cannot rebuild the original vector constant from its
        // unchanged constant operands.
        let lanes = if matches!(**element, LlvmType::Pointer { .. }) {
            vector_lanes(&ty, *count as usize, element, &text)
                .or_else(|| gep_lanes(*count as usize, element, &text))
        } else {
            vector_lanes(&ty, *count as usize, element, &text)
                .filter(|lanes| lanes.iter().any(is_pointer_integer))
        };
        let Some(lanes) = lanes else {
            return false;
        };
        let mut result = build_undef(cx.context, cx.function, &ty);
        for (index, element) in lanes.into_iter().enumerate() {
            let mut lane = build_constant(cx.context, cx.function, &element);
            if is_pointer_integer(&element) {
                let owner = matchers::defining_op(cx.context, lane).expect("a constant");
                lane = expand_constant_expression(cx, owner).expect("an expanded cast");
            }
            let position = build_iconst(cx.context, cx.function, LlvmType::Integer(32), index);
            let block = cx.block_of(operation);
            result = cx.build_value(block, InsertElement, &ty, &[result, lane, position], Plain);
        }
        let result = result;
        replace_pure(cx.context, operation, result);
        return true;
    }
    if matches!(ty, LlvmType::Vector { .. }) {
        return false;
    }
    // A named struct type is resolved for its fields and stays the type of the values.
    let resolved =
        crate::mir::with_identified_types(cx.data.as_ref(), || ty.resolved().into_owned());
    let elements = match &resolved {
        LlvmType::Struct { fields, .. } => struct_elements(&ty, fields, &text),
        LlvmType::Array { count, element } => array_elements(element, *count, &text),
        _ => None,
    };
    if let Some(elements) = elements {
        let mut result = build_undef(cx.context, cx.function, &ty);
        for (index, element) in elements.into_iter().enumerate() {
            let element = build_constant(cx.context, cx.function, &element);
            let block = cx.block_of(operation);
            result = cx.build_value(
                block,
                InsertValue,
                &ty,
                &[result, element],
                Indices::new(vec![index as i64]),
            );
        }
        let result = result;
        replace_pure(cx.context, operation, result);
        return true;
    }
    let Some(expr) = parse_constant_expr(&text) else {
        return false;
    };
    let operands: Option<Vec<Const>> = expr
        .operands
        .iter()
        .map(|(t, v)| operand_const(t, v))
        .collect();
    let Some(operands) = operands else {
        return false;
    };
    if expr.opcode != "getelementptr" {
        return false;
    }
    let LlvmType::Pointer { address_space } = ty else {
        return false;
    };
    let Some(source) = expr.source_type.clone() else {
        return false;
    };
    let indices: Vec<GepIndex> = expr.operands[1..]
        .iter()
        .map(|(t, v)| GepIndex {
            bits: match t {
                LlvmType::Integer(bits) => *bits,
                _ => 0,
            },
            constant: v.parse().ok(),
        })
        .collect();
    let Some((index_bits, terms, constant_offset)) =
        decompose_indices(&cx.layout, address_space, &source, &indices)
    else {
        return false;
    };
    if !terms.is_empty() {
        let has = |flag: &str| expr.flags.iter().any(|f| f == flag);
        let operands: Vec<ValueId> = operands
            .iter()
            .map(|c| build_constant(cx.context, cx.function, c))
            .collect();
        let block = cx.block_of(operation);
        let properties = crate::mir::generic::Gep {
            inbounds: has("inbounds"),
            nusw: has("nusw"),
            nuw: has("nuw"),
            ..crate::mir::generic::Gep::new(source.result_type())
        };
        let gep = cx.build_value(block, Gep, &ty, &operands, properties);
        replace_pure(cx.context, operation, gep);
        return true;
    }
    let base = build_constant(cx.context, cx.function, &operands[0]);
    let offset = build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(index_bits),
        constant_offset,
    );
    let block = cx.block_of(operation);
    let result = cx.build_value(block, PtrAdd, &ty, &[base, offset], Plain);
    replace_pure(cx.context, operation, result);
    true
}

fn rule_lower_constant() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_CONSTANT", lower_constant).on_operations(&[GenericOp::Constant])
}

/// A scalar intrinsic expansion: the value that replaces the call, or none.
type Expansion = fn(
    &mut RewriteContext<'_, GenericExtra>,
    OperationId,
) -> Result<Option<crate::ir::ValueId>, String>;

/// An intrinsic `expand` replaces with ordinary operations, if it does.
fn expand_intrinsic(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    expand: Expansion,
) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let Some(replacement) = expand(cx, operation).expect("a valid intrinsic") else {
        return false;
    };
    replace_pure(cx.context, operation, replacement);
    true
}

fn expansion_rule(
    expand: Expansion,
) -> impl Fn(&mut RewriteContext<'_, GenericExtra>, OperationId) -> bool {
    move |cx, op| expand_intrinsic(cx, op, expand)
}

/// Before wide integers are lowered: its tests read parts of an i80 (Python's
/// `R_EXPAND_IS_FPCLASS_F80`).
pub fn rule_expand_is_fpclass_f80<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_EXPAND_IS_FPCLASS_F80", |cx, call| {
        let view = matchers::call_view(cx.context, call).expect("a call");
        if !view.bundles.is_empty() {
            return false;
        }
        match crate::isel::expand::expand_is_fpclass_f80(cx, call) {
            Ok(Some(replacement)) => {
                replace_pure(cx.context, call, replacement);
                true
            }
            Ok(None) => false,
            Err(message) => crate::raise::value_error(message),
        }
    })
    .on_callees(&["llvm.is.fpclass.f80"])
}

fn expand_funnel_shift(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Result<Option<crate::ir::ValueId>, String> {
    if let Some(value) = expand_byte_funnel_shift(cx, operation)? {
        return Ok(Some(value));
    }
    crate::isel::expand::expand_non_native_funnel_shift(cx, operation)
}

/// x of `fabs(x)`, as the call or as the `FloatAbs` it lowers to.
fn absolute_source(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> Option<ValueId> {
    let operation = matchers::defining_op(cx.context, value);
    let float_abs = operation.is_some_and(|operation| {
        X86Op::from_id(cx.context.opcode(operation)) == Some(X86Op::FloatAbs)
    });
    if !float_abs {
        return crate::isel::expand::fabs_source(cx, value);
    }
    let inputs = matchers::data_inputs(cx.context, operation.expect("the FloatAbs"));
    let (source, mask) = (inputs[0], inputs[1]);
    let bits = if cx.value_type(source) == LlvmType::Float {
        32
    } else {
        64
    };
    (crate::isel::float_bits::float_constant_bits(cx, mask) == Some((1u128 << (bits - 1)) - 1))
        .then_some(source)
}

/// `fcmp (fabs x), +inf` as an integer test of x's bits.
fn expand_infinity_compare(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> bool {
    match crate::isel::expand::expand_infinity_compare(cx, operation, absolute_source) {
        Ok(Some(replacement)) => {
            replace_pure(cx.context, operation, replacement);
            true
        }
        Ok(None) => false,
        Err(error) => panic!("{error}"),
    }
}

/// Mask a 64-bit integral pointer with ordinary integer code (Python's `_expand_ptrmask`).
fn expand_ptrmask(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Result<Option<crate::ir::ValueId>, String> {
    let pointer = LlvmType::Pointer { address_space: 0 };
    let integer = LlvmType::Integer(64);
    let view = matchers::call_view(cx.context, operation).expect("a call");
    let signature = match view.function_type {
        crate::mir::Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if cx.layout.pointer_size_bits(0).ok() != Some(64)
        || cx.layout.non_integral_address_spaces().contains(&0)
        || signature
            != Some(LlvmType::Function {
                result: Box::new(pointer.clone()),
                parameters: vec![pointer.clone(), integer.clone()],
                variadic: false,
            })
    {
        return Ok(None);
    }
    let arguments = cx.call_arguments(operation);
    let [address, mask] = arguments[..] else {
        return Err("Invalid ptrmask intrinsic".into());
    };
    let block = cx.block_of(operation);
    let bits = cx.build_value(
        block,
        GenericOp::Ptrtoint,
        &integer,
        &[address],
        crate::mir::generic::Cast::new(),
    );
    let masked = cx.build_value(
        block,
        GenericOp::And,
        &integer,
        &[bits, mask],
        crate::mir::generic::BinOp::new(),
    );
    Ok(Some(cx.build_value(
        block,
        GenericOp::Inttoptr,
        &pointer,
        &[masked],
        crate::mir::generic::Cast::new(),
    )))
}

/// `llvm.{kind}.with.overflow.{width}`: the i128 forms with carry operations, a narrow `umul`
/// with a wider product (Python's `_expand_overflow`).
fn expand_overflow(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name.split('.').nth(1).unwrap_or_default().to_string();
    let LlvmType::Struct { fields, .. } = cx.value_type(cx.result(operation)) else {
        return false;
    };
    let [LlvmType::Integer(bits), _] = fields[..] else {
        return false;
    };
    if bits > 128 {
        return false;
    }
    if bits <= 64 {
        return kind == "umul"
            && expand_intrinsic(
                cx,
                operation,
                crate::isel::expand::expand_narrow_umul_overflow,
            );
    }
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let result = cx.result(operation);
    let mut extracts = Vec::new();
    for &using in cx.context.value(result).uses() {
        let crate::ir::OperandOwner::Operation(reader) = cx.context.operand(using).owner else {
            return false;
        };
        if cx.context.opcode(reader) != GenericOp::ExtractValue.id() {
            return false;
        }
        extracts.push(reader);
    }
    let arguments = cx.call_arguments(operation);
    let [mut first, mut second] = arguments[..] else {
        panic!("Invalid arithmetic-with-overflow intrinsic");
    };
    let (product, overflow) = if bits < 128 {
        let block = cx.block_of(operation);
        let carrier = LlvmType::Integer(128);
        let extend = if kind.starts_with('s') {
            GenericOp::Sext
        } else {
            GenericOp::Zext
        };
        first = cx.build_value(block, extend, &carrier, &[first], Cast::new());
        second = cx.build_value(block, extend, &carrier, &[second], Cast::new());
        let (result, overflow) =
            crate::isel::wide_integers::i128_overflow_parts(cx, operation, &kind, first, second)
                .expect("a valid intrinsic");
        narrow_overflow_result(
            cx,
            block,
            &LlvmType::Integer(bits),
            result,
            Some(overflow),
            extend,
        )
    } else {
        crate::isel::wide_integers::i128_overflow_parts(cx, operation, &kind, first, second)
            .expect("a valid intrinsic")
    };
    for extract in extracts {
        let GenericProps::Indices(indices) = matchers::generic(cx.context, extract) else {
            panic!("an extractvalue's indices");
        };
        let [index] = indices.indices[..] else {
            panic!("an extractvalue of one index");
        };
        replace_pure(
            cx.context,
            extract,
            if index == 0 { product } else { overflow },
        );
    }
    replace_pure(cx.context, operation, product);
    true
}

/// The value narrowed to the original width and whether it overflowed: the carrier overflowed
/// or extending the narrowed result does not give the wide one (Python's
/// `_narrow_overflow_result`).
fn narrow_overflow_result(
    cx: &mut RewriteContext<'_, GenericExtra>,
    block: crate::ir::BlockId,
    ty: &LlvmType,
    result: ValueId,
    overflow: Option<ValueId>,
    extend: GenericOp,
) -> (ValueId, ValueId) {
    let narrow = cx.build_value(block, GenericOp::Trunc, ty, &[result], Cast::new());
    let wide = cx.value_type(result);
    let extended = cx.build_value(block, extend, &wide, &[narrow], Cast::new());
    let flag = LlvmType::Integer(1);
    let mut lost = cx.build_value(
        block,
        GenericOp::Icmp,
        &flag,
        &[extended, result],
        crate::mir::generic::Compare::new(crate::mir::generic::Predicate::Ne),
    );
    if let Some(overflow) = overflow {
        lost = cx.build_value(block, GenericOp::Or, &flag, &[overflow, lost], BinOp::new());
    }
    (narrow, lost)
}

/// Use a truncating conversion for in-range values and select endpoints.
///
/// The exclusive upper bound is a power of two, so rounding an integer maximum to the source format
/// cannot move the saturation boundary. An ordered lower-bound test also selects zero for NaN.
fn expand_saturating_conversion(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Result<Option<ValueId>, String> {
    let name = cx.callee_name(operation).unwrap_or_default();
    let signed = name.starts_with("llvm.fptosi.sat.");
    let ty = cx.value_type(cx.result(operation));
    let source = cx.call_arguments(operation)[0];
    let source_type = cx.value_type(source);
    let LlvmType::Integer(bits @ 1..=64) = ty else {
        return Ok(None);
    };
    if !matches!(
        source_type,
        LlvmType::Float | LlvmType::Double | LlvmType::X86Fp80
    ) {
        return Ok(None);
    }
    let block = cx.block_of(operation);
    let limit = BigInt::from(1) << (bits - u32::from(signed));
    let bound = |cx: &mut RewriteContext<'_, GenericExtra>, value: BigInt| {
        let llvm = source_type.to_llvm().expect("a float type");
        let bits = crate::llvm_ir::floating::exact_integer_bits(llvm.get(), &value)
            .expect("a power of two");
        build_constant(
            cx.context,
            cx.function,
            &float_const(&source_type, bits.into()),
        )
    };
    let lower = bound(cx, if signed { -&limit } else { 0.into() });
    let upper = bound(cx, limit.clone());
    let zero = build_iconst(cx.context, cx.function, &ty, 0);
    let maximum = build_iconst(cx.context, cx.function, &ty, &limit - 1);
    let conversion = if signed {
        GenericOp::Fptosi
    } else {
        GenericOp::Fptoui
    };
    let converted = cx.build_value(block, conversion, &ty, &[source], Cast::new());
    let flag = LlvmType::Integer(1);
    let test = |cx: &mut RewriteContext<'_, GenericExtra>, other, predicate| {
        cx.build_value(
            block,
            GenericOp::Fcmp,
            &flag,
            &[source, other],
            Compare::new(predicate),
        )
    };
    let high = test(cx, upper, Predicate::Oge);
    let enough = test(cx, lower, Predicate::Oge);
    let below = if signed {
        let ordered = test(cx, source, Predicate::Ord);
        let minimum = build_iconst(cx.context, cx.function, &ty, -&limit);
        cx.build_value(
            block,
            GenericOp::Select,
            &ty,
            &[ordered, minimum, zero],
            Select::new(),
        )
    } else {
        zero
    };
    let clamped = cx.build_value(
        block,
        GenericOp::Select,
        &ty,
        &[high, maximum, converted],
        Select::new(),
    );
    Ok(Some(cx.build_value(
        block,
        GenericOp::Select,
        &ty,
        &[enough, clamped, below],
        Select::new(),
    )))
}

/// `lrint`, `llrint`, `lround` and `llround` as calls of libm's functions, but for the rounding
/// conversions x86 has instructions for.
fn lower_integer_rounding(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let ty = cx.value_type(cx.result(operation));
    let source = cx.call_arguments(operation)[0];
    let source_type = cx.value_type(source);
    let LlvmType::Integer(bits @ 1..=64) = ty else {
        return false;
    };
    let suffix = match source_type {
        LlvmType::Float => "f",
        LlvmType::Double => "",
        LlvmType::X86Fp80 => "l",
        _ => return false,
    };
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name.split('.').nth(1).unwrap_or_default();
    if matches!(kind, "lrint" | "llrint")
        && matches!(bits, 32 | 64)
        && source_type != LlvmType::X86Fp80
    {
        return false;
    }
    // long and long long both return i64 on the supported x86-64 ABIs.
    let wide = LlvmType::Integer(64);
    let unordered = reads_no_order(cx, operation);
    let function = format!("{kind}{suffix}");
    if ty == wide {
        let call = emit_runtime_call(cx, operation, &function, &wide, &[source], None, unordered);
        replace_call(cx.context, operation, call);
        return true;
    }
    let input = crate::mir::state::input_state(cx.context, operation);
    let call = emit_runtime_call(
        cx,
        operation,
        &function,
        &wide,
        &[source],
        Some(input),
        unordered,
    );
    let state = crate::mir::state::state_result(cx.context, call);
    for result in cx.context.operation(operation).results().to_vec() {
        if cx.context.value(result).ty == crate::mir::Type::State {
            cx.context.replace_uses_with(result, Some(state));
        }
    }
    let block = cx.block_of(operation);
    let value = matchers::result_value(cx.context, call);
    let converted = cx.build_value(block, GenericOp::Trunc, &ty, &[value], Cast::new());
    replace_pure(cx.context, operation, converted);
    true
}

fn lower_minmax(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    // Vector legalization has already unrolled unsupported min/max; supported forms survive to
    // packed instruction selection.
    if matches!(ty, LlvmType::Vector { .. }) {
        // These intrinsics are pure. Remove their conservative call state so a saturating pack
        // can cover an otherwise unsupported clamp without selection visiting its unused
        // intermediate calls.
        if cx
            .context
            .operation(operation)
            .results()
            .iter()
            .any(|&r| cx.context.value(r).ty == crate::mir::Type::State)
        {
            let inputs = matchers::data_inputs(cx.context, operation);
            let block = cx.block_of(operation);
            let properties = matchers::generic(cx.context, operation).clone();
            let call = build(
                cx.context,
                block,
                GenericOp::BuiltinCall,
                &inputs,
                properties,
            );
            let replacement = cx.context.add_result(call, (&ty).result_type());
            replace_pure(cx.context, operation, replacement);
            return true;
        }
        return false;
    }
    // Any width: the comparison and select it expands to are legalized after it, a wide one in
    // limbs (doc/wide_integers.md, "Computations").
    expand_intrinsic(cx, operation, expand_minmax)
}

fn lower_ctpop(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    popcnt: bool,
) -> bool {
    let name = cx.callee_name(operation).unwrap_or_default();
    if popcnt
        && [
            "llvm.ctpop.i8",
            "llvm.ctpop.i16",
            "llvm.ctpop.i32",
            "llvm.ctpop.i64",
        ]
        .contains(&name.as_str())
    {
        // `popcnt`.
        return false;
    }
    expand_intrinsic(cx, operation, expand_integer_intrinsic)
}

/// A native fused multiply-add of `llvm.fma` and `llvm.fmuladd` of floats or doubles, or of
/// vectors of them: one `g.fma`, whose signs the negations of its operands then fold into
/// (Python's `_form_native_fma`).
fn form_native_fma(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let view = matchers::call_view(cx.context, operation).expect("a call");
    if !view.bundles.is_empty() {
        return false;
    }
    let crate::mir::Type::Llvm(text) = view.function_type else {
        return false;
    };
    let LlvmType::Function {
        result: ty,
        variadic,
        ..
    } = LlvmType::from_mir_text(text)
    else {
        return false;
    };
    let (lane, vector) = match &*ty {
        LlvmType::Vector { count, element, .. } => (&**element, format!("v{count}")),
        other => (other, String::new()),
    };
    let width = match lane {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        _ => return false,
    };
    let name = cx.callee_name(operation).unwrap_or_default();
    if name.rsplit_once('.').map(|(_, suffix)| suffix) != Some(&format!("{vector}f{width}")) {
        return false;
    }
    let arguments = cx.call_arguments(operation);
    if arguments.len() != 3 || arguments.iter().any(|&a| cx.value_type(a) != *ty) || variadic {
        panic!("Invalid floating-point intrinsic {name}");
    }
    let block = cx.block_of(operation);
    let fused = cx.build_value(block, GenericOp::Fma, &*ty, &arguments, FMA::new());
    replace_pure(cx.context, operation, fused);
    true
}

/// Fold the negations of a `g.fma`'s operands into its signs (Python's `R_FOLD_FMA_NEGATIONS`).
fn fold_fma_negations(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    crate::isel::fma_negation::fold_fma_negations(cx, operation, &[X86Op::FloatNeg.id()])
}

/// `llvm.fmuladd` as a product and a sum where no FMA3 instruction computes it.
fn lower_fmuladd(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    fma: bool,
) -> bool {
    let view = matchers::call_view(cx.context, operation).expect("a call");
    let bundles = !view.bundles.is_empty();
    let is_x87 = matches!(view.function_type, crate::mir::Type::Llvm(t) if t.contains("x86_fp80"));
    if bundles || (!is_x87 && fma) {
        return false;
    }
    let replacement = expand_fmuladd(cx, operation).unwrap_or_else(|error| panic!("{error}"));
    replace_pure(cx.context, operation, replacement);
    true
}

const LIBM: [&str; 15] = [
    "ceil",
    "cos",
    "exp",
    "exp2",
    "floor",
    "log",
    "log10",
    "log2",
    "nearbyint",
    "pow",
    "rint",
    "round",
    "sin",
    "tan",
    "trunc",
];
const ROUNDING: [&str; 6] = ["roundeven", "floor", "ceil", "trunc", "rint", "nearbyint"];

/// A scalar floating-point intrinsic as a call of the C library's function, except the roundings
/// SSE4.1 selects and the `fma` FMA3 does.
fn lower_libm_call(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    policy: &X86Policy,
) -> bool {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return false;
    }
    let name = cx.callee_name(operation).unwrap_or_default();
    let parts: Vec<&str> = name.split('.').collect();
    if parts.len() != 3 {
        return false;
    }
    let rounding = ROUNDING.contains(&parts[1]);
    if rounding && parts[2] != "f80" && policy.features.contains(FeatureSSE41) {
        // `roundss`/`roundsd`, which cannot round the extended format.
        return false;
    }
    let is_fma = parts[1] == "fma";
    if !(LIBM.contains(&parts[1])
        || (rounding && parts[2] == "f80")
        || (is_fma && (parts[2] == "f80" || !policy.features.contains(FeatureFMA))))
        || !["f32", "f64", "f80"].contains(&parts[2])
    {
        return false;
    }
    let ty = match parts[2] {
        "f32" => LlvmType::Float,
        "f64" => LlvmType::Double,
        _ => LlvmType::X86Fp80,
    };
    let arguments = cx.call_arguments(operation);
    let result = cx.value_type(cx.result(operation));
    let expected = if is_fma {
        3
    } else if parts[1] == "pow" {
        2
    } else {
        1
    };
    if result != ty
        || arguments.len() != expected
        || arguments.iter().any(|&a| cx.value_type(a) != ty)
    {
        panic!("Invalid floating-point intrinsic {name}");
    }
    let suffix = match ty {
        LlvmType::Float => "f",
        LlvmType::X86Fp80 => "l",
        _ => "",
    };
    let function = format!("{}{suffix}", parts[1]);
    // It says it orders against nothing only where it read no state or the arbitrary one.
    let unordered = reads_no_order(cx, operation);
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    cx.declare_function(&function, &function_type);
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, function),
    );
    let mut fields = Fields::new()
        .function_type(&function_type)
        .num_arguments(arguments.len())
        .runtime_call(true);
    if unordered {
        fields.set(
            "attributes",
            crate::isel::call_state::unordered_attributes(),
        );
    }
    let properties = build_call_properties(GenericOp::Call, fields, None).expect("a call");
    let block = cx.block_of(operation);
    let operands: Vec<ValueId> = std::iter::once(callee)
        .chain(arguments.iter().copied())
        .collect();
    let call = cx
        .build_call(block, &ty, &operands, properties)
        .expect("a call");
    replace_call(cx.context, operation, call);
    true
}

fn float_const(ty: &LlvmType, bits: BigInt) -> Const {
    let llvm = ty.to_llvm().expect("a float type");
    let bits = u128::try_from(bits).expect("a bit pattern");
    let text = crate::llvm_print::format_value_literal(llvm.get(), bits).expect("a float literal");
    Const::Float(ty.clone(), text)
}

fn is_float_or_double(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Float | LlvmType::Double)
}

/// `fneg`, `fabs`, `copysign` and the 64-bit unsigned conversion as x86 preparation operations.
fn lower_float_helpers(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    use crate::mir::x86_ops::X86Op;
    let opcode = GenericOp::from_id(cx.context.opcode(operation));
    if opcode == Some(GenericOp::BuiltinCall)
        && !matchers::call_view(cx.context, operation)
            .expect("a call")
            .bundles
            .is_empty()
    {
        return false;
    }
    let ty = if opcode == Some(GenericOp::BuiltinCall) {
        let view = matchers::call_view(cx.context, operation).expect("a call");
        let crate::mir::Type::Llvm(text) = view.function_type else {
            return false;
        };
        match LlvmType::from_mir_text(text) {
            LlvmType::Function { result, .. } => *result,
            _ => return false,
        }
    } else {
        cx.value_type(cx.result(operation))
    };
    let name = cx.callee_name(operation);
    let block = cx.block_of(operation);
    let sign_bit = |ty: &LlvmType| BigInt::from(1) << if *ty == LlvmType::Float { 31 } else { 63 };
    let result = if opcode == Some(GenericOp::Fneg) && is_float_or_double(&ty) {
        let operand =
            matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign_bit(&ty)));
        cx.build_value(block, X86Op::FloatNeg, &ty, &[operand, mask], Plain)
    } else if matches!(name.as_deref(), Some("llvm.fabs.f32" | "llvm.fabs.f64")) {
        let arguments = cx.call_arguments(operation);
        if !is_float_or_double(&ty) || arguments.len() != 1 || cx.value_type(arguments[0]) != ty {
            panic!("Invalid floating-point absolute value");
        }
        let mask = build_constant(
            cx.context,
            cx.function,
            &float_const(&ty, sign_bit(&ty) - 1),
        );
        cx.build_value(block, X86Op::FloatAbs, &ty, &[arguments[0], mask], Plain)
    } else if matches!(
        name.as_deref(),
        Some("llvm.copysign.f32" | "llvm.copysign.f64")
    ) {
        let arguments = cx.call_arguments(operation);
        if !is_float_or_double(&ty)
            || arguments.len() != 2
            || arguments.iter().any(|&a| cx.value_type(a) != ty)
        {
            panic!("Invalid floating-point copysign");
        }
        let sign = sign_bit(&ty);
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign.clone() - 1));
        let magnitude = cx.build_value(block, X86Op::FloatAbs, &ty, &[arguments[0], mask], Plain);
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign));
        let sign_bit_value =
            cx.build_value(block, X86Op::FloatSign, &ty, &[arguments[1], mask], Plain);
        cx.build_value(
            block,
            X86Op::FloatOr,
            &ty,
            &[magnitude, sign_bit_value],
            Plain,
        )
    } else if opcode == Some(GenericOp::Fptoui)
        && ty == LlvmType::Integer(64)
        && is_float_or_double(&cx.value_type(matchers::operand_value(
            cx.context,
            cx.context.operation(operation).operands()[0],
        )))
    {
        let operand =
            matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
        let source_type = cx.value_type(operand);
        let bits: BigInt = if source_type == LlvmType::Float {
            1593835520u64.into()
        } else {
            4890909195324358656u64.into()
        };
        let threshold = build_constant(cx.context, cx.function, &float_const(&source_type, bits));
        cx.build_value(block, X86Op::FpToUi64, &ty, &[operand, threshold], Plain)
    } else {
        return false;
    };
    replace_pure(cx.context, operation, result);
    true
}

fn rule_lower_float_helpers() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_FLOAT_HELPERS", lower_float_helpers)
        .on_operations(&[GenericOp::Fneg, GenericOp::Fptoui])
        .on_callees(&[
            "llvm.fabs.f32",
            "llvm.fabs.f64",
            "llvm.copysign.f32",
            "llvm.copysign.f64",
        ])
}

/// Whether `operation` reads no state or the arbitrary one (Python's `_reads_no_order`).
fn reads_no_order(cx: &RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    crate::mir::state::optional_input_state(cx.context, operation)
        .is_none_or(|state| crate::mir::state::is_arbitrary(cx.context, state))
}

/// A call of a runtime library function made in front of `anchor`; the caller gives it its state.
/// `unordered` when it stands for an operation with nothing to order, and so reads the arbitrary
/// state.
fn emit_runtime_call(
    cx: &mut RewriteContext<'_, GenericExtra>,
    anchor: OperationId,
    name: &str,
    ty: &LlvmType,
    arguments: &[crate::ir::ValueId],
    state: Option<crate::ir::ValueId>,
    unordered: bool,
) -> OperationId {
    let block = cx.block_of(anchor);
    build_runtime_call(cx, block, name, ty, arguments, state, unordered)
}

/// A call of the runtime function `name` at the end of `block` (Python's `build_runtime_call`),
/// with `state` as its last operand and a state result where there is one; `unordered` when it
/// stands for an operation with nothing to order, and so reads the arbitrary state.
pub fn build_runtime_call<X>(
    cx: &mut RewriteContext<'_, X>,
    block: crate::ir::BlockId,
    name: &str,
    ty: &LlvmType,
    arguments: &[crate::ir::ValueId],
    state: Option<crate::ir::ValueId>,
    unordered: bool,
) -> OperationId {
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let mut fields = Fields::new()
        .function_type(&function_type)
        .num_arguments(arguments.len())
        .runtime_call(true);
    if unordered {
        fields.set(
            "attributes",
            crate::isel::call_state::unordered_attributes(),
        );
    }
    let properties = build_call_properties(GenericOp::Call, fields, None).expect("a call");
    let mut operands = vec![callee];
    operands.extend_from_slice(arguments);
    operands.extend(state);
    let call = cx
        .build_call(block, ty, &operands, properties)
        .expect("a runtime call");
    if state.is_some() {
        cx.context.add_result(call, crate::mir::Type::State);
    }
    call
}

/// `resume` calls the unwinder's `_Unwind_Resume` with the exception pointer.
fn lower_resume(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let value = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let block = cx.block_of(operation);
    let exception = cx.build_value(
        block,
        GenericOp::ExtractValue,
        &pointer,
        &[value],
        Indices::new(vec![0]),
    );
    let input = crate::mir::state::input_state(cx.context, operation);
    let call = emit_runtime_call(
        cx,
        operation,
        "_Unwind_Resume",
        &LlvmType::Void,
        &[exception],
        Some(input),
        false,
    );
    let state = *cx.context.operation(call).results().last().unwrap();
    // A fresh terminator rather than the parsed one, whose operand constraints no longer fit.
    build(cx.context, block, GenericOp::Unreachable, &[state], Plain);
    cx.context.invalidate_operation(operation);
    true
}

fn rule_lower_resume() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_RESUME", lower_resume).on_operations(&[GenericOp::Resume])
}

/// A scalar `frem` calls libm's `fmod` (`fmodf` for float), which computes the same remainder,
/// truncated toward zero with the sign of the dividend. Like LLVM's libcall from the entry chain,
/// the call takes the arbitrary state: `frem` is pure, and `fmod` at most sets `errno`, which LLVM
/// does not order either.
fn lower_frem(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    if !matches!(ty, LlvmType::Float | LlvmType::Double | LlvmType::X86Fp80) {
        return false;
    }
    let name = match ty {
        LlvmType::Double => "fmod",
        LlvmType::X86Fp80 => "fmodl",
        _ => "fmodf",
    };
    let operands = matchers::data_inputs(cx.context, operation);
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let call = emit_runtime_call(cx, operation, name, &ty, &operands, Some(state), true);
    let replacement_value = crate::isel::rewrite::matchers::result_value(cx.context, call);
    replace_pure(cx.context, operation, replacement_value);
    true
}

/// Expose i80 limbs while keeping the exact fp80 carrier bits (Python `_lower_fp80_bitcast`).
fn lower_fp80_bitcast(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let source = matchers::data_inputs(cx.context, operation)[0];
    let source_type = cx.value_type(source);
    let result_type = cx.value_type(cx.result(operation));
    let block = cx.block_of(operation);
    let limb_type = LlvmType::Integer(64);
    let result = if source_type == LlvmType::X86Fp80 && result_type == LlvmType::Integer(80) {
        let limbs: Vec<ValueId> = [X86Op::Fp80LowBits, X86Op::Fp80HighBits]
            .into_iter()
            .map(|op| cx.build_value(block, op, &limb_type, &[source], Plain))
            .collect();
        cx.build_value(block, GenericOp::JoinIntegers, &result_type, &limbs, Plain)
    } else if result_type == LlvmType::X86Fp80 && source_type == LlvmType::Integer(80) {
        let limbs: Vec<ValueId> = (0..2)
            .map(|index| {
                cx.build_value(
                    block,
                    GenericOp::ExtractInteger,
                    &limb_type,
                    &[source],
                    crate::mir::generic::Indices::new(vec![index]),
                )
            })
            .collect();
        cx.build_value(block, X86Op::Fp80FromBits, &result_type, &limbs, Plain)
    } else {
        return false;
    };
    replace_pure(cx.context, operation, result);
    true
}

fn rule_lower_fp80_bitcast() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_FP80_BITCAST", lower_fp80_bitcast)
        .on_operations(&[GenericOp::Bitcast])
}

/// `bitcast(and/or(bitcast a, bitcast b))` of `float` or `double`, the `and` or `or` read only
/// there, as ANDPS or ORPS of `a` and `b` in their XMM registers rather than through general ones,
/// as the signed zeros of `float_minmax()` have it.
fn float_logic(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let source = matchers::data_inputs(cx.context, operation)[0];
    if !matches!(ty, LlvmType::Float | LlvmType::Double)
        || !matchers::matches(cx.context, source, &[GenericOp::And, GenericOp::Or])
        || cx.context.value(source).uses().len() != 1
    {
        return false;
    }
    let logic = matchers::defining_op(cx.context, source).expect("an and or or");
    let mut operands = Vec::new();
    for value in matchers::data_inputs(cx.context, logic) {
        if !matchers::matches(cx.context, value, &[GenericOp::Bitcast]) {
            return false;
        }
        let cast = matchers::defining_op(cx.context, value).expect("a bitcast");
        let original = matchers::data_inputs(cx.context, cast)[0];
        if cx.value_type(original) != ty {
            return false;
        }
        operands.push(original);
    }
    let op = if cx.context.opcode(logic) == GenericOp::And.id() {
        X86Op::FloatAnd
    } else {
        X86Op::FloatOr
    };
    let block = cx.block_of(operation);
    let result = cx.build_value(block, op, &ty, &operands, Plain);
    crate::isel::rewrite::builder::replace_pure(cx.context, operation, result);
    true
}

fn rule_float_logic() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_FLOAT_LOGIC", float_logic).on_operations(&[GenericOp::Bitcast])
}

fn rule_lower_frem() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_FREM", lower_frem).on_operations(&[GenericOp::Frem])
}

/// Use compiler runtime helpers for i128 division and float conversions. Divisions keep their
/// input/output state, including arbitrary state for safe divisions and real state for
/// potentially trapping ones. Pure conversions use an arbitrary state like frem.
fn lower_i128_runtime(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("an operation");
    let ty = cx.value_type(cx.result(operation));
    let arguments = matchers::data_inputs(cx.context, operation);
    let wide = LlvmType::Integer(128);
    let division = match name {
        GenericOp::Sdiv => Some("__divti3"),
        GenericOp::Udiv => Some("__udivti3"),
        GenericOp::Srem => Some("__modti3"),
        GenericOp::Urem => Some("__umodti3"),
        _ => None,
    };
    let helper = if let Some(helper) = division {
        if ty != wide {
            return false;
        }
        helper.to_string()
    } else {
        let to_float = matches!(name, GenericOp::Sitofp | GenericOp::Uitofp);
        let source = cx.value_type(arguments[0]);
        let float_type = if to_float { ty.clone() } else { source.clone() };
        if (if to_float { source } else { ty.clone() }) != wide
            || !matches!(float_type, LlvmType::Float | LlvmType::Double)
        {
            return false;
        }
        let suffix = if float_type == LlvmType::Float {
            "sf"
        } else {
            "df"
        };
        if to_float {
            let prefix = if name == GenericOp::Sitofp {
                "float"
            } else {
                "floatun"
            };
            format!("__{prefix}ti{suffix}")
        } else {
            let prefix = if name == GenericOp::Fptosi {
                "fix"
            } else {
                "fixuns"
            };
            format!("__{prefix}{suffix}ti")
        }
    };
    if division.is_some() {
        let unordered = reads_no_order(cx, operation);
        let call = emit_runtime_call(cx, operation, &helper, &ty, &arguments, None, unordered);
        replace_call(cx.context, operation, call);
    } else {
        let entry = cx.function.entry(cx.context).expect("an entry block");
        let state = crate::mir::state::arbitrary_state(cx.context, entry);
        let call = emit_runtime_call(cx, operation, &helper, &ty, &arguments, Some(state), true);
        let replacement_value = crate::isel::rewrite::matchers::result_value(cx.context, call);
        replace_pure(cx.context, operation, replacement_value);
    }
    true
}

fn rule_lower_i128_runtime() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_I128_RUNTIME", lower_i128_runtime).on_operations(&[
        GenericOp::Sdiv,
        GenericOp::Udiv,
        GenericOp::Srem,
        GenericOp::Urem,
        GenericOp::Sitofp,
        GenericOp::Uitofp,
        GenericOp::Fptosi,
        GenericOp::Fptoui,
    ])
}

/// The libm function of each floating-pair intrinsic, with the type of the value it returns and of
/// the one it stores through its pointer argument.
const FLOAT_PAIR_LIBCALLS: [(&str, &str, LlvmType, LlvmType); 5] = [
    ("llvm.modf.f32", "modff", LlvmType::Float, LlvmType::Float),
    ("llvm.modf.f64", "modf", LlvmType::Double, LlvmType::Double),
    (
        "llvm.frexp.f32.i32",
        "frexpf",
        LlvmType::Float,
        LlvmType::Integer(32),
    ),
    (
        "llvm.frexp.f64.i32",
        "frexp",
        LlvmType::Double,
        LlvmType::Integer(32),
    ),
    (
        "llvm.frexp.f80.i32",
        "frexpl",
        LlvmType::X86Fp80,
        LlvmType::Integer(32),
    ),
];

/// Return libm's result together with the value it wrote to its private slot: `llvm.modf` calls
/// `modf` (`modff` for float), which returns the fractional part and stores the integral one,
/// `llvm.frexp` calls `frexp` (`frexpf`, `frexpl`), which returns the fraction and stores the exponent. The
/// slot is in the frame, read back after the call. The pair is built with insertvalue, which
/// simplification folds into the extractvalues that read it.
fn lower_float_pair(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let name = cx.callee_name(operation).unwrap_or_default();
    let (_, symbol, ty, stored_type) = FLOAT_PAIR_LIBCALLS
        .iter()
        .find(|(callee, ..)| *callee == name)
        .expect("a floating-pair intrinsic")
        .clone();
    let argument = cx.call_arguments(operation)[0];
    let pair_type = match matchers::call_view(cx.context, operation).map(|view| view.function_type)
    {
        Some(crate::mir::Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
            LlvmType::Function { result, .. } => Some(*result),
            _ => None,
        },
        _ => None,
    };
    let expected = LlvmType::Struct {
        fields: vec![ty.clone(), stored_type.clone()],
        packed: false,
    };
    if pair_type.as_ref() != Some(&expected) || cx.value_type(argument) != ty {
        panic!("Invalid signature for {name}");
    }
    let pair_type = expected;
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let pointer = LlvmType::Pointer { address_space: 0 };
    let one = build_iconst(cx.context, cx.function, LlvmType::Integer(32), 1);
    let [slot_value] = build_values(
        cx.context,
        entry,
        GenericOp::Alloca,
        [&pointer],
        &[one],
        crate::mir::generic::Alloca::new((&stored_type).result_type()),
    )[..] else {
        unreachable!("an alloca's address")
    };
    // The call writes the slot, which is its own: where the intrinsic orders against nothing,
    // call and load go in a chain of their own from the block's state rather than from the
    // arbitrary one, which a call that writes memory may not read (`isel::call_state`).
    let mut input = crate::mir::state::input_state(cx.context, operation);
    if crate::mir::state::is_arbitrary(cx.context, input) {
        let block = cx.block_of(operation);
        input = cx.context.block(block).arguments()[0];
    }
    let call = emit_runtime_call(
        cx,
        operation,
        symbol,
        &ty,
        &[argument, slot_value],
        Some(input),
        false,
    );
    let call_value = cx.result(call);
    let state = *cx.context.operation(call).results().last().unwrap();
    let block = cx.block_of(operation);
    let [loaded, after] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [(&stored_type).result_type(), crate::mir::Type::State],
        &[slot_value, state],
        Load {
            align: {
                let llvm = stored_type.to_llvm().expect("a data type");
                cx.layout
                    .abi_alignment(&llvm.types, llvm.get())
                    .expect("an alignment") as i64
            },
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[poison, call_value],
        Indices::new(vec![0]),
    );
    let pair_value = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[pair, loaded],
        Indices::new(vec![1]),
    );
    let results = cx.context.operation(operation).results().to_vec();
    for result in results {
        let replacement = if cx.context.value(result).ty == crate::mir::Type::State {
            after
        } else {
            pair_value
        };
        cx.context.replace_uses_with(result, Some(replacement));
    }
    cx.context.invalidate_operation(operation);
    true
}

fn rule_lower_float_pair() -> RewriteRule<GenericExtra> {
    let callees: Vec<&str> = FLOAT_PAIR_LIBCALLS
        .iter()
        .map(|(callee, ..)| *callee)
        .collect();
    RewriteRule::new("R_LOWER_FLOAT_PAIR", lower_float_pair).on_callees(&callees)
}

/// `llvm.x86.addcarry.{32,64}` and `llvm.x86.subborrow.{32,64}`: the generic carry operation,
/// whose carry in is the byte's being nonzero and whose carry out becomes a byte again, in the
/// byte-first pair the intrinsic returns (Python's `_lower_x86_carry`).
fn lower_x86_carry(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let view = matchers::call_view(cx.context, operation).expect("a call");
    if !view.bundles.is_empty() {
        return false;
    }
    let return_type = match view.function_type {
        crate::mir::Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Function { result, .. } => Some(*result),
            _ => None,
        },
        _ => None,
    };
    let name = cx.callee_name(operation).unwrap_or_default();
    let (opcode, bits) = match name.as_str() {
        "llvm.x86.addcarry.32" => (GenericOp::AddCarry, 32),
        "llvm.x86.addcarry.64" => (GenericOp::AddCarry, 64),
        "llvm.x86.subborrow.32" => (GenericOp::SubBorrow, 32),
        "llvm.x86.subborrow.64" => (GenericOp::SubBorrow, 64),
        _ => unreachable!("an x86 carry intrinsic"),
    };
    let word_type = LlvmType::Integer(bits);
    let byte = LlvmType::Integer(8);
    let bit = LlvmType::Integer(1);
    let pair_type = LlvmType::Struct {
        fields: vec![byte.clone(), word_type.clone()],
        packed: false,
    };
    let arguments = cx.call_arguments(operation);
    let types: Vec<LlvmType> = arguments.iter().map(|&a| cx.value_type(a)).collect();
    if return_type.as_ref() != Some(&pair_type)
        || types != [byte.clone(), word_type.clone(), word_type.clone()]
    {
        panic!("Invalid signature for {name}");
    }
    let (carry, lhs, rhs) = (arguments[0], arguments[1], arguments[2]);
    let block = cx.block_of(operation);
    let zero = build_iconst(cx.context, cx.function, byte.clone(), 0);
    let carry_in = cx.build_value(
        block,
        GenericOp::Icmp,
        &bit,
        &[carry, zero],
        crate::mir::generic::Compare::new(crate::mir::generic::Predicate::Ne),
    );
    let [word, carry_out] = build_values(
        cx.context,
        block,
        opcode,
        [&word_type, &bit],
        &[lhs, rhs, carry_in],
        Plain,
    )[..] else {
        unreachable!("a word and its carry")
    };
    let flag = cx.build_value(block, GenericOp::Zext, &byte, &[carry_out], Cast::new());
    let result = cx.result(operation);
    for using in cx.context.value(result).uses().to_vec() {
        let crate::ir::OperandOwner::Operation(reader) = cx.context.operand(using).owner else {
            continue;
        };
        if cx.context.opcode(reader) != GenericOp::ExtractValue.id() {
            continue;
        }
        let GenericProps::Indices(indices) = matchers::generic(cx.context, reader) else {
            panic!("an extractvalue's indices");
        };
        let [index] = indices.indices[..] else {
            panic!("an extractvalue of one index");
        };
        // Name neither replacement after a projection: several projections can read the same
        // field in any use-list order.
        let replacement = if index == 0 { flag } else { word };
        let read = cx.result(reader);
        cx.context.replace_uses_with(read, Some(replacement));
        cx.context.invalidate_operation(reader);
    }
    if cx.context.value(result).uses().is_empty() {
        replace_pure(cx.context, operation, word);
        return true;
    }
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[poison, flag],
        Indices::new(vec![0]),
    );
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[pair, word],
        Indices::new(vec![1]),
    );
    replace_pure(cx.context, operation, pair);
    true
}

fn rule_lower_x86_carry() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_LOWER_X86_CARRY", lower_x86_carry).on_callees(&[
        "llvm.x86.addcarry.32",
        "llvm.x86.addcarry.64",
        "llvm.x86.subborrow.32",
        "llvm.x86.subborrow.64",
    ])
}

/// The widths `with_overflow()` of `select/intrinsics.rs` selects an instruction for, whose flags
/// say whether the result overflowed.
fn overflow_widths(kind: &str) -> &'static [u32] {
    match kind {
        "add" | "sub" => &[8, 16, 32, 64],
        "smul" => &[16, 32, 64],
        _ => &[32, 64],
    }
}

/// `llvm.{kind}.with.overflow` of a native width: the result and the overflow bit (Python's
/// `_native_multiply_with_overflow`).
fn native_multiply_with_overflow(
    cx: &mut RewriteContext<'_, GenericExtra>,
    block: crate::ir::BlockId,
    kind: &str,
    ty: &LlvmType,
    first: ValueId,
    second: ValueId,
) -> (ValueId, ValueId) {
    let LlvmType::Integer(bits) = ty else {
        panic!("an integer type");
    };
    let flag = LlvmType::Integer(1);
    let pair_type = LlvmType::Struct {
        fields: vec![ty.clone(), flag.clone()],
        packed: false,
    };
    let signature = LlvmType::Function {
        result: Box::new(pair_type.clone()),
        parameters: vec![ty.clone(), ty.clone()],
        variadic: false,
    };
    let mut fields = Fields::new().function_type(&signature).num_arguments(2);
    fields.set("callee_name", format!("llvm.{kind}.with.overflow.i{bits}"));
    fields.set(
        "attributes",
        crate::isel::call_state::unordered_attributes(),
    );
    let properties =
        build_call_properties(GenericOp::BuiltinCall, fields, None).expect("a builtin call");
    let call = build(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        &[first, second],
        properties,
    );
    let pair = cx.context.add_result(call, (&pair_type).result_type());
    let result = cx.build_value(
        block,
        GenericOp::ExtractValue,
        ty,
        &[pair],
        Indices::new(vec![0]),
    );
    let overflow = cx.build_value(
        block,
        GenericOp::ExtractValue,
        &flag,
        &[pair],
        Indices::new(vec![1]),
    );
    (result, overflow)
}

/// `llvm.{s,u}{add,sub,mul}.with.overflow` of a width without an instruction that reports the
/// overflow in its flags, such as i4, which clang makes of a switch on a narrow field, or an i8
/// multiplication: the arithmetic in a wider type. It overflowed if the carrier overflows or
/// extending the narrowed result does not give the wide one (Python's
/// `_widen_overflow_arithmetic`).
fn widen_overflow_arithmetic(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> bool {
    let Some(name) = cx.callee_name(operation) else {
        return false;
    };
    let kind = name
        .strip_prefix("llvm.")
        .and_then(|rest| rest.split('.').next())
        .unwrap_or("")
        .to_string();
    let (signed, arithmetic) = (kind.starts_with('s'), kind.get(1..).unwrap_or(""));
    let op = match arithmetic {
        "add" => GenericOp::Add,
        "sub" => GenericOp::Sub,
        "mul" => GenericOp::Mul,
        _ => return false,
    };
    let pair_type = cx.value_type(cx.result(operation));
    let LlvmType::Struct { fields, .. } = &pair_type else {
        return false;
    };
    let [LlvmType::Integer(bits), _] = fields.as_slice() else {
        return false;
    };
    let (ty, bits) = (LlvmType::Integer(*bits), *bits);
    let supported = overflow_widths(if arithmetic == "mul" {
        &kind
    } else {
        arithmetic
    });
    if supported.contains(&bits) {
        return false;
    }
    // A sum or difference needs one more bit, a product twice as many.
    let needed = if arithmetic == "mul" {
        2 * bits
    } else {
        bits + 1
    };
    let wide_bits = [8, 16, 32, 64].into_iter().find(|&n| n >= needed);
    if wide_bits.is_none() && !(arithmetic == "mul" && bits < 64) {
        return false;
    }
    let wide = LlvmType::Integer(wide_bits.unwrap_or(64));
    let extend = if signed {
        GenericOp::Sext
    } else {
        GenericOp::Zext
    };
    let block = cx.block_of(operation);
    let arguments = cx.call_arguments(operation);
    let first = cx.build_value(block, extend, &wide, &[arguments[0]], Cast::new());
    let second = cx.build_value(block, extend, &wide, &[arguments[1]], Cast::new());
    let (result, carrier_overflow) = if wide_bits.is_none() {
        let (result, overflow) =
            native_multiply_with_overflow(cx, block, &kind, &wide, first, second);
        (result, Some(overflow))
    } else {
        let result = cx.build_value(block, op, &wide, &[first, second], BinOp::new());
        (result, None)
    };
    let (narrow, overflow) =
        narrow_overflow_result(cx, block, &ty, result, carrier_overflow, extend);
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[poison, narrow],
        Indices::new(vec![0]),
    );
    let pair = cx.build_value(
        block,
        GenericOp::InsertValue,
        &pair_type,
        &[pair, overflow],
        Indices::new(vec![1]),
    );
    let input = crate::mir::state::input_state(cx.context, operation);
    let results = cx.context.operation(operation).results().to_vec();
    for result in results {
        let replacement = if cx.context.value(result).ty == crate::mir::Type::State {
            input
        } else {
            pair
        };
        cx.context.replace_uses_with(result, Some(replacement));
    }
    cx.context.invalidate_operation(operation);
    true
}

fn rule_widen_overflow_arithmetic() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_WIDEN_OVERFLOW_ARITHMETIC", widen_overflow_arithmetic).on_callee_prefixes(
        &[
            "llvm.sadd.with.overflow.",
            "llvm.ssub.with.overflow.",
            "llvm.smul.with.overflow.",
            "llvm.uadd.with.overflow.",
            "llvm.usub.with.overflow.",
            "llvm.umul.with.overflow.",
        ],
    )
}

/// With BMI2 the 8 to 64 bit forms stay for `pdep`/`pext`; the rest expand.
fn lower_deposit_extract(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    bmi2: bool,
) -> bool {
    let name = matchers::builtin_record(cx.context, operation)
        .map(|r| r.callee_name.clone())
        .unwrap_or_default();
    if bmi2
        && let LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) = cx.value_type(cx.result(operation))
        && name.ends_with(format!(".i{bits}"))
    {
        return false;
    }
    expand_intrinsic(cx, operation, expand_deposit_extract)
}

/// The largest value below one half, by lane width: added with the sign of the argument before
/// truncating, it rounds halfway cases away from zero and nothing else up.
fn below_half(bits: u32) -> u64 {
    if bits == 32 {
        0x3EFF_FFFF
    } else {
        0x3FDF_FFFF_FFFF_FFFF
    }
}

/// Expand a call to `llvm.round`. Float or double, or vectors of them, follow LLVM's x86
/// LowerFROUND with SSE4.1: `trunc(x + copysign(0.5 - ulp, x))`, the call retargeted to
/// `llvm.trunc`, `roundsd`/`roundpd` with immediate 11. Scalars take the sign through
/// `FloatSign`/`FloatOr` in an XMM register; vectors through integer `and`/`or`, which vector
/// legalization keeps packed.
pub fn expand_round<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    sse41: bool,
) -> bool {
    if !sse41
        || !matchers::call_view(cx.context, operation)
            .expect("a call")
            .bundles
            .is_empty()
    {
        return false;
    }
    let Some(name) = cx.callee_name(operation) else {
        return false;
    };
    let parts: Vec<&str> = name.split('.').collect();
    if parts.len() != 3 || parts[..2] != ["llvm", "round"] {
        return false;
    }
    let function_type =
        match matchers::call_view(cx.context, operation).and_then(|v| match v.function_type {
            crate::mir::Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
            _ => None,
        }) {
            Some(ty) => ty,
            None => return false,
        };
    let LlvmType::Function { result, .. } = &function_type else {
        return false;
    };
    let ty = (**result).clone();
    let element = ty.scalar().clone();
    let arguments = cx.call_arguments(operation);
    if !is_float_or_double(&element) || arguments.len() != 1 || cx.value_type(arguments[0]) != ty {
        return false;
    }
    let x = arguments[0];
    let bits: u32 = if element == LlvmType::Float { 32 } else { 64 };
    let sign = BigInt::from(1) << (bits - 1);
    let offset = if let LlvmType::Vector {
        count, scalable, ..
    } = &ty
    {
        let integer = LlvmType::Vector {
            count: *count,
            scalable: *scalable,
            element: Box::new(LlvmType::Integer(bits)),
        };
        let splat_of = |cx: &mut RewriteContext<'_, X>, value: BigInt| {
            let signed = if value.clone() >> (bits - 1) == BigInt::from(1) {
                value - (BigInt::from(1) << bits)
            } else {
                value
            };
            let LlvmType::Vector { count, .. } = &integer else {
                unreachable!()
            };
            let lanes: Vec<String> = (0..*count).map(|_| format!("i{bits} {signed}")).collect();
            build_constant(
                cx.context,
                cx.function,
                &Const::Text(integer.clone(), format!("<{}>", lanes.join(", "))),
            )
        };
        let pattern = cx.build_value(
            cx.block_of(operation),
            GenericOp::Bitcast,
            &integer,
            &[x],
            Cast::new(),
        );
        let sign_mask = splat_of(cx, sign);
        let sign_bits = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &integer,
            &[pattern, sign_mask],
            BinOp::new(),
        );
        let half_mask = splat_of(cx, BigInt::from(below_half(bits)));
        let offset_bits = cx.build_value(
            cx.block_of(operation),
            GenericOp::Or,
            &integer,
            &[sign_bits, half_mask],
            BinOp::new(),
        );

        cx.build_value(
            cx.block_of(operation),
            GenericOp::Bitcast,
            &ty,
            &[offset_bits],
            Cast::new(),
        )
    } else {
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign));
        let block = cx.block_of(operation);
        let sign_bit = cx.build_value(block, X86Op::FloatSign, &ty, &[x, mask], Plain);
        let half = build_constant(
            cx.context,
            cx.function,
            &float_const(&ty, BigInt::from(below_half(bits))),
        );
        cx.build_value(block, X86Op::FloatOr, &ty, &[sign_bit, half], Plain)
    };
    let total = cx.build_value(
        cx.block_of(operation),
        GenericOp::Fadd,
        &ty,
        &[x, offset],
        BinOp::new(),
    );
    let target = format!("llvm.trunc.{}", parts[2]);
    cx.declare_function(&target, &function_type);
    if let Some(props) = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(operation)
        && let GenericProps::BuiltinCall(call) = &mut props.generic
    {
        call.callee_name = target.into();
    }
    builder::set_operand(cx.context, operation, 0, total);
    true
}

fn rule_expand_round(sse41: bool) -> RewriteRule<GenericExtra> {
    RewriteRule::new("rewrite_round", move |cx, op| expand_round(cx, op, sse41))
        .on_callee_prefixes(&["llvm.round."])
}

/// `(offset, bytes)` of the power-of-two pieces of `size` bytes, largest first, as LLVM splits a
/// load or store of a size no register access has.
fn byte_pieces(size: u32) -> Vec<(u32, u32)> {
    let (mut pieces, mut offset) = (Vec::new(), 0);
    for piece in [8, 4, 2, 1] {
        while size - offset >= piece {
            pieces.push((offset, piece));
            offset += piece;
        }
    }
    pieces
}

fn gcd_u64(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd_u64(b, a % b) }
}

/// Follow insertions that cover a leaf before extracting it (Python's `_aggregate_leaf`).
fn aggregate_leaf<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    mut value: ValueId,
    ty: &LlvmType,
    mut indices: Vec<i64>,
) -> ValueId {
    while let Some(insertion) = matchers::defining_op(cx.context, value)
        .filter(|&op| cx.context.try_opcode(op) == Some(GenericOp::InsertValue.id()))
    {
        let inputs = matchers::data_inputs(cx.context, insertion);
        let (prior, member) = (inputs[0], inputs[1]);
        let GenericProps::Indices(record) = matchers::generic(cx.context, insertion) else {
            panic!("an insertvalue's indices");
        };
        let path = record.indices.clone();
        if path == indices {
            return member;
        }
        if indices.starts_with(&path) {
            value = member;
            indices = indices[path.len()..].to_vec();
        } else {
            value = prior;
        }
    }
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::ExtractValue,
        ty,
        &[value],
        Indices::new(indices),
    )
}

/// The member types of `ty` with their offsets, if it is a structure or an array.
fn aggregate_fields<X>(cx: &RewriteContext<'_, X>, ty: &LlvmType) -> Option<Vec<(LlvmType, u64)>> {
    let mut body = ty.clone();
    if let LlvmType::Named(_) = ty {
        let llvm = ty.to_llvm()?;
        let (types, resolved) = cx.layout.resolve_named(&llvm.types, llvm.get()).ok()?;
        body = LlvmType::from_llvm_in_layout(&cx.layout, types, resolved)?;
    }
    match &body {
        LlvmType::Struct { fields, .. } => {
            let llvm = ty.to_llvm().expect("a sized type");
            let offsets = cx
                .layout
                .struct_layout(&llvm.types, llvm.get())
                .expect("a struct layout")
                .field_offsets;
            Some(fields.iter().cloned().zip(offsets).collect())
        }
        LlvmType::Array { count, element } => {
            let element_llvm = element.to_llvm().expect("a sized type");
            let stride = cx
                .layout
                .alloc_size(&element_llvm.types, element_llvm.get())
                .expect("a size");
            Some(
                (0..*count)
                    .map(|index| ((**element).clone(), index * stride))
                    .collect(),
            )
        }
        _ => None,
    }
}

/// Store aggregate members in layout order, with a single serial state chain (Python's
/// `_split_volatile_aggregate_store`).
fn split_volatile_aggregate_store<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> bool {
    let GenericProps::Store(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if !properties.volatile || properties.ordering.is_some() {
        return false;
    }
    let align = if properties.align == 0 {
        1
    } else {
        properties.align as u64
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    let (value, address) = (inputs[0], inputs[1]);
    let value_type = cx.value_type(value);
    if aggregate_fields(cx, &value_type).is_none() {
        return false;
    }
    let mut members: Vec<(LlvmType, u64, Vec<i64>)> = vec![(value_type, 0, Vec::new())];
    let mut state = crate::mir::state::input_state(cx.context, operation);
    while let Some((ty, offset, indices)) = members.pop() {
        let Some(fields) = aggregate_fields(cx, &ty) else {
            let member = aggregate_leaf(cx, operation, value, &ty, indices);
            let piece_address = if offset == 0 {
                address
            } else {
                let pointer = cx.value_type(address);
                let amount = build_iconst(cx.context, cx.function, LlvmType::Integer(64), offset);
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::PtrAdd,
                    &pointer,
                    &[address, amount],
                    Plain,
                )
            };
            let record = crate::mir::generic::piece_properties(
                cx.context,
                GenericOp::Store,
                operation,
                Fields::new().align(gcd_u64(align, offset) as i64),
            )
            .expect("a store record");
            let block = cx.block_of(operation);
            state = build_values(
                cx.context,
                block,
                GenericOp::Store,
                [crate::mir::Type::State],
                &[member, piece_address, state],
                record,
            )[0];
            continue;
        };
        for (index, (member_type, displacement)) in fields.into_iter().enumerate().rev() {
            let mut path = indices.clone();
            path.push(index as i64);
            members.push((member_type, offset + displacement, path));
        }
    }
    let result = cx.context.operation(operation).results()[0];
    cx.context.replace_uses_with(result, Some(state));
    cx.context.invalidate_operation(operation);
    true
}

pub fn rule_split_volatile_aggregate_store<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new(
        "R_SPLIT_VOLATILE_AGGREGATE_STORE",
        split_volatile_aggregate_store::<X>,
    )
    .on_operations(&[GenericOp::Store])
}

/// A load or store of an integer of 17 to 63 bits other than 32, which no x86 instruction
/// accesses, as power-of-two pieces of its store size in the state chain, as LLVM legalizes it: a
/// load joins its pieces with zero extensions, shifts and ors, a store shifts its value down for
/// each. A width of no whole bytes goes through the integer of its store size: the load truncates
/// to it, the store zero-extends from it. A store of whole bytes that reads a truncation shifts
/// the truncated integer itself.
fn split_odd_memory(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let loading = cx.context.opcode(operation) == GenericOp::Load.id();
    let operands = cx.context.operation(operation).operands().to_vec();
    let original_value = if loading {
        cx.result(operation)
    } else {
        matchers::operand_value(cx.context, operands[0])
    };
    let LlvmType::Integer(original_bits) = cx.value_type(original_value) else {
        return false;
    };
    if !(16 < original_bits && original_bits < 64) || original_bits == 32 {
        return false;
    }
    let (volatile, ordering, align) = match matchers::generic(cx.context, operation) {
        GenericProps::Load(r) => (r.volatile, r.ordering.is_some(), r.align),
        GenericProps::Store(r) => (r.volatile, r.ordering.is_some(), r.align),
        _ => return false,
    };
    if volatile || ordering {
        panic!("Volatile or atomic i{original_bits} access is not split");
    }
    let typ = LlvmType::Integer(original_bits.div_ceil(8) * 8);
    let original = LlvmType::Integer(original_bits);
    let align = if align == 0 { 1 } else { align } as u64;
    let address = matchers::operand_value(cx.context, operands[if loading { 0 } else { 1 }]);
    let mut state = matchers::operand_value(cx.context, *operands.last().expect("a state operand"));
    let LlvmType::Integer(typ_bits) = typ else {
        unreachable!()
    };
    let mut stored_value = if loading || typ == original {
        original_value
    } else {
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &typ,
            &[original_value],
            Cast::new(),
        )
    };
    let mut stored_type = typ.clone();
    if !loading
        && typ == original
        && matchers::matches(cx.context, stored_value, &[GenericOp::Trunc])
    {
        let trunc = matchers::defining_op(cx.context, stored_value).expect("a truncation");
        let source = matchers::operand_value(cx.context, cx.context.operation(trunc).operands()[0]);
        let source_type = cx.value_type(source);
        if matches!(source_type, LlvmType::Integer(32 | 64)) {
            // Each piece truncates the shifted value before storing it. All bits it reads are
            // already below the original truncation.
            stored_value = source;
            stored_type = source_type;
        }
    }
    let pointer = cx.value_type(address);
    let mut value: Option<ValueId> = None;
    for (offset, size) in byte_pieces(typ_bits / 8) {
        let piece_type = LlvmType::Integer(size * 8);
        let piece_address = if offset == 0 {
            address
        } else {
            let offset = build_iconst(cx.context, cx.function, LlvmType::Integer(64), offset);
            cx.build_value(
                cx.block_of(operation),
                GenericOp::PtrAdd,
                &pointer,
                &[address, offset],
                Plain,
            )
        };
        let piece_align = if offset != 0 {
            gcd_u64(align, u64::from(offset))
        } else {
            align
        } as i64;
        let block = cx.block_of(operation);
        if loading {
            let [piece, after] = build_values(
                cx.context,
                block,
                GenericOp::Load,
                [(&piece_type).result_type(), crate::mir::Type::State],
                &[piece_address, state],
                Load {
                    align: piece_align,
                    ..Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            state = after;
            let mut part = cx.build_value(
                cx.block_of(operation),
                GenericOp::Zext,
                &typ,
                &[piece],
                Cast::new(),
            );
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &typ, offset * 8);
                part = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Shl,
                    &typ,
                    &[part, amount],
                    BinOp::new(),
                );
            }
            value = Some(match value {
                None => part,
                Some(v) => cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Or,
                    &typ,
                    &[v, part],
                    BinOp::new(),
                ),
            });
        } else {
            let mut stored = stored_value;
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &stored_type, offset * 8);
                stored = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Lshr,
                    &stored_type,
                    &[stored, amount],
                    BinOp::new(),
                );
            }
            stored = cx.build_value(
                cx.block_of(operation),
                GenericOp::Trunc,
                &piece_type,
                &[stored],
                Cast::new(),
            );
            state = build_values(
                cx.context,
                block,
                GenericOp::Store,
                [crate::mir::Type::State],
                &[stored, piece_address, state],
                crate::mir::generic::Store {
                    align: piece_align,
                    ..crate::mir::generic::Store::new()
                },
            )[0];
        }
    }
    if let Some(v) = value.filter(|_| typ != original) {
        value = Some(cx.build_value(
            cx.block_of(operation),
            GenericOp::Trunc,
            &original,
            &[v],
            Cast::new(),
        ));
    }
    let results = cx.context.operation(operation).results().to_vec();
    for result in results {
        if cx.context.value(result).ty == crate::mir::Type::State {
            cx.context.replace_uses_with(result, Some(state));
        } else {
            cx.context.replace_uses_with(result, value);
        }
    }
    cx.context.invalidate_operation(operation);
    true
}

fn rule_split_odd_memory() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SPLIT_ODD_MEMORY", split_odd_memory)
        .on_operations(&[GenericOp::Load, GenericOp::Store])
}

/// Order atomic float accesses as bitwise integer accesses of the same width.
fn integer_atomic_float(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let properties = matchers::generic(cx.context, operation);
    let ordered = match properties {
        GenericProps::Load(r) => r.ordering.is_some(),
        GenericProps::Store(r) => r.ordering.is_some(),
        _ => false,
    };
    if !ordered {
        return false;
    }
    let properties = properties.clone();
    let load = cx.context.opcode(operation) == GenericOp::Load.id();
    let inputs = matchers::data_inputs(cx.context, operation);
    let ty = cx.value_type(if load {
        cx.result(operation)
    } else {
        inputs[0]
    });
    let carrier = match ty {
        LlvmType::Float => LlvmType::Integer(32),
        LlvmType::Double => LlvmType::Integer(64),
        _ => return false,
    };
    let block = cx.block_of(operation);
    let state = crate::mir::state::input_state(cx.context, operation);
    let outgoing = if load {
        let mut operands = inputs.clone();
        operands.push(state);
        let [bits, outgoing] = build_values(
            cx.context,
            block,
            GenericOp::Load,
            [(&carrier).result_type(), crate::mir::Type::State],
            &operands,
            properties,
        )[..] else {
            unreachable!("a load's value and state")
        };
        let value = cx.build_value(block, GenericOp::Bitcast, &ty, &[bits], Cast::new());
        let result = cx.result(operation);
        cx.context.replace_uses_with(result, Some(value));
        outgoing
    } else {
        let (source, address) = (inputs[0], inputs[1]);
        let bits = cx.build_value(block, GenericOp::Bitcast, &carrier, &[source], Cast::new());
        build_values(
            cx.context,
            block,
            GenericOp::Store,
            [crate::mir::Type::State],
            &[bits, address, state],
            properties,
        )[0]
    };
    let last = *cx
        .context
        .operation(operation)
        .results()
        .last()
        .expect("a state result");
    cx.context.replace_uses_with(last, Some(outgoing));
    cx.context.invalidate_operation(operation);
    true
}

fn rule_integer_atomic_float() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_INTEGER_ATOMIC_FLOAT", integer_atomic_float)
        .on_operations(&[GenericOp::Load, GenericOp::Store])
}

/// A `select` of structs selects member by member, as SelectionDAG splits it: an extractvalue of
/// each side and a select for each member, the struct built again with insertvalue, which
/// simplification folds into the extractvalues that read it.
fn split_struct_select(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Struct { fields, .. } = ty.clone() else {
        return false;
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    let (condition, chosen, other) = (inputs[0], inputs[1], inputs[2]);
    // The poison the members go into is made where the first goes in, as it was when the builder
    // defined constant operands.
    let block = cx.block_of(operation);
    let mut result: Option<ValueId> = None;
    for (index, member) in fields.iter().enumerate() {
        let mut sides = Vec::new();
        for side in [chosen, other] {
            let extract = cx.build_value(
                block,
                GenericOp::ExtractValue,
                member,
                &[side],
                Indices::new(vec![index as i64]),
            );
            sides.push(extract);
        }
        // Each member's select is a piece of this one: its probabilities, mark and flags describe
        // the same condition.
        let properties = matchers::generic(cx.context, operation).clone();
        let picked = cx.build_value(
            block,
            GenericOp::Select,
            member,
            &[condition, sides[0], sides[1]],
            properties,
        );
        let base = match result {
            Some(value) => value,
            None => build_poison(cx.context, cx.function, &ty),
        };
        let insert = cx.build_value(
            block,
            GenericOp::InsertValue,
            &ty,
            &[base, picked],
            Indices::new(vec![index as i64]),
        );
        result = Some(insert);
    }
    let result = result.unwrap_or_else(|| build_poison(cx.context, cx.function, &ty));
    replace_pure(cx.context, operation, result);
    true
}

fn rule_split_struct_select() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SPLIT_STRUCT_SELECT", split_struct_select)
        .on_operations(&[GenericOp::Select])
}

/// The TLS model to access `variable` with, as LLVM's TargetMachine::getTLSModel(): code for a
/// shared library cannot know the offset of a variable from the thread pointer, only its offset in
/// the module's block if the variable is in this module (`dso_local`); an executable can have the
/// offset of its own variables as a constant and that of the others from the GOT. A model the IR
/// asks for wins where it is more specific. The models are ranked as LLVM numbers them.
fn tls_model(
    cx: &RewriteContext<'_, GenericExtra>,
    thread_local: crate::ir::ValueId,
    variable: &[u8],
    shared_library: bool,
) -> u8 {
    use crate::llvm_ir::ThreadLocalMode;
    let mut declared = 1u8;
    // A variable the module's data does not define has the attributes of the operation itself.
    let mut local = matchers::global_declares_dso_local(cx.context, thread_local);
    if let Some(DataValue::Enum(name)) =
        matchers::source(cx.context, thread_local).and_then(|s| s.attributes.get("tls"))
    {
        declared = match name.rsplit('.').next() {
            Some("local_dynamic") => 2,
            Some("initial_exec") => 3,
            Some("local_exec") => 4,
            _ => 1,
        };
    }
    if let Some(data) = cx.data.as_ref()
        && let Some(value) = data.named_global(variable)
        && let Ok(crate::llvm_ir::ValueKind::Global(id)) = data.value(value).map(|v| v.kind)
        && let Ok(global) = data.global(id)
    {
        local = global.properties().dso_local || global.properties().implicit_dso_local();
        declared = match global.properties().thread_local {
            Some(ThreadLocalMode::GeneralDynamic) | None => 1,
            Some(ThreadLocalMode::LocalDynamic) => 2,
            Some(ThreadLocalMode::InitialExec) => 3,
            Some(ThreadLocalMode::LocalExec) => 4,
        };
    }
    let model = match (shared_library, local) {
        (true, true) => 2,
        (true, false) => 1,
        (false, true) => 4,
        (false, false) => 3,
    };
    declared.max(model)
}

fn tls_model_name(model: u8) -> &'static str {
    match model {
        1 => "g.tls.general_dynamic",
        2 => "g.tls.local_dynamic",
        3 => "g.tls.initial_exec",
        _ => "g.tls.local_exec",
    }
}

/// A constant expression names a thread-local variable as any global; its address is a
/// thread-local operation like the one `llvm2mir` makes of the variable's uses.
fn retag_thread_local(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let value = cx.result(operation);
    let Some(source) = matchers::source(cx.context, value) else {
        return false;
    };
    let (crate::mir::DataValue::Symbol(name) | crate::mir::DataValue::TypedSymbol(_, name)) =
        &source.payload
    else {
        return false;
    };
    let Some(data) = cx.data.as_ref() else {
        return false;
    };
    let is_thread_local = data
        .named_global(name.as_bytes())
        .and_then(|value| data.value(value).ok().map(|v| v.kind))
        .is_some_and(|kind| {
            matches!(kind, crate::llvm_ir::ValueKind::Global(id)
                if data.global(id).is_ok_and(|g| g.properties().thread_local.is_some()))
        });
    if !is_thread_local {
        return false;
    }
    cx.context
        .set_operation_name(operation, GenericOp::ThreadLocal.id());
    true
}

/// Replace a thread-local address by the operations that compute it in its TLS model (Python's
/// `x86/isel/thread_local.py`).
fn lower_thread_local(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    policy: &X86Policy,
    module_base: &std::cell::RefCell<Option<crate::bytes::ByteString>>,
) -> bool {
    use crate::mir::x86_ops::X86Op;
    let value = cx.result(operation);
    let variable = matchers::thread_local_variable(cx.context, value)
        .expect("a thread-local variable")
        .clone();
    let ty = cx.value_type(value);
    let LlvmType::Pointer { address_space } = ty else {
        panic!("a pointer")
    };
    if address_space != 0 {
        panic!(
            "Thread-local @{} outside address space 0",
            variable.escaped()
        );
    }
    let symbol = || DataValue::String(variable.clone());
    let i64_type = LlvmType::Integer(64);
    let x86 = |cx: &mut RewriteContext<'_, GenericExtra>,
               op: X86Op,
               ty: &LlvmType,
               attributes: Vec<(&str, DataValue)>| {
        let properties: GenericProps = crate::mir::generic::LlvmSource {
            payload: DataValue::Null,
            attributes: attributes
                .into_iter()
                .map(|(key, value)| (key.to_string(), value))
                .collect(),
        }
        .into();
        let block = cx.block_of(operation);
        cx.build_value(block, op, ty, &[], properties)
    };
    let expanded = match policy.object_format {
        crate::x86::policy::ObjectFormat::MachO => {
            x86(cx, X86Op::TlvAddress, &ty, vec![("symbol", symbol())])
        }
        crate::x86::policy::ObjectFormat::Elf => {
            let model = tls_model(cx, value, &variable, policy.shared_library);
            if model == 1 {
                if policy.tls_descriptors {
                    // The descriptor call returns the offset from the thread pointer.
                    let base = thread_pointer(cx, operation, &ty, policy);
                    let offset = x86(
                        cx,
                        X86Op::TlsDescriptor,
                        &i64_type,
                        vec![("symbol", symbol())],
                    );
                    cx.build_value(
                        cx.block_of(operation),
                        GenericOp::PtrAdd,
                        &ty,
                        &[base, offset],
                        Plain,
                    )
                } else {
                    x86(cx, X86Op::TlsAddress, &ty, vec![("symbol", symbol())])
                }
            } else {
                let descriptor = model == 2 && policy.tls_descriptors;
                let base = if model == 2 && !descriptor {
                    // Any variable of the module names its block; using one for the whole
                    // function lets CSE share the call.
                    let name = module_base
                        .borrow_mut()
                        .get_or_insert_with(|| variable.clone())
                        .clone();
                    x86(
                        cx,
                        X86Op::TlsModuleBase,
                        &ty,
                        vec![("symbol", DataValue::String(name))],
                    )
                } else {
                    thread_pointer(cx, operation, &ty, policy)
                };
                let mut offset = x86(
                    cx,
                    X86Op::TlsOffset,
                    &i64_type,
                    vec![
                        ("model", DataValue::Enum(tls_model_name(model).into())),
                        ("symbol", symbol()),
                    ],
                );
                if descriptor {
                    // The offset of the module's block plus that of the variable in it: the
                    // address matcher opens one term at a time and needs each step to fit an
                    // address.
                    let block = x86(
                        cx,
                        X86Op::TlsDescriptor,
                        &i64_type,
                        vec![("symbol", DataValue::String("_TLS_MODULE_BASE_".into()))],
                    );
                    let at = cx.block_of(operation);
                    offset = cx.build_value(
                        at,
                        GenericOp::Add,
                        &i64_type,
                        &[block, offset],
                        BinOp::new(),
                    );
                }

                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::PtrAdd,
                    &ty,
                    &[base, offset],
                    Plain,
                )
            }
        }
        format => panic!("No thread-local variables for {format:?}"),
    };
    replace_pure(cx.context, operation, expanded);
    true
}

/// Make `llvm.thread.pointer` the thread pointer that the access sequences start from, which
/// addresses fold into `%fs:` alike (Python's `_lower_thread_pointer`).
fn lower_thread_pointer(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    policy: &X86Policy,
) -> bool {
    if policy.object_format != crate::x86::policy::ObjectFormat::Elf {
        crate::raise::value_error(format!("No thread pointer for {:?}", policy.object_format));
    }
    let ty = cx.value_type(cx.result(operation));
    let pointer = thread_pointer(cx, operation, &ty, policy);
    replace_pure(cx.context, operation, pointer);
    true
}

/// The thread pointer, of the pointer type `ty`.
fn thread_pointer(
    cx: &mut RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    ty: &LlvmType,
    policy: &X86Policy,
) -> crate::ir::ValueId {
    let properties: GenericProps = crate::mir::generic::LlvmSource {
        payload: DataValue::Null,
        attributes: [(
            "segment".to_string(),
            DataValue::Bool(policy.thread_pointer_segment),
        )]
        .into_iter()
        .collect(),
    }
    .into();
    let block = cx.block_of(operation);
    cx.build_value(
        block,
        crate::mir::x86_ops::X86Op::ThreadPointer,
        ty,
        &[],
        properties,
    )
}

/// The type ID of each type info the landing pads of the function catch or filter: its position,
/// from 1, in their first appearance, the pads in the order of the blocks and each one's clauses
/// from the last, as LLVM's addLandingPadInfo() and MachineFunction::getTypeIDFor() number them
/// (Python's `exception_type_ids()` in mir/exceptions.py). `llvm.eh.typeid.for` is that number,
/// and the type table of the LSDA follows it. A catch-all clause catches null, which takes a
/// number too.
fn exception_type_ids(
    cx: &RewriteContext<'_, GenericExtra>,
) -> Vec<Option<crate::bytes::ByteString>> {
    exception_type_ids_of(cx.context, &cx.blocks())
}

/// [`exception_type_ids`] of the function with `blocks`.
pub(crate) fn exception_type_ids_of(
    context: &crate::mir::Context,
    blocks: &[crate::ir::BlockId],
) -> Vec<Option<crate::bytes::ByteString>> {
    let mut ids: Vec<Option<crate::bytes::ByteString>> = Vec::new();
    for &block in blocks {
        let Some(actions) = &context.block(block).properties.landing_pad_actions else {
            continue;
        };
        let clauses = crate::x86::emit::lsda::clause_type_infos(actions).unwrap_or_default();
        for infos in clauses.into_iter().rev() {
            for info in infos {
                if !ids.contains(&info) {
                    ids.push(info);
                }
            }
        }
    }
    ids
}

/// `llvm.eh.typeid.for` is the constant type ID of its type info, the selector value a landing
/// pad compares the unwinder's against.
fn lower_type_id(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let argument = cx.call_arguments(operation)[0];
    let info = matchers::global_symbol(cx.context, argument).cloned();
    let ids = exception_type_ids(cx);
    // A type info no landing pad names gets the next number, as in LLVM.
    let number = ids
        .iter()
        .position(|i| *i == info)
        .map_or(ids.len() + 1, |p| p + 1);
    let id = build_iconst(cx.context, cx.function, LlvmType::Integer(32), number);
    replace_pure(cx.context, operation, id);
    true
}

/// The registry of one function's lowering and generic rewrites: the lowering rules first where
/// both have rules for a key, then the generic rules.
pub fn x86_rewrites(policy: &X86Policy) -> Rewrites<GenericExtra> {
    let popcnt = policy.features.contains(FeaturePOPCNT);
    let bmi2 = policy.features.contains(super::features::FeatureBMI2);
    let fma = policy.features.contains(FeatureFMA);
    let libm_policy = policy.clone();
    let libm_prefixes: Vec<String> = {
        let mut names: Vec<&str> = LIBM.iter().chain(ROUNDING.iter()).copied().collect();
        names.sort();
        names.dedup();
        names
            .iter()
            .map(|n| format!("llvm.{n}."))
            .chain(["llvm.fma.".to_string()])
            .collect()
    };
    let libm_prefix_refs: Vec<&str> = libm_prefixes.iter().map(String::as_str).collect();
    let module_base: std::rc::Rc<std::cell::RefCell<Option<crate::bytes::ByteString>>> =
        Default::default();
    let thread_policy = policy.clone();
    let pointer_policy = policy.clone();
    let mut rules = vec![rule_lower_constant()];
    if fma {
        rules.push(
            RewriteRule::new("R_FORM_FMA", form_native_fma)
                .on_callees(&["llvm.fmuladd.f32", "llvm.fmuladd.f64"])
                .on_callee_prefixes(&["llvm.fma.", "llvm.fmuladd.v"]),
        );
    }
    rules.push(
        RewriteRule::new("R_FOLD_FMA_NEGATIONS", fold_fma_negations)
            .on_operations(&[GenericOp::Fma]),
    );
    rules.extend([
        rule_expand_round(policy.features.contains(FeatureSSE41)),
        RewriteRule::new("lower_libm_call", move |cx, op| {
            lower_libm_call(cx, op, &libm_policy)
        })
        .on_callee_prefixes(&libm_prefix_refs),
        rule_lower_memory_call(),
        RewriteRule::new("lower_fmuladd", move |cx, op| lower_fmuladd(cx, op, fma))
            .on_callees(&["llvm.fmuladd.f32", "llvm.fmuladd.f64", "llvm.fmuladd.f80"])
            .on_callee_prefixes(&["llvm.fmuladd.v"]),
        RewriteRule::new("R_LOWER_MINMAX", lower_minmax).on_callee_prefixes(&[
            "llvm.smin.",
            "llvm.smax.",
            "llvm.umin.",
            "llvm.umax.",
        ]),
        RewriteRule::new(
            "R_EXPAND_I128_BIT_INTRINSIC",
            expansion_rule(crate::isel::wide_integers::expand_i128_bit_intrinsic),
        )
        .on_callee_prefixes(&[
            "llvm.ctlz.",
            "llvm.cttz.",
            "llvm.ctpop.",
            "llvm.bswap.",
            "llvm.bitreverse.",
        ]),
        RewriteRule::new(
            "R_EXPAND_SATURATING_CONVERSION",
            expansion_rule(expand_saturating_conversion),
        )
        .on_callee_prefixes(&["llvm.fptosi.sat.", "llvm.fptoui.sat."]),
        RewriteRule::new("R_LOWER_INTEGER_ROUNDING", lower_integer_rounding).on_callee_prefixes(&[
            "llvm.lrint.",
            "llvm.llrint.",
            "llvm.lround.",
            "llvm.llround.",
        ]),
        RewriteRule::new(
            "R_EXPAND_ODD_BIT_COUNT",
            expansion_rule(crate::isel::expand::expand_odd_bit_count),
        )
        .on_callee_prefixes(&["llvm.ctlz.", "llvm.cttz."]),
        rule_lower_x86_carry(),
        RewriteRule::new("lower_ctpop", move |cx, op| lower_ctpop(cx, op, popcnt))
            .on_callee_prefixes(&["llvm.ctpop."]),
        RewriteRule::new("lower_deposit_extract", move |cx, op| {
            lower_deposit_extract(cx, op, bmi2)
        })
        .on_callee_prefixes(&["llvm.pdep.", "llvm.pext."]),
        RewriteRule::new("R_EXPAND_BITREVERSE", expansion_rule(expand_odd_bitreverse))
            .on_callee_prefixes(&["llvm.bitreverse."]),
        RewriteRule::new(
            "R_EXPAND_SATURATING",
            expansion_rule(expand_integer_intrinsic),
        )
        .on_callee_prefixes(&[
            "llvm.uadd.sat.",
            "llvm.usub.sat.",
            "llvm.sadd.sat.",
            "llvm.ssub.sat.",
        ]),
        RewriteRule::new("R_EXPAND_ABS", expansion_rule(expand_abs_difference))
            .on_callee_prefixes(&["llvm.abs."]),
        RewriteRule::new(
            "R_EXPAND_THREE_WAY_COMPARE",
            expansion_rule(expand_three_way_compare),
        )
        .on_callee_prefixes(&["llvm.scmp.", "llvm.ucmp."]),
        RewriteRule::new("R_EXPAND_FUNNEL_SHIFT", expansion_rule(expand_funnel_shift))
            .on_callee_prefixes(&["llvm.fshl.", "llvm.fshr."]),
        RewriteRule::new("R_EXPAND_PTRMASK", expansion_rule(expand_ptrmask))
            .on_callees(&["llvm.ptrmask.p0.i64"]),
        RewriteRule::new("R_EXPAND_OVERFLOW", expand_overflow).on_callee_prefixes(&[
            "llvm.sadd.with.overflow.",
            "llvm.uadd.with.overflow.",
            "llvm.ssub.with.overflow.",
            "llvm.usub.with.overflow.",
            "llvm.smul.with.overflow.",
            "llvm.umul.with.overflow.",
        ]),
        RewriteRule::new("R_EXPAND_IS_FPCLASS", expansion_rule(expand_is_fpclass))
            .on_callees(&["llvm.is.fpclass.f32", "llvm.is.fpclass.f64"]),
        RewriteRule::new("R_EXPAND_INFINITY_COMPARE", expand_infinity_compare)
            .on_operations(&[GenericOp::Fcmp]),
        RewriteRule::new(
            "R_EXPAND_FLOAT_MINMAX",
            expansion_rule(crate::isel::expand::expand_float_minmax),
        )
        .on_callees(&crate::isel::expand::FLOAT_MINMAX_INTRINSICS),
        // Before the expansion, which would make their RMWs loops.
        crate::x86::atomic_rewrites::rule_atomic_bit_test(),
        crate::x86::atomic_rewrites::rule_atomic_flag_test(),
        crate::x86::atomic_rewrites::rule_atomic_sign_xor(),
        // A single load reads up to 64 bits atomically; the loops of i128 load plainly, the
        // exchange checks what they read.
        crate::isel::atomic_expand::atomic_rmw_rule(
            crate::x86::select::native_atomic_rmw,
            crate::x86::atomic_pairs::atomic_widths(policy),
            64,
        ),
    ]);
    rules.extend(crate::x86::atomic_pairs::atomic_pair_rules(policy));
    rules.extend([
        rule_integer_atomic_float(),
        crate::x86::atomic_rewrites::rule_lower_atomic_bit_test_values(),
        rule_lower_i128_runtime(),
        rule_lower_float_helpers(),
        RewriteRule::new("R_LOWER_TYPE_ID", lower_type_id)
            .on_callee_prefixes(&["llvm.eh.typeid.for"]),
        rule_lower_resume(),
        rule_lower_float_pair(),
        rule_widen_overflow_arithmetic(),
        rule_lower_frem(),
        rule_lower_fp80_bitcast(),
        rule_float_logic(),
        rule_split_odd_memory(),
        rule_split_struct_select(),
        RewriteRule::new("retag_thread_local", retag_thread_local)
            .on_operations(&[GenericOp::Global]),
        RewriteRule::new("lower_thread_local", move |cx, op| {
            lower_thread_local(cx, op, &thread_policy, &module_base)
        })
        .on_operations(&[GenericOp::ThreadLocal]),
        // Newer versions of LLVM name the type of the pointer, older ones do not.
        RewriteRule::new("lower_thread_pointer", move |cx, op| {
            lower_thread_pointer(cx, op, &pointer_policy)
        })
        .on_callees(&["llvm.thread.pointer", "llvm.thread.pointer.p0"]),
        super::shared_vector_rewrites::rule_shared_packed_signed_extracts(),
        super::shared_vector_rewrites::rule_shared_ymm_interleaves(
            policy.features.contains(super::features::FeatureAVX2),
        ),
        crate::isel::generic_rewrite::rule_mark_disjoint_or(),
        rule_double_fmul(),
        rule_gep(),
        rule_peel_ptradd_offset(),
        rule_narrow_ptradd(),
        rule_abs(),
        rule_freeze(),
        rule_fold_constant_cast(),
        rule_mask_odd_truncation(),
        rule_shift_scaled_field_mask(),
        rule_shift_free_width_mask(),
        rule_icmp_merge_bit_tests(),
        rule_narrow_demanded_multiply(),
        rule_fold_negation(),
        crate::isel::generic_rewrite::rule_complement_subtraction(),
        rule_sign_extend_in_register(),
        rule_narrow_loaded_bits(),
        rule_narrow_shifted_load(),
        rule_fold_masked_extension(),
        rule_narrow_extended_comparison(),
        rule_extend_through_add(),
        rule_fold_extension_chain(),
        rule_combine_constant_adds(),
        rule_combine_repeated_adds(),
        rule_distribute_multiply(),
        rule_mul_cheap_factor_split(),
        rule_relative_load(),
        crate::isel::generic_rewrite::rule_widen_signed_byte_compose(),
        rule_bswap(),
        crate::isel::generic_rewrite::rule_integer_slices(),
        crate::isel::generic_rewrite::rule_load_window(),
        crate::isel::generic_rewrite::rule_skip_unread_inserts(),
        crate::isel::generic_rewrite::rule_stored_load(),
        crate::isel::generic_rewrite::rule_store_value_type(),
        crate::isel::generic_rewrite::rule_combine_halves(),
        crate::isel::generic_rewrite::rule_combine_half_test(),
        crate::isel::block_arguments::rule_duplicate_over_invariant_phi(),
        rule_fold_constant_select(),
        crate::isel::generic_rewrite::rule_equality_conjunction(),
        crate::isel::generic_rewrite::rule_narrow_demanded_remainder(),
        crate::isel::divisibility::rule_divisibility_test(),
        crate::isel::generic_rewrite::rule_load_vector_as_integer(),
        crate::isel::generic_rewrite::rule_select_float_constant_bits(),
        crate::isel::generic_rewrite::rule_store_float_constant_bits(),
    ]);
    // Only with BMI's cheap AND-not; complement plus AND needs no extended opcode.
    if policy.features.contains(super::features::FeatureBMI) {
        rules.push(crate::isel::generic_rewrite::rule_xor_parallel_bit_choice());
    }
    rewrites_of(rules)
}

const STACK_ALIGNMENT: u64 = 16;

fn alloca_alignment(cx: &RewriteContext<'_, GenericExtra>, alloca: OperationId) -> u64 {
    let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
        panic!("an alloca");
    };
    if record.align != 0 {
        return record.align as u64;
    }
    let crate::mir::Type::Llvm(text) = &record.allocated_type else {
        panic!("an allocated type");
    };
    let llvm = LlvmType::from_mir_text(text)
        .to_llvm()
        .expect("a sized type");
    cx.layout
        .abi_alignment(&llvm.types, llvm.get())
        .expect("an alignment")
}

/// Rewrite each dynamic alloca, and each aligned beyond 16 bytes, into an `alloca i8` of its size
/// in bytes, a multiple of 16, keeping an alignment above 16; whether there was one.
fn lower_dynamic_allocas(cx: &mut RewriteContext<'_, GenericExtra>) -> bool {
    let entry = cx.function.entry(cx.context);
    let candidates: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|&op| cx.context.opcode(op) == GenericOp::Alloca.id())
        .filter(|&alloca| {
            let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
                return false;
            };
            let count =
                matchers::operand_value(cx.context, cx.context.operation(alloca).operands()[0]);
            let dynamic = cx.context.operation(alloca).block != entry
                || matchers::int_constant(cx.context, count).is_none()
                || record.dynamic_size_lowered;
            (dynamic || alloca_alignment(cx, alloca) > STACK_ALIGNMENT)
                && !record.dynamic_size_lowered
        })
        .collect();
    if candidates.is_empty() {
        return false;
    }
    let i64_type = LlvmType::Integer(64);
    for alloca in candidates {
        let GenericProps::Alloca(record) = matchers::generic(cx.context, alloca) else {
            continue;
        };
        if record.inalloca || record.swifterror {
            // Python raises a ValueError here (`_isel_dynamic_stack.py`).
            crate::raise::value_error("inalloca and swifterror allocations are not supported");
        }
        let alignment = alloca_alignment(cx, alloca);
        let crate::mir::Type::Llvm(text) = &record.allocated_type else {
            panic!("an allocated type");
        };
        let element = LlvmType::from_mir_text(text)
            .to_llvm()
            .expect("a sized type");
        let element_size = cx
            .layout
            .alloc_size(&element.types, element.get())
            .expect("a size");
        let count = matchers::operand_value(cx.context, cx.context.operation(alloca).operands()[0]);
        let size: ValueId = if let Some(constant) =
            matchers::int_constant(cx.context, count).cloned()
        {
            let LlvmType::Integer(bits) = cx.value_type(count) else {
                panic!("an integer count");
            };
            // Unsigned, like any alloca count.
            let elements = constant & ((BigInt::from(1) << bits) - 1);
            let total = BigInt::from(element_size) * elements;
            let total = (total + (STACK_ALIGNMENT - 1)) & !BigInt::from(STACK_ALIGNMENT - 1);
            if total >= BigInt::from(1) << 31 {
                panic!("Alloca size exceeds a signed 32-bit immediate");
            }
            build_iconst(cx.context, cx.function, &i64_type, total)
        } else {
            let LlvmType::Integer(bits) = cx.value_type(count) else {
                panic!("an integer count");
            };
            let mut count = count;
            let block = cx.block_of(alloca);
            if bits < 64 {
                count = cx.build_value(block, GenericOp::Zext, &i64_type, &[count], Cast::new());
            } else if bits > 64 {
                count = cx.build_value(block, GenericOp::Trunc, &i64_type, &[count], Cast::new());
            }
            if element_size != 1 {
                let size = build_iconst(cx.context, cx.function, &i64_type, element_size);
                count = cx.build_value(
                    block,
                    GenericOp::Mul,
                    &i64_type,
                    &[count, size],
                    BinOp::new(),
                );
            }
            let below = build_iconst(cx.context, cx.function, &i64_type, STACK_ALIGNMENT - 1);
            let rounded = cx.build_value(
                block,
                GenericOp::Add,
                &i64_type,
                &[count, below],
                BinOp::new(),
            );
            let mask = build_iconst(
                cx.context,
                cx.function,
                &i64_type,
                -(STACK_ALIGNMENT as i64),
            );
            cx.build_value(
                block,
                GenericOp::And,
                &i64_type,
                &[rounded, mask],
                BinOp::new(),
            )
        };
        builder::set_operand(cx.context, alloca, 0, size);
        builder::update_fields(cx.context, alloca, |fields| {
            fields.set(
                "allocated_type",
                crate::mir::Type::Llvm(LlvmType::Integer(8).mir_text()),
            );
            fields.set("align", alignment.max(STACK_ALIGNMENT) as i64);
            fields.set("dynamic_size_lowered", true);
        })
        .expect("an alloca record");
    }
    true
}

/// x86's numbers and choices for the generic rules (Python's `x86_rewrite_policy`).
pub fn x86_rewrite_policy(policy: &X86Policy) -> GenericRewritePolicy {
    GenericRewritePolicy {
        merge_store_bytes: 8,
        // Sixteen zero bytes are one store of a zeroed XMM register.
        merge_zero_vector_bytes: 16,
        // Two fields copied as one XMM register of 8 or 16 bytes.
        merge_copy_bytes: 16,
        combine_access_bytes: 8,
        free_narrow_bits: 32,
        cheap_factors: vec![3, 5, 9],
        free_load_extensions: true,
        fold_pointer_offsets: true,
        // LLVM's x86 shouldFoldConstantShiftPairToMask(): unless shifts are as cheap as masks on
        // the CPU, a shift pair becomes shift and mask.
        shift_pair_masks: !policy
            .features
            .contains(super::features::TuningFastScalarShiftMasks),
        index_scale_shifts: vec![1, 2, 3],
        disambiguation: policy.disambiguation,
    }
}

/// Expose all expansion-created operations before ABI/type legalization: the preparation steps,
/// then the lowering and the generic rewrites in one fixpoint, with x86's policy for the generic
/// ones and for the two runs after it.
///
/// What the rewrites make follows the order in which they visit the operations, so the lists are
/// put into the definition order first.
pub fn lower_x86_mir(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module {
        contexts,
        functions,
        data,
        target,
        ..
    } = module;
    let context = &mut contexts[function];
    let policy = X86Policy::for_function_parts(functions, function, target, data.as_ref())?;
    let layout = module_layout(target, data.as_ref());
    let rewrite_policy = x86_rewrite_policy(&policy);
    let mut cx = generic_rewrite_context(
        context,
        &functions[function],
        data,
        layout.clone(),
        &rewrite_policy,
    );
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    lower_dynamic_allocas(&mut cx);
    let split = crate::x86::atomic_pairs::split_cmpxchg_arguments(&mut cx)?;
    let saved = split
        | crate::x86::select::save_stack_around_invokes(
            &mut cx,
            crate::x86::vector_policy::vector_register_bits(&policy),
        )?;
    fold_subtracted_constant_divisions(&mut cx);
    let mut changed = rewrite_generic_mir(&mut cx, &x86_rewrites(&policy))? | saved;
    // Preserve complete word idioms before choosing their free-width parts.
    let mut cx = generic_rewrite_context(
        context,
        &functions[function],
        data,
        layout.clone(),
        &rewrite_policy,
    );
    changed |= apply_rewrites(
        &rewrites_of(crate::isel::generic_rewrite::free_width_rules()),
        &mut cx,
        true,
    )?;
    // Recover whole-word memory operations after the narrowing fixpoint.
    let mut cx =
        generic_rewrite_context(context, &functions[function], data, layout, &rewrite_policy);
    changed |= apply_rewrites(
        &rewrites_of({
            let mut rules = vec![super::word_rewrites::rule_widen_masked_rmw()];
            if policy.features.contains(super::features::FeatureBMI)
                && policy.features.contains(super::features::TuningFastBEXTR)
            {
                rules.push(super::word_rewrites::rule_truncated_field());
            }
            rules
        }),
        &mut cx,
        false,
    )?;
    Ok(changed)
}

/// Put the sign of a sole subtracted quotient into its constant divisor: `C - (x / K)` becomes
/// `(x / -K) + C`. In the default FP environment, round-to-nearest is symmetric under negation,
/// including underflow and overflow, and the subtraction's signed-zero behavior is exactly
/// addition of the negated quotient. Shared quotients, variable divisors, vectors, non-finite
/// constants and zero divisors stay.
fn fold_subtracted_constant_divisions<X>(cx: &mut RewriteContext<'_, X>) -> bool {
    use crate::mir::LlvmType;
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if cx.context.opcode(operation) != GenericOp::Fsub.id() {
                continue;
            }
            let ty = cx.value_type(cx.result(operation));
            let (exponent_bits, mantissa_bits) = match ty {
                LlvmType::Float => (8u32, 23u32),
                LlvmType::Double => (11, 52),
                _ => continue,
            };
            let llvm = ty.to_llvm().expect("a float type");
            let inputs = matchers::data_inputs(cx.context, operation);
            let (constant, quotient) = (inputs[0], inputs[1]);
            let bits_of = |cx: &RewriteContext<'_, X>, value| {
                matchers::float_constant(cx.context, value).and_then(|text| {
                    crate::llvm_text::floating::parse_value_literal(llvm.get(), text)
                })
            };
            let Some(bits) = bits_of(cx, constant) else {
                continue;
            };
            let Some(division) = matchers::defining_op(cx.context, quotient) else {
                continue;
            };
            if cx.context.opcode(division) != GenericOp::Fdiv.id()
                || cx.context.value(quotient).uses().len() != 1
            {
                continue;
            }
            let divisor =
                matchers::operand_value(cx.context, cx.context.operation(division).operands()[1]);
            let Some(divisor_bits) = bits_of(cx, divisor) else {
                continue;
            };
            let magnitude = (1u128 << (exponent_bits + mantissa_bits)) - 1;
            if divisor_bits & magnitude == 0 {
                continue;
            }
            let finite = |pattern: u128| {
                (pattern >> mantissa_bits) & ((1 << exponent_bits) - 1) != (1 << exponent_bits) - 1
            };
            if !finite(bits) || !finite(divisor_bits) {
                continue;
            }
            let sign = 1u128 << (exponent_bits + mantissa_bits);
            let text =
                crate::llvm_text::floating::format_value_literal(llvm.get(), divisor_bits ^ sign)
                    .expect("a float literal");
            let negative = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &crate::isel::rewrite::builder::Const::Float(ty.clone(), text),
            );
            let slot = cx.context.operation(division).operands()[1];
            cx.context.set_operand(slot, Some(negative));
            cx.context
                .set_operation_name(operation, GenericOp::Fadd.id());
            let slots = cx.context.operation(operation).operands().to_vec();
            cx.context.set_operand(slots[0], Some(quotient));
            cx.context.set_operand(slots[1], Some(constant));
            changed = true;
        }
    }
    changed
}
