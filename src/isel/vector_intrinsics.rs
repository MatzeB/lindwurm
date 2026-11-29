//! Expand vector intrinsics into other vector operations before vector legalization (Python's
//! `isel/vector_intrinsics.py`): ordered `fadd`/`fmul` reductions, the last active lane, the first
//! set lane of a mask (`cttz.elts`) and vector arithmetic with overflow.
use super::rewrite::builder::{Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{build_constant, build_iconst, build_undef};
use crate::mir::generic::{Fields, Predicate};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

fn i1() -> LlvmType {
    LlvmType::Integer(1)
}

fn vector_of(count: u64, element: &LlvmType) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element.clone()),
    }
}

fn lanes(ty: &LlvmType) -> u64 {
    match ty {
        LlvmType::Vector { count, .. } => *count,
        _ => 1,
    }
}

pub fn eb(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    op: GenericOp,
    ty: &LlvmType,
    operands: Vec<ValueId>,
    fields: Fields,
) -> ValueId {
    let block = cx.block_of(anchor);
    let properties =
        crate::mir::generic::generic_properties(op, fields).expect("a well-formed record");
    cx.build_value(block, op, ty, &operands, properties)
}

/// The integer `value` of `bits` bits, as an operand.
pub fn int<X>(cx: &mut RewriteContext<'_, X>, bits: u32, value: impl Into<BigInt>) -> ValueId {
    build_iconst(cx.context, cx.function, LlvmType::Integer(bits), value)
}

fn call_result_type(cx: &RewriteContext<'_, ()>, operation: OperationId) -> LlvmType {
    let view = matchers::call_view(cx.context, operation).expect("a call");
    let crate::mir::Type::Llvm(text) = view.function_type else {
        panic!("a function type")
    };
    match LlvmType::from_mir_text(text) {
        LlvmType::Function { result, .. } => *result,
        other => panic!("{other} is not a function type"),
    }
}

/// A call of intrinsic `name` in front of `anchor`; the callee's address is a definition nothing
/// reads.
pub fn builtin(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    name: &str,
    ty: &LlvmType,
    arguments: Vec<ValueId>,
) -> ValueId {
    builtin_with(cx, anchor, name, ty, arguments, false)
}

/// [`builtin`], with `unordered` for a target intrinsic a pass uses only where the function's
/// features allow, which says so on its call site (`call_state::unordered_attributes`).
pub fn builtin_with(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    name: &str,
    ty: &LlvmType,
    arguments: Vec<ValueId>,
    unordered: bool,
) -> ValueId {
    let parameters = arguments
        .iter()
        .map(|&argument| cx.value_type(argument))
        .collect();
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters,
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let mut fields = Fields::new()
        .function_type(&function_type)
        .num_arguments(arguments.len());
    fields.set("callee_name", name.to_string());
    if unordered {
        fields.set(
            "attributes",
            crate::isel::call_state::unordered_attributes(),
        );
    }
    let properties =
        crate::isel::calls::build_call_properties(GenericOp::BuiltinCall, fields, None)
            .expect("a builtin call");
    let block = cx.block_of(anchor);
    let call = crate::isel::generic_build::build(
        cx.context,
        block,
        GenericOp::BuiltinCall,
        &arguments,
        properties,
    );
    cx.context.add_result(
        call,
        crate::isel::generic_build::ResultType::result_type(ty),
    )
}

fn ordered_reduction(cx: Cx<'_, '_>, operation: OperationId) -> Option<ValueId> {
    let name = cx.callee_name(operation).unwrap_or_default();
    let step = if name.split('.').nth(3) == Some("fadd") {
        GenericOp::Fadd
    } else {
        GenericOp::Fmul
    };
    let arguments = cx.call_arguments(operation);
    assert!(arguments.len() == 2, "Invalid vector reduction {name}");
    let (start, vector) = (arguments[0], arguments[1]);
    let ty = cx.value_type(vector);
    let LlvmType::Vector { count, element, .. } = ty else {
        panic!("Invalid vector reduction {name}")
    };
    let mut result: Option<ValueId> = None;
    for n in 0..count {
        let constant = int(cx, 64, n);
        let lane = eb(
            cx,
            operation,
            GenericOp::ExtractElement,
            &element,
            vec![vector, constant],
            Fields::new(),
        );
        let first = match result {
            None => start,
            Some(r) => r,
        };
        result = Some(eb(
            cx,
            operation,
            step,
            &element,
            vec![first, lane],
            Fields::new(),
        ));
    }
    result
}

fn count_mask_bits(
    cx: Cx<'_, '_>,
    operation: OperationId,
    mask: ValueId,
    zero_is_poison: ValueId,
    ty: &LlvmType,
) -> ValueId {
    let mask_lanes = lanes(&cx.value_type(mask));
    let mut bits = eb(
        cx,
        operation,
        GenericOp::Bitcast,
        &LlvmType::Integer(mask_lanes as u32),
        vec![mask],
        Fields::new(),
    );
    let count_bits = (mask_lanes as u32).max(32);
    let count_type = LlvmType::Integer(count_bits);
    let flag: ValueId;
    if mask_lanes < 32 {
        bits = eb(
            cx,
            operation,
            GenericOp::Zext,
            &count_type,
            vec![bits],
            Fields::new(),
        );
        if matchers::int_constant(cx.context, zero_is_poison) != Some(&BigInt::from(1)) {
            let constant = int(cx, count_bits, BigInt::from(1) << mask_lanes);
            bits = eb(
                cx,
                operation,
                GenericOp::Or,
                &count_type,
                vec![bits, constant],
                Fields::new(),
            );
        }
        flag = int(cx, 1, 1);
    } else {
        flag = zero_is_poison;
    }
    let count = builtin(
        cx,
        operation,
        &format!("llvm.cttz.i{count_bits}"),
        &count_type,
        vec![bits, flag],
    );
    let LlvmType::Integer(result_bits) = ty else {
        panic!("an integer result")
    };
    if *result_bits == count_bits {
        return count;
    }
    let extend = if *result_bits > count_bits {
        GenericOp::Zext
    } else {
        GenericOp::Trunc
    };
    eb(cx, operation, extend, ty, vec![count], Fields::new())
}

fn first_set_lane(cx: Cx<'_, '_>, operation: OperationId) -> Option<ValueId> {
    let name = cx.callee_name(operation).unwrap_or_default();
    let arguments = cx.call_arguments(operation);
    assert!(arguments.len() == 2, "Invalid {name}");
    let mask_type = cx.value_type(arguments[0]);
    let ty = cx.value_type(cx.result(operation));
    let n = lanes(&mask_type);
    let (LlvmType::Vector { element, .. }, LlvmType::Integer(bits)) = (&mask_type, &ty) else {
        panic!("Invalid {name}")
    };
    assert!(**element == i1(), "Invalid {name}");
    if n <= 32 || n == 64 {
        return Some(count_mask_bits(
            cx,
            operation,
            arguments[0],
            arguments[1],
            &ty,
        ));
    }
    let counts_type = vector_of(n, &ty);
    let text: Vec<String> = (0..n).map(|k| format!("i{bits} {}", n - k)).collect();
    let counts = Const::Text(counts_type.clone(), format!("<{}>", text.join(", ")));
    let zero = Const::Text(counts_type.clone(), "zeroinitializer".into());
    let counts = build_constant(cx.context, cx.function, &counts);
    let zero = build_constant(cx.context, cx.function, &zero);
    let selected = eb(
        cx,
        operation,
        GenericOp::Select,
        &counts_type,
        vec![arguments[0], counts, zero],
        Fields::new(),
    );
    let maximum = builtin(
        cx,
        operation,
        &format!("llvm.vector.reduce.umax.v{n}i{bits}"),
        &ty,
        vec![selected],
    );
    let constant = int(cx, *bits, n);
    Some(eb(
        cx,
        operation,
        GenericOp::Sub,
        &ty,
        vec![constant, maximum],
        Fields::new(),
    ))
}

fn last_active_lane(cx: Cx<'_, '_>, operation: OperationId) -> Option<ValueId> {
    let name = cx.callee_name(operation).unwrap_or_default();
    let arguments = cx.call_arguments(operation);
    assert!(arguments.len() == 3, "Invalid {name}");
    let (vector, mask, fallback) = (arguments[0], arguments[1], arguments[2]);
    let ty = cx.value_type(vector);
    let LlvmType::Vector { count, element, .. } = ty.clone() else {
        panic!("Invalid {name}")
    };
    assert!(
        cx.value_type(mask) == vector_of(count, &i1())
            && cx.value_type(fallback) == *element
            && call_result_type(cx, operation) == *element,
        "Invalid {name}"
    );
    let mut result = fallback;
    let mut last = None;
    for n in 0..count {
        let constant = int(cx, 64, n);
        let lane = eb(
            cx,
            operation,
            GenericOp::ExtractElement,
            &element,
            vec![vector, constant],
            Fields::new(),
        );
        let constant = int(cx, 64, n);
        let active = eb(
            cx,
            operation,
            GenericOp::ExtractElement,
            &i1(),
            vec![mask, constant],
            Fields::new(),
        );
        let select = eb(
            cx,
            operation,
            GenericOp::Select,
            &element,
            vec![active, lane, result],
            Fields::new(),
        );
        result = select;
        last = Some(select);
    }
    last
}

fn compare(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    predicate: Predicate,
    left: ValueId,
    right: ValueId,
    ty: &LlvmType,
) -> ValueId {
    eb(
        cx,
        anchor,
        GenericOp::Icmp,
        &vector_of(lanes(ty), &i1()),
        vec![left, right],
        Fields::new().pred(predicate),
    )
}

fn zero_vector(cx: Cx<'_, '_>, ty: &LlvmType) -> ValueId {
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(ty.clone(), "zeroinitializer".into()),
    )
}

fn splat_vector(cx: Cx<'_, '_>, ty: &LlvmType, bits: u32, value: u64) -> ValueId {
    let text: Vec<String> = (0..lanes(ty)).map(|_| format!("i{bits} {value}")).collect();
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(ty.clone(), format!("<{}>", text.join(", "))),
    )
}

fn wide_product(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    signed: bool,
    a: ValueId,
    b: ValueId,
) -> (ValueId, ValueId) {
    let ty = cx.value_type(a);
    let LlvmType::Vector { element, count, .. } = &ty else {
        unreachable!()
    };
    let LlvmType::Integer(bits) = **element else {
        unreachable!()
    };
    let wide = vector_of(*count, &LlvmType::Integer(2 * bits));
    let extend = if signed {
        GenericOp::Sext
    } else {
        GenericOp::Zext
    };
    let wa = eb(cx, anchor, extend, &wide, vec![a], Fields::new());
    let wb = eb(cx, anchor, extend, &wide, vec![b], Fields::new());
    let product = eb(
        cx,
        anchor,
        GenericOp::Mul,
        &wide,
        vec![wa, wb],
        Fields::new(),
    );
    let low = eb(
        cx,
        anchor,
        GenericOp::Trunc,
        &ty,
        vec![product],
        Fields::new(),
    );
    let constant = splat_vector(cx, &wide, 2 * bits, u64::from(bits));
    let shifted = eb(
        cx,
        anchor,
        GenericOp::Lshr,
        &wide,
        vec![product, constant],
        Fields::new(),
    );
    let high = eb(
        cx,
        anchor,
        GenericOp::Trunc,
        &ty,
        vec![shifted],
        Fields::new(),
    );
    if !signed {
        let constant = zero_vector(cx, &ty);
        return (low, compare(cx, anchor, Predicate::Ne, high, constant, &ty));
    }
    let constant = splat_vector(cx, &ty, bits, u64::from(bits - 1));
    let sign = eb(
        cx,
        anchor,
        GenericOp::Ashr,
        &ty,
        vec![low, constant],
        Fields::new(),
    );
    (low, compare(cx, anchor, Predicate::Ne, high, sign, &ty))
}

fn lane_products(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    name: &str,
    a: ValueId,
    b: ValueId,
) -> (ValueId, ValueId) {
    let ty = cx.value_type(a);
    let LlvmType::Vector { element, count, .. } = &ty else {
        unreachable!()
    };
    let LlvmType::Integer(bits) = **element else {
        unreachable!()
    };
    let mask_type = vector_of(*count, &i1());
    let pair = LlvmType::Struct {
        fields: vec![(**element).clone(), i1()],
        packed: false,
    };
    let stem = name.rsplit_once('.').map_or(name, |(s, _)| s);
    let callee = format!("{stem}.i{bits}");
    let mut result = build_undef(cx.context, cx.function, &ty);
    let mut overflow = build_undef(cx.context, cx.function, &mask_type);
    let (mut result_op, mut overflow_op) = (None, None);
    for n in 0..*count {
        let constant = int(cx, 64, n);
        let x = eb(
            cx,
            anchor,
            GenericOp::ExtractElement,
            element,
            vec![a, constant],
            Fields::new(),
        );
        let constant = int(cx, 64, n);
        let y = eb(
            cx,
            anchor,
            GenericOp::ExtractElement,
            element,
            vec![b, constant],
            Fields::new(),
        );
        let call = builtin(cx, anchor, &callee, &pair, vec![x, y]);
        let lane = eb(
            cx,
            anchor,
            GenericOp::ExtractValue,
            element,
            vec![call],
            Fields::new().indices(vec![0]),
        );
        let bit = eb(
            cx,
            anchor,
            GenericOp::ExtractValue,
            &i1(),
            vec![call],
            Fields::new().indices(vec![1]),
        );
        let constant = int(cx, 64, n);
        let r = eb(
            cx,
            anchor,
            GenericOp::InsertElement,
            &ty,
            vec![result, lane, constant],
            Fields::new(),
        );
        let constant = int(cx, 64, n);
        let o = eb(
            cx,
            anchor,
            GenericOp::InsertElement,
            &mask_type,
            vec![overflow, bit, constant],
            Fields::new(),
        );
        result = r;
        overflow = o;
        result_op = Some(r);
        overflow_op = Some(o);
    }
    (result_op.unwrap(), overflow_op.unwrap())
}

/// Read the lanes that `vector`'s readers extract at a constant index from the `insertelement`s
/// that put them in, so that lanes nobody reads need not be computed.
fn forward_lanes(cx: Cx<'_, '_>, result: ValueId) {
    for use_ in cx.context.value(result).uses().to_vec() {
        let crate::ir::OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.operation(user).operands()[0] != use_
            || cx.context.opcode(user) != GenericOp::ExtractElement.id()
        {
            continue;
        }
        let Some(index) =
            matchers::int_constant(cx.context, matchers::data_inputs(cx.context, user)[1]).cloned()
        else {
            continue;
        };
        let mut source = matchers::defining_op(cx.context, result);
        while let Some(op) = source {
            if cx.context.opcode(op) != GenericOp::InsertElement.id() {
                break;
            }
            let inputs = matchers::data_inputs(cx.context, op);
            if matchers::int_constant(cx.context, inputs[2]) == Some(&index) {
                let old = cx.result(user);
                cx.context.replace_uses_with(old, Some(inputs[1]));
                cx.context.invalidate_operation(user);
                break;
            }
            source = matchers::defining_op(cx.context, inputs[0]);
        }
    }
}

fn with_overflow(cx: Cx<'_, '_>, operation: OperationId) {
    let name = cx.callee_name(operation).unwrap_or_default();
    let arguments = cx.call_arguments(operation);
    let ty = call_result_type(cx, operation);
    let LlvmType::Struct { fields, .. } = &ty else {
        panic!("Invalid {name}")
    };
    assert!(fields.len() == 2 && arguments.len() == 2, "Invalid {name}");
    let (vector_type, mask_type) = (&fields[0], &fields[1]);
    assert!(
        matches!(vector_type, LlvmType::Vector { element, .. } if matches!(**element, LlvmType::Integer(_)))
            && *mask_type == vector_of(lanes(vector_type), &i1())
            && arguments.iter().all(|&a| cx.value_type(a) == *vector_type),
        "Invalid {name}"
    );
    let (a, b) = (arguments[0], arguments[1]);
    let kind = name.split('.').nth(1).unwrap_or("").to_string();
    let (result, overflow);
    if kind == "umul" || kind == "smul" {
        let LlvmType::Vector { element, .. } = vector_type else {
            unreachable!()
        };
        let LlvmType::Integer(bits) = **element else {
            unreachable!()
        };
        (result, overflow) = if bits <= 32 {
            wide_product(cx, operation, kind == "smul", a, b)
        } else {
            lane_products(cx, operation, &name, a, b)
        };
    } else {
        let arithmetic = if kind.ends_with("add") {
            GenericOp::Add
        } else {
            GenericOp::Sub
        };
        result = eb(
            cx,
            operation,
            arithmetic,
            vector_type,
            vec![a, b],
            Fields::new(),
        );
        overflow = match kind.as_str() {
            "uadd" => compare(cx, operation, Predicate::Ult, result, a, vector_type),
            "usub" => compare(cx, operation, Predicate::Ult, a, b, vector_type),
            _ => {
                let below = compare(cx, operation, Predicate::Slt, result, a, vector_type);
                let predicate = if kind == "sadd" {
                    Predicate::Slt
                } else {
                    Predicate::Sgt
                };
                let constant = zero_vector(cx, vector_type);
                let sign = compare(cx, operation, predicate, b, constant, vector_type);
                eb(
                    cx,
                    operation,
                    GenericOp::Xor,
                    mask_type,
                    vec![below, sign],
                    Fields::new(),
                )
            }
        };
    }
    let parts = [result, overflow];
    let struct_value = matchers::result_value(cx.context, operation);
    for use_ in cx.context.value(struct_value).uses().to_vec() {
        let crate::ir::OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.opcode(user) != GenericOp::ExtractValue.id() {
            continue;
        }
        let indices = match matchers::generic(cx.context, user) {
            crate::mir::generic::GenericProps::Indices(i) => i.indices.clone(),
            _ => continue,
        };
        if indices == [0] || indices == [1] {
            let old = cx.result(user);
            let new = parts[indices[0] as usize];
            cx.context.replace_uses_with(old, Some(new));
            cx.context.invalidate_operation(user);
        }
    }
    for part in parts {
        forward_lanes(cx, part);
    }
    if !cx.context.value(struct_value).uses().is_empty() {
        let constant = build_undef(cx.context, cx.function, &ty);
        let pair = eb(
            cx,
            operation,
            GenericOp::InsertValue,
            &ty,
            vec![constant, result],
            Fields::new().indices(vec![0]),
        );
        let whole = eb(
            cx,
            operation,
            GenericOp::InsertValue,
            &ty,
            vec![pair, overflow],
            Fields::new().indices(vec![1]),
        );
        replace_pure(cx.context, operation, whole);
    } else {
        // Nothing reads the struct any more; only its state goes on.
        replace_pure(cx.context, operation, result);
    }
}

pub fn vector_intrinsic_rules() -> Vec<RewriteRule<()>> {
    vec![
        RewriteRule::new(|cx, op| {
            let replacement = ordered_reduction(cx, op).expect("a reduction");
            replace_pure(cx.context, op, replacement);
            true
        })
        .on_callee_prefixes(&["llvm.vector.reduce.fadd.", "llvm.vector.reduce.fmul."]),
        RewriteRule::new(|cx, op| {
            let replacement = last_active_lane(cx, op).expect("lanes");
            replace_pure(cx.context, op, replacement);
            true
        })
        .on_callee_prefixes(&["llvm.experimental.vector.extract.last.active."]),
        RewriteRule::new(|cx, op| {
            let replacement = first_set_lane(cx, op).expect("a count");
            replace_pure(cx.context, op, replacement);
            true
        })
        .on_callee_prefixes(&["llvm.experimental.cttz.elts."]),
        RewriteRule::new(|cx, op| {
            let arguments = cx.call_arguments(op);
            if !matches!(cx.value_type(arguments[0]), LlvmType::Vector { .. }) {
                return false;
            }
            with_overflow(cx, op);
            true
        })
        .on_callee_prefixes(&[
            "llvm.uadd.with.overflow.",
            "llvm.usub.with.overflow.",
            "llvm.sadd.with.overflow.",
            "llvm.ssub.with.overflow.",
            "llvm.umul.with.overflow.",
            "llvm.smul.with.overflow.",
        ]),
    ]
}
