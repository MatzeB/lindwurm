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
use crate::isel::constant_expr::{operand_const, parse_constant_expr};
use crate::isel::expand::{
    expand_abs_difference, expand_byte_funnel_shift, expand_deposit_extract, expand_fmuladd,
    expand_integer_intrinsic, expand_is_fpclass, expand_minmax, expand_odd_bitreverse,
    expand_three_way_compare,
};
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
use crate::isel::rewrite::builder::{self, Arg, Const, as_value, replace_call, replace_pure};
use crate::isel::rewrite::{RewriteContext, Rewrites, apply_rewrites, module_layout, rewrites_of};
use crate::isel::rewrite::{RewriteRule, matchers};
use crate::mir::DataValue;
use crate::mir::generic::Fields;
use crate::mir::generic::GenericProps;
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
    if routine == "memset" {
        let zext = cx
            .build(GenericOp::Zext)
            .before(operation)
            .ty(&int_type)
            .operand(source)
            .value()
            .expect("a zext");
        source = zext;
    }
    if length_bits < 64 {
        let zext = cx
            .build(GenericOp::Zext)
            .before(operation)
            .ty(&size_type)
            .operand(length)
            .value()
            .expect("a zext");
        length = zext;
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
    let call = cx
        .build(GenericOp::Call)
        .before(operation)
        .ty(&pointer)
        .operand(callee)
        .operands([destination, source, length])
        .fields(
            Fields::new()
                .function_type(&function_type)
                .num_arguments(3)
                .runtime_call(true),
        )
        .emit()
        .expect("a call");
    replace_call(cx.context, operation, call);
    true
}

fn rule_lower_memory_call() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_memory_call).on_callee_prefixes(&[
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
        DataValue::String(text) => Some(text.clone()),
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
    let inner = value.strip_prefix('{')?.strip_suffix('}')?;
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
    if let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &ty
    {
        // The lanes of a vector of pointers are scalar constants like any other.
        if !matches!(**element, LlvmType::Pointer { .. }) {
            return false;
        }
        let Some(lanes) = vector_lanes(&ty, *count as usize, element, &text)
            .or_else(|| gep_lanes(*count as usize, element, &text))
        else {
            return false;
        };
        let mut result = build_undef(cx.context, cx.function, &ty);
        for (index, lane) in lanes.into_iter().enumerate() {
            let lane = build_constant(cx.context, cx.function, &lane);
            let position = build_iconst(cx.context, cx.function, LlvmType::Integer(32), index);
            result = cx
                .build(InsertElement)
                .before(operation)
                .fresh()
                .ty(&ty)
                .operands([result, lane, position])
                .value()
                .expect("insert_element");
        }
        let result = Arg::Value(result);
        replace_pure(cx.context, operation, &result);
        return true;
    }
    if matches!(ty, LlvmType::Vector { .. }) {
        return false;
    }
    // A named struct type is resolved for its fields and stays the type of the values.
    let resolved =
        crate::mir::with_identified_types(cx.data.as_ref(), || ty.resolved().into_owned());
    let elements = match &resolved {
        LlvmType::Struct {
            fields,
            packed: false,
        } => struct_elements(&ty, fields, &text),
        LlvmType::Array { count, element } => array_elements(element, *count, &text),
        _ => None,
    };
    if let Some(elements) = elements {
        let mut result = build_undef(cx.context, cx.function, &ty);
        for (index, element) in elements.into_iter().enumerate() {
            let element = build_constant(cx.context, cx.function, &element);
            result = cx
                .build(InsertValue)
                .before(operation)
                .fresh()
                .ty(&ty)
                .operands([result, element])
                .fields(Fields::new().indices(vec![index as i64]))
                .value()
                .expect("insert_value");
        }
        let result = Arg::Value(result);
        replace_pure(cx.context, operation, &result);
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
        .map(|&(_, op)| op);
    if let Some(op) = op {
        let operands: Vec<ValueId> = operands
            .iter()
            .map(|c| build_constant(cx.context, cx.function, c))
            .collect();
        let result = cx
            .build(op)
            .before(operation)
            .ty(&ty)
            .operands(operands)
            .fields(Fields::new().flags(crate::mir::generic::Flags(flag_bits(&expr.flags))))
            .value()
            .expect("an operation");
        replace_pure(cx.context, operation, &Arg::Value(result));
        return true;
    }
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
        let gep = cx
            .build(Gep)
            .before(operation)
            .ty(&ty)
            .operands(operands)
            .fields(
                Fields::new()
                    .source_element_type(&source)
                    .inbounds(has("inbounds"))
                    .nusw(has("nusw"))
                    .nuw(has("nuw")),
            )
            .value()
            .expect("a gep");
        replace_pure(cx.context, operation, &Arg::Value(gep));
        return true;
    }
    let base = build_constant(cx.context, cx.function, &operands[0]);
    let offset = build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(index_bits),
        constant_offset,
    );
    let result = cx
        .build(PtrAdd)
        .before(operation)
        .ty(&ty)
        .operands([base, offset])
        .value()
        .expect("a pointer addition");
    replace_pure(cx.context, operation, &Arg::Value(result));
    true
}

fn rule_lower_constant() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_constant).on_operations(&[GenericOp::Constant])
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
    replace_pure(cx.context, operation, &Arg::Value(replacement));
    true
}

fn expansion_rule(
    expand: Expansion,
) -> impl Fn(&mut RewriteContext<'_, GenericExtra>, OperationId) -> bool {
    move |cx, op| expand_intrinsic(cx, op, expand)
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
            let replacement = cx
                .build(GenericOp::BuiltinCall)
                .before(operation)
                .copy_fields_of(operation)
                .ty(&ty)
                .operands(inputs)
                .emit()
                .expect("a call");
            replace_pure(cx.context, operation, &Arg::Op(replacement));
            return true;
        }
        return false;
    }
    if let LlvmType::Integer(bits) = ty
        && !(1..=64).contains(&bits)
    {
        panic!("Unsupported integer min/max width: {bits}");
    }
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
    let fused = cx
        .build(GenericOp::Fma)
        .before(operation)
        .fresh()
        .ty(&ty)
        .operands(arguments)
        .value()
        .expect("an fma");
    replace_pure(cx.context, operation, &Arg::Value(fused));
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
    replace_pure(cx.context, operation, &Arg::Value(replacement));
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
    if ROUNDING.contains(&parts[1]) && policy.features.contains(FeatureSSE41) {
        // `roundss`/`roundsd`.
        return false;
    }
    let is_fma = parts[1] == "fma";
    if !(LIBM.contains(&parts[1])
        || ROUNDING.contains(&parts[1])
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
    let call = cx
        .build(GenericOp::Call)
        .before(operation)
        .ty(&ty)
        .operand(callee)
        .operands(arguments.iter().copied())
        .fields({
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
            fields
        })
        .emit()
        .expect("a call");
    replace_call(cx.context, operation, call);
    true
}

fn float_const(ty: &LlvmType, bits: BigInt) -> Const {
    let llvm = ty.to_llvm().expect("a float type");
    let bits = u128::try_from(bits).expect("a bit pattern");
    let text = crate::llvm_print::format_value_literal(&llvm, bits).expect("a float literal");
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
    let sign_bit = |ty: &LlvmType| BigInt::from(1) << if *ty == LlvmType::Float { 31 } else { 63 };
    let result = if opcode == Some(GenericOp::Fneg) && is_float_or_double(&ty) {
        let operand =
            matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign_bit(&ty)));
        cx.build_x86(X86Op::FloatNeg)
            .before(operation)
            .ty(&ty)
            .operands([operand, mask])
            .emit()
            .expect("an x86 operation")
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
        cx.build_x86(X86Op::FloatAbs)
            .before(operation)
            .ty(&ty)
            .operands([arguments[0], mask])
            .emit()
            .expect("an x86 operation")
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
        let magnitude = cx
            .build_x86(X86Op::FloatAbs)
            .before(operation)
            .ty(&ty)
            .operands([arguments[0], mask])
            .emit()
            .expect("an x86 operation");
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign));
        let sign_bit_value = cx
            .build_x86(X86Op::FloatSign)
            .before(operation)
            .ty(&ty)
            .operands([arguments[1], mask])
            .emit()
            .expect("an x86 operation");
        cx.build_x86(X86Op::FloatOr)
            .before(operation)
            .ty(&ty)
            .operands([Arg::Op(magnitude), Arg::Op(sign_bit_value)])
            .emit()
            .expect("an x86 operation")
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
        cx.build_x86(X86Op::FpToUi64)
            .before(operation)
            .ty(&ty)
            .operands([operand, threshold])
            .emit()
            .expect("an x86 operation")
    } else {
        return false;
    };
    replace_pure(cx.context, operation, &Arg::Op(result));
    true
}

fn rule_lower_float_helpers() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_float_helpers)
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
    let mut build = cx
        .build(GenericOp::Call)
        .before(anchor)
        .operand(callee)
        .operands(arguments.iter().copied())
        .fields({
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
            fields
        });
    if *ty != LlvmType::Void {
        build = build.ty(ty);
    }
    if let Some(state) = state {
        build = build.state(state);
    }
    build.emit().expect("a runtime call")
}

/// `resume` calls the unwinder's `_Unwind_Resume` with the exception pointer.
fn lower_resume(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let value = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let exception = cx
        .build(GenericOp::ExtractValue)
        .before(operation)
        .ty(&pointer)
        .operand(value)
        .fields(Fields::new().indices(vec![0]))
        .value()
        .expect("an extract");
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
    cx.build(GenericOp::Unreachable)
        .before(operation)
        .operand(state)
        .emit()
        .expect("an unreachable");
    cx.context.invalidate_operation(operation);
    true
}

fn rule_lower_resume() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_resume).on_operations(&[GenericOp::Resume])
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
    replace_pure(cx.context, operation, &Arg::Op(call));
    true
}

fn rule_lower_frem() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_frem).on_operations(&[GenericOp::Frem])
}

/// Use compiler runtime helpers for i128 division and float conversions. Divisions keep their
/// input/output state, including unused results. Pure conversions use an arbitrary state like
/// frem: the helper introduces no source-visible memory effect and its data result orders its
/// consumers.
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
        let call = emit_runtime_call(cx, operation, &helper, &ty, &arguments, None, false);
        replace_call(cx.context, operation, call);
    } else {
        let entry = cx.function.entry(cx.context).expect("an entry block");
        let state = crate::mir::state::arbitrary_state(cx.context, entry);
        let call = emit_runtime_call(cx, operation, &helper, &ty, &arguments, Some(state), true);
        replace_pure(cx.context, operation, &Arg::Op(call));
    }
    true
}

fn rule_lower_i128_runtime() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_i128_runtime).on_operations(&[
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

/// `llvm.modf` calls libm's `modf` (`modff` for float), which returns the fractional part and
/// stores the integral one through its pointer argument: a slot of the frame, read back after the
/// call. The pair is built with insertvalue, which simplification folds into the extractvalues
/// that read it.
fn lower_modf(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    let double = cx.callee_name(operation).as_deref() == Some("llvm.modf.f64");
    let ty = if double {
        LlvmType::Double
    } else {
        LlvmType::Float
    };
    let argument = cx.call_arguments(operation)[0];
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let pointer = LlvmType::Pointer { address_space: 0 };
    let mut fields = Fields::new().align(0);
    fields.set("allocated_type", crate::mir::Type::Llvm(ty.mir_text()));
    let one = build_iconst(cx.context, cx.function, LlvmType::Integer(32), 1);
    let slot = cx
        .build(GenericOp::Alloca)
        .at_end(entry)
        .fresh()
        .ty(&pointer)
        .operand(one)
        .fields(fields)
        .emit()
        .expect("an alloca");
    let slot_value = cx.result(slot);
    // The call writes the slot, which is its own: where `llvm.modf` orders against nothing, call
    // and load go in a chain of their own from the block's state rather than from the arbitrary
    // one, which a call that writes memory may not read (`isel::call_state`).
    let mut input = crate::mir::state::input_state(cx.context, operation);
    if crate::mir::state::is_arbitrary(cx.context, input) {
        let block = cx.block_of(operation);
        input = cx.context.block(block).arguments()[0];
    }
    let name = if double { "modf" } else { "modff" };
    let call = emit_runtime_call(
        cx,
        operation,
        name,
        &ty,
        &[argument, slot_value],
        Some(input),
        false,
    );
    let call_value = cx.result(call);
    let state = *cx.context.operation(call).results().last().unwrap();
    let load = cx
        .build(GenericOp::Load)
        .before(operation)
        .fresh()
        .ty(&ty)
        .operand(slot_value)
        .state(state)
        .fields(Fields::new().align(if double { 8 } else { 4 }))
        .emit()
        .expect("a load");
    let loaded = cx.result(load);
    let after = cx.context.operation(load).results()[1];
    let pair_type = cx.value_type(cx.result(operation));
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = cx
        .build(GenericOp::InsertValue)
        .before(operation)
        .fresh()
        .ty(&pair_type)
        .operand(poison)
        .operand(call_value)
        .fields(Fields::new().indices(vec![0]))
        .value()
        .expect("insert_value");
    let pair_value = pair;
    let pair = cx
        .build(GenericOp::InsertValue)
        .before(operation)
        .fresh()
        .ty(&pair_type)
        .operands([pair_value, loaded])
        .fields(Fields::new().indices(vec![1]))
        .value()
        .expect("insert_value");
    let pair_value = pair;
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

fn rule_lower_modf() -> RewriteRule<GenericExtra> {
    RewriteRule::new(lower_modf).on_callees(&["llvm.modf.f32", "llvm.modf.f64"])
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

/// `llvm.{s,u}{add,sub,mul}.with.overflow` of a width without an instruction that reports the
/// overflow in its flags, such as i4, which clang makes of a switch on a narrow field, or an i8
/// multiplication: the arithmetic in a wider type that holds every result, where it overflowed if
/// extending the narrow result again does not give the wide one (Python's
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
    let Some(wide_bits) = [8, 16, 32, 64].into_iter().find(|&n| n >= needed) else {
        return false;
    };
    let wide = LlvmType::Integer(wide_bits);
    let extend = if signed {
        GenericOp::Sext
    } else {
        GenericOp::Zext
    };
    let value = |cx: &mut RewriteContext<'_, GenericExtra>,
                 op: GenericOp,
                 ty: &LlvmType,
                 operands: Vec<Arg>,
                 fields: Fields| {
        cx.build(op)
            .before(operation)
            .fresh()
            .ty(ty)
            .operands(operands)
            .fields(fields)
            .value()
            .expect("an overflow widening operation")
    };
    let arguments = cx.call_arguments(operation);
    let first = value(cx, extend, &wide, vec![arguments[0].into()], Fields::new());
    let second = value(cx, extend, &wide, vec![arguments[1].into()], Fields::new());
    let exact = value(
        cx,
        op,
        &wide,
        vec![first.into(), second.into()],
        Fields::new(),
    );
    let narrow = value(cx, GenericOp::Trunc, &ty, vec![exact.into()], Fields::new());
    let again = value(cx, extend, &wide, vec![narrow.into()], Fields::new());
    let overflow = value(
        cx,
        GenericOp::Icmp,
        &LlvmType::Integer(1),
        vec![again.into(), exact.into()],
        Fields::new().pred(crate::mir::generic::Predicate::Ne),
    );
    let poison = build_poison(cx.context, cx.function, &pair_type);
    let pair = value(
        cx,
        GenericOp::InsertValue,
        &pair_type,
        vec![poison.into(), narrow.into()],
        Fields::new().indices(vec![0]),
    );
    let pair = value(
        cx,
        GenericOp::InsertValue,
        &pair_type,
        vec![pair.into(), overflow.into()],
        Fields::new().indices(vec![1]),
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
    RewriteRule::new(widen_overflow_arithmetic).on_callee_prefixes(&[
        "llvm.sadd.with.overflow.",
        "llvm.ssub.with.overflow.",
        "llvm.smul.with.overflow.",
        "llvm.uadd.with.overflow.",
        "llvm.usub.with.overflow.",
        "llvm.umul.with.overflow.",
    ])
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
        && name.ends_with(&format!(".i{bits}"))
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
        let pattern = cx
            .build(GenericOp::Bitcast)
            .before(operation)
            .fresh()
            .ty(&integer)
            .operand(x)
            .value()
            .expect("bitcast");
        let sign_mask = splat_of(cx, sign);
        let sign_bits = cx
            .build(GenericOp::And)
            .before(operation)
            .fresh()
            .ty(&integer)
            .operands([pattern, sign_mask])
            .value()
            .expect("and");
        let half_mask = splat_of(cx, BigInt::from(below_half(bits)));
        let offset_bits = cx
            .build(GenericOp::Or)
            .before(operation)
            .fresh()
            .ty(&integer)
            .operands([sign_bits, half_mask])
            .value()
            .expect("or");

        cx.build(GenericOp::Bitcast)
            .before(operation)
            .fresh()
            .ty(&ty)
            .operand(offset_bits)
            .value()
            .expect("bitcast")
    } else {
        let mask = build_constant(cx.context, cx.function, &float_const(&ty, sign));
        let sign_bit = cx
            .build_x86(X86Op::FloatSign)
            .before(operation)
            .ty(&ty)
            .operands([x, mask])
            .emit()
            .expect("an x86 operation");
        let half = build_constant(
            cx.context,
            cx.function,
            &float_const(&ty, BigInt::from(below_half(bits))),
        );
        let offset = cx
            .build_x86(X86Op::FloatOr)
            .before(operation)
            .ty(&ty)
            .operands([Arg::Op(sign_bit), Arg::Value(half)])
            .emit()
            .expect("an x86 operation");
        cx.result(offset)
    };
    let total = cx
        .build(GenericOp::Fadd)
        .before(operation)
        .fresh()
        .ty(&ty)
        .operands([x, offset])
        .value()
        .expect("fadd");
    let target = format!("llvm.trunc.{}", parts[2]);
    cx.declare_function(&target, &function_type);
    if let Some(props) = cx
        .context
        .properties_mut::<crate::mir::OperationProperties>(operation)
        && let GenericProps::BuiltinCall(call) = &mut props.generic
    {
        call.callee_name = target;
    }
    builder::set_operand(cx.context, operation, 0, &Arg::Value(total));
    true
}

fn rule_expand_round(sse41: bool) -> RewriteRule<GenericExtra> {
    RewriteRule::new(move |cx, op| expand_round(cx, op, sse41)).on_callee_prefixes(&["llvm.round."])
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

/// A load or store of an integer of 17 to 63 bits other than 32, which no x86 instruction
/// accesses, as power-of-two pieces of its store size in the state chain, as LLVM legalizes it: a
/// load joins its pieces with zero extensions, shifts and ors, a store shifts its value down for
/// each. A width of no whole bytes goes through the integer of its store size: the load truncates
/// to it, the store zero-extends from it.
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
    let stored_value = if loading || typ == original {
        original_value
    } else {
        cx.build(GenericOp::Zext)
            .before(operation)
            .fresh()
            .ty(&typ)
            .operand(original_value)
            .value()
            .expect("zext")
    };
    let pointer = cx.value_type(address);
    let mut value: Option<ValueId> = None;
    for (offset, size) in byte_pieces(typ_bits / 8) {
        let piece_type = LlvmType::Integer(size * 8);
        let piece_address = if offset == 0 {
            address
        } else {
            let offset = build_iconst(cx.context, cx.function, LlvmType::Integer(64), offset);
            cx.build(GenericOp::PtrAdd)
                .before(operation)
                .fresh()
                .ty(&pointer)
                .operands([address, offset])
                .value()
                .expect("ptr_add")
        };
        let piece_align = if offset != 0 {
            gcd_u64(align, u64::from(offset))
        } else {
            align
        } as i64;
        let fields = || Fields::new().align(piece_align);
        if loading {
            let piece = cx
                .build(GenericOp::Load)
                .before(operation)
                .fresh()
                .ty(&piece_type)
                .operand(piece_address)
                .state(state)
                .fields(fields())
                .emit()
                .expect("load");
            state = cx.context.operation(piece).results()[1];
            let piece = cx.result(piece);
            let mut part = cx
                .build(GenericOp::Zext)
                .before(operation)
                .fresh()
                .ty(&typ)
                .operand(piece)
                .value()
                .expect("zext");
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &typ, offset * 8);
                part = cx
                    .build(GenericOp::Shl)
                    .before(operation)
                    .fresh()
                    .ty(&typ)
                    .operands([part, amount])
                    .value()
                    .expect("shl");
            }
            value = Some(match value {
                None => part,
                Some(v) => cx
                    .build(GenericOp::Or)
                    .before(operation)
                    .fresh()
                    .ty(&typ)
                    .operands([v, part])
                    .value()
                    .expect("or"),
            });
        } else {
            let mut stored = stored_value;
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &typ, offset * 8);
                stored = cx
                    .build(GenericOp::Lshr)
                    .before(operation)
                    .fresh()
                    .ty(&typ)
                    .operands([stored, amount])
                    .value()
                    .expect("lshr");
            }
            stored = cx
                .build(GenericOp::Trunc)
                .before(operation)
                .fresh()
                .ty(&piece_type)
                .operand(stored)
                .value()
                .expect("trunc");
            let piece = cx
                .build(GenericOp::Store)
                .before(operation)
                .fresh()
                .ty(&LlvmType::Void)
                .operands([stored, piece_address])
                .state(state)
                .fields(fields())
                .emit()
                .expect("store");
            state = cx.context.operation(piece).results()[0];
        }
    }
    if let Some(v) = value.filter(|_| typ != original) {
        value = Some(
            cx.build(GenericOp::Trunc)
                .before(operation)
                .fresh()
                .ty(&original)
                .operand(v)
                .value()
                .expect("trunc"),
        );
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
    RewriteRule::new(split_odd_memory).on_operations(&[GenericOp::Load, GenericOp::Store])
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
    let mut result: Option<ValueId> = None;
    for (index, member) in fields.iter().enumerate() {
        let mut sides = Vec::new();
        for side in [chosen, other] {
            let extract = cx
                .build(GenericOp::ExtractValue)
                .before(operation)
                .fresh()
                .ty(member)
                .operand(side)
                .fields(Fields::new().indices(vec![index as i64]))
                .value()
                .expect("extract_value");
            sides.push(extract);
        }
        // Each member's select is a piece of this one: its probabilities, mark and flags describe
        // the same condition.
        let picked = cx
            .build(GenericOp::Select)
            .before(operation)
            .like(operation)
            .ty(member)
            .operands([condition, sides[0], sides[1]])
            .value()
            .expect("select");
        let base = match result {
            Some(value) => value,
            None => build_poison(cx.context, cx.function, &ty),
        };
        let insert = cx
            .build(GenericOp::InsertValue)
            .before(operation)
            .fresh()
            .ty(&ty)
            .operands([base, picked])
            .fields(Fields::new().indices(vec![index as i64]))
            .value()
            .expect("insert_value");
        result = Some(insert);
    }
    let result = result.unwrap_or_else(|| build_poison(cx.context, cx.function, &ty));
    replace_pure(cx.context, operation, &Arg::Value(result));
    true
}

fn rule_split_struct_select() -> RewriteRule<GenericExtra> {
    RewriteRule::new(split_struct_select).on_operations(&[GenericOp::Select])
}

/// The TLS model to access `variable` with, as LLVM's TargetMachine::getTLSModel(): code for a
/// shared library cannot know the offset of a variable from the thread pointer, only its offset in
/// the module's block if the variable is in this module (`dso_local`); an executable can have the
/// offset of its own variables as a constant and that of the others from the GOT. A model the IR
/// asks for wins where it is more specific. The models are ranked as LLVM numbers them.
fn tls_model(
    cx: &RewriteContext<'_, GenericExtra>,
    thread_local: crate::ir::ValueId,
    variable: &str,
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
        && let Some(value) = data.named_global(variable.as_bytes())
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
    module_base: &std::cell::RefCell<Option<String>>,
) -> bool {
    use crate::mir::x86_ops::X86Op;
    let value = cx.result(operation);
    let variable = matchers::thread_local_variable(cx.context, value)
        .expect("a thread-local variable")
        .to_string();
    let ty = cx.value_type(value);
    let LlvmType::Pointer { address_space } = ty else {
        panic!("a pointer")
    };
    if address_space != 0 {
        panic!("Thread-local @{variable} outside address space 0");
    }
    let symbol = || DataValue::String(variable.clone());
    let i64_type = LlvmType::Integer(64);
    let x86 = |cx: &mut RewriteContext<'_, GenericExtra>,
               op: X86Op,
               ty: &LlvmType,
               attributes: Vec<(&str, DataValue)>,
               operands: Vec<Arg>| {
        let mut build = cx.build_x86(op).before(operation).ty(ty).operands(operands);
        for (key, value) in attributes {
            build = build.x86_attribute(key, value);
        }
        let created = build.emit().expect("an x86 operation");
        cx.result(created)
    };
    let thread_pointer = |cx: &mut RewriteContext<'_, GenericExtra>| {
        x86(
            cx,
            X86Op::ThreadPointer,
            &ty,
            vec![("segment", DataValue::Bool(policy.thread_pointer_segment))],
            vec![],
        )
    };
    let expanded = match policy.object_format {
        crate::x86::policy::ObjectFormat::MachO => x86(
            cx,
            X86Op::TlvAddress,
            &ty,
            vec![("symbol", symbol())],
            vec![],
        ),
        crate::x86::policy::ObjectFormat::Elf => {
            let model = tls_model(cx, value, &variable, policy.shared_library);
            if model == 1 {
                if policy.tls_descriptors {
                    // The descriptor call returns the offset from the thread pointer.
                    let base = thread_pointer(cx);
                    let offset = x86(
                        cx,
                        X86Op::TlsDescriptor,
                        &i64_type,
                        vec![("symbol", symbol())],
                        vec![],
                    );
                    cx.build(GenericOp::PtrAdd)
                        .before(operation)
                        .ty(&ty)
                        .operands([base, offset])
                        .value()
                        .expect("a pointer addition")
                } else {
                    x86(
                        cx,
                        X86Op::TlsAddress,
                        &ty,
                        vec![("symbol", symbol())],
                        vec![],
                    )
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
                        vec![],
                    )
                } else {
                    thread_pointer(cx)
                };
                let mut offset = x86(
                    cx,
                    X86Op::TlsOffset,
                    &i64_type,
                    vec![
                        ("model", DataValue::Enum(tls_model_name(model).into())),
                        ("symbol", symbol()),
                    ],
                    vec![],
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
                        vec![],
                    );
                    let sum = cx
                        .build(GenericOp::Add)
                        .before(operation)
                        .ty(&i64_type)
                        .operands([block, offset])
                        .value()
                        .expect("an add");
                    offset = sum;
                }

                cx.build(GenericOp::PtrAdd)
                    .before(operation)
                    .ty(&ty)
                    .operands([base, offset])
                    .value()
                    .expect("a pointer addition")
            }
        }
        format => panic!("No thread-local variables for {format:?}"),
    };
    replace_pure(cx.context, operation, &Arg::Value(expanded));
    true
}

/// The type ID of each type info the landing pads of the function catch or filter: its position,
/// from 1, in their first appearance, the pads in the order of the blocks and each one's clauses
/// from the last, as LLVM's addLandingPadInfo() and MachineFunction::getTypeIDFor() number them
/// (Python's `exception_type_ids()` in mir/exceptions.py). `llvm.eh.typeid.for` is that number,
/// and the type table of the LSDA follows it. A catch-all clause catches null, which takes a
/// number too.
fn exception_type_ids(cx: &RewriteContext<'_, GenericExtra>) -> Vec<Option<String>> {
    exception_type_ids_of(cx.context, &cx.blocks())
}

/// [`exception_type_ids`] of the function with `blocks`.
pub(crate) fn exception_type_ids_of(
    context: &crate::mir::Context,
    blocks: &[crate::ir::BlockId],
) -> Vec<Option<String>> {
    let mut ids: Vec<Option<String>> = Vec::new();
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
    let info = matchers::global_symbol(cx.context, argument).map(str::to_string);
    let ids = exception_type_ids(cx);
    // A type info no landing pad names gets the next number, as in LLVM.
    let number = ids
        .iter()
        .position(|i| *i == info)
        .map_or(ids.len() + 1, |p| p + 1);
    let id = build_iconst(cx.context, cx.function, LlvmType::Integer(32), number);
    replace_pure(cx.context, operation, &Arg::Value(id));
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
    let module_base: std::rc::Rc<std::cell::RefCell<Option<String>>> = Default::default();
    let thread_policy = policy.clone();
    let mut rules = vec![rule_lower_constant()];
    if fma {
        rules.push(
            RewriteRule::new(form_native_fma)
                .on_callees(&["llvm.fmuladd.f32", "llvm.fmuladd.f64"])
                .on_callee_prefixes(&["llvm.fma.", "llvm.fmuladd.v"]),
        );
    }
    rules.push(RewriteRule::new(fold_fma_negations).on_operations(&[GenericOp::Fma]));
    rules.extend([
        rule_expand_round(policy.features.contains(FeatureSSE41)),
        RewriteRule::new(move |cx, op| lower_libm_call(cx, op, &libm_policy))
            .on_callee_prefixes(&libm_prefix_refs),
        rule_lower_memory_call(),
        RewriteRule::new(move |cx, op| lower_fmuladd(cx, op, fma))
            .on_callees(&["llvm.fmuladd.f32", "llvm.fmuladd.f64", "llvm.fmuladd.f80"])
            .on_callee_prefixes(&["llvm.fmuladd.v"]),
        RewriteRule::new(lower_minmax).on_callee_prefixes(&[
            "llvm.smin.",
            "llvm.smax.",
            "llvm.umin.",
            "llvm.umax.",
        ]),
        RewriteRule::new(move |cx, op| lower_ctpop(cx, op, popcnt))
            .on_callee_prefixes(&["llvm.ctpop."]),
        RewriteRule::new(move |cx, op| lower_deposit_extract(cx, op, bmi2))
            .on_callee_prefixes(&["llvm.pdep.", "llvm.pext."]),
        RewriteRule::new(expansion_rule(expand_odd_bitreverse))
            .on_callee_prefixes(&["llvm.bitreverse."]),
        RewriteRule::new(expansion_rule(expand_integer_intrinsic)).on_callee_prefixes(&[
            "llvm.uadd.sat.",
            "llvm.usub.sat.",
            "llvm.sadd.sat.",
            "llvm.ssub.sat.",
        ]),
        RewriteRule::new(expansion_rule(expand_abs_difference)).on_callee_prefixes(&["llvm.abs."]),
        RewriteRule::new(expansion_rule(expand_three_way_compare))
            .on_callee_prefixes(&["llvm.scmp.", "llvm.ucmp."]),
        RewriteRule::new(expansion_rule(expand_byte_funnel_shift))
            .on_callees(&["llvm.fshl.i8", "llvm.fshr.i8"]),
        RewriteRule::new(expansion_rule(expand_is_fpclass))
            .on_callees(&["llvm.is.fpclass.f32", "llvm.is.fpclass.f64"]),
        rule_lower_i128_runtime(),
        rule_lower_float_helpers(),
        RewriteRule::new(lower_type_id).on_callee_prefixes(&["llvm.eh.typeid.for"]),
        rule_lower_resume(),
        rule_lower_modf(),
        rule_widen_overflow_arithmetic(),
        rule_lower_frem(),
        rule_split_odd_memory(),
        rule_split_struct_select(),
        RewriteRule::new(retag_thread_local).on_operations(&[GenericOp::Global]),
        RewriteRule::new(move |cx, op| lower_thread_local(cx, op, &thread_policy, &module_base))
            .on_operations(&[GenericOp::ThreadLocal]),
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
    cx.layout.abi_alignment(&llvm).expect("an alignment")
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
            panic!("inalloca and swifterror allocations are not supported");
        }
        let alignment = alloca_alignment(cx, alloca);
        let crate::mir::Type::Llvm(text) = &record.allocated_type else {
            panic!("an allocated type");
        };
        let element = LlvmType::from_mir_text(text)
            .to_llvm()
            .expect("a sized type");
        let element_size = cx.layout.alloc_size(&element).expect("a size");
        let count = matchers::operand_value(cx.context, cx.context.operation(alloca).operands()[0]);
        let size: Arg = if let Some(constant) = matchers::int_constant(cx.context, count).cloned() {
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
            Arg::Value(build_iconst(cx.context, cx.function, &i64_type, total))
        } else {
            let LlvmType::Integer(bits) = cx.value_type(count) else {
                panic!("an integer count");
            };
            let mut count = count;
            let step =
                |cx: &mut RewriteContext<'_, GenericExtra>, op: GenericOp, operands: Vec<Arg>| {
                    cx.build(op)
                        .before(alloca)
                        .fresh()
                        .ty(&i64_type)
                        .operands(operands)
                        .value()
                        .expect("an operation")
                };
            if bits < 64 {
                count = step(cx, GenericOp::Zext, vec![Arg::Value(count)]);
            } else if bits > 64 {
                count = step(cx, GenericOp::Trunc, vec![Arg::Value(count)]);
            }
            if element_size != 1 {
                let size = build_iconst(cx.context, cx.function, &i64_type, element_size);
                count = step(cx, GenericOp::Mul, vec![count.into(), size.into()]);
            }
            let below = build_iconst(cx.context, cx.function, &i64_type, STACK_ALIGNMENT - 1);
            let rounded = step(cx, GenericOp::Add, vec![count.into(), below.into()]);
            let mask = build_iconst(
                cx.context,
                cx.function,
                &i64_type,
                -(STACK_ALIGNMENT as i64),
            );
            let size = step(cx, GenericOp::And, vec![rounded.into(), mask.into()]);
            Arg::Value(size)
        };
        let block = cx.block_of(alloca);
        let size_value = as_value(cx.context, block, &size);
        builder::set_operand(cx.context, alloca, 0, &Arg::Value(size_value));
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
        context,
        functions,
        data,
        target,
        ..
    } = module;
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
    fold_subtracted_constant_divisions(&mut cx);
    let mut changed = rewrite_generic_mir(&mut cx, &x86_rewrites(&policy))?;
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
                matchers::float_constant(cx.context, value)
                    .and_then(|text| crate::llvm_text::floating::parse_value_literal(&llvm, text))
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
            let text = crate::llvm_text::floating::format_value_literal(&llvm, divisor_bits ^ sign)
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
