//! Expand vector intrinsics into other vector operations before vector legalization (Python's
//! `isel/vector_intrinsics.py`): `fadd`/`fmul` reductions, the last active lane, the first
//! set lane of a mask (`cttz.elts`) and vector arithmetic with overflow.
use super::rewrite::builder::{Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{build_constant, build_poison, build_undef};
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

fn scalable(ty: &LlvmType) -> bool {
    match ty {
        LlvmType::Vector { scalable, .. } => *scalable,
        LlvmType::Struct { fields, .. } => fields.iter().any(scalable),
        _ => false,
    }
}

/// Whether `call` takes or gives a scalable vector. The expansions here take fixed vectors apart
/// lane by lane, so they leave such a call alone, and the target refuses its type as it refuses
/// every other scalable value.
fn reads_or_returns_scalable(cx: &RewriteContext<'_, ()>, call: OperationId) -> bool {
    scalable(&call_result_type(cx, call))
        || cx
            .call_arguments(call)
            .into_iter()
            .any(|argument| scalable(&cx.value_type(argument)))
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

fn reduction_lanes(
    cx: Cx<'_, '_>,
    block: crate::ir::BlockId,
    vector: ValueId,
    first: u64,
    count: u64,
) -> ValueId {
    let ty = cx.value_type(vector);
    let LlvmType::Vector {
        count: n,
        ref element,
        ..
    } = ty
    else {
        unreachable!()
    };
    if count == 1 {
        let i = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            first,
        );
        return cx.build_value(
            block,
            GenericOp::ExtractElement,
            element,
            &[vector, i],
            crate::mir::generic::Plain,
        );
    }
    if count == n {
        return vector;
    }
    let indices = (first..first + count)
        .map(|i| format!("i32 {i}"))
        .collect::<Vec<_>>();
    let poison = build_poison(cx.context, cx.function, &ty);
    let mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector_of(count, &LlvmType::Integer(32)),
            format!("<{}>", indices.join(", ")),
        ),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector_of(count, element),
        &[vector, poison, mask],
        crate::mir::generic::Plain,
    )
}

/// Join the high half to the low half, folding the remaining groups of
/// a non-power-of-two vector when their widths match.
fn halving_reduction(
    cx: Cx<'_, '_>,
    block: crate::ir::BlockId,
    mut step: impl FnMut(Cx<'_, '_>, ValueId, ValueId) -> ValueId,
    vector: ValueId,
) -> ValueId {
    let count = lanes(&cx.value_type(vector));
    let mut width = 1 << count.ilog2();
    let mut joined = width;
    let mut result = reduction_lanes(cx, block, vector, 0, width);
    while width > 1 {
        width /= 2;
        let low = reduction_lanes(cx, block, result, 0, width);
        let high = reduction_lanes(cx, block, result, width, width);
        result = step(cx, low, high);
        if count & width != 0 {
            let others = reduction_lanes(cx, block, vector, joined, width);
            result = step(cx, result, others);
            joined += width;
        }
    }
    result
}

pub fn expand_float_reduction(cx: Cx<'_, '_>, operation: OperationId) -> ValueId {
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
    let LlvmType::Vector {
        count,
        element,
        scalable: false,
    } = ty
    else {
        panic!("Invalid vector reduction {name}")
    };
    use super::simplify::context::{
        FLAG_NINF, FLAG_NNAN, FLAG_NSZ, FLAG_REASSOC, SimplifyState, Term,
    };
    use super::simplify::floating::{is_any_zero, is_fp_one, is_positive_zero};
    let flags = matchers::call_view(cx.context, operation).unwrap().flags.0;
    if flags & FLAG_REASSOC != 0 {
        let flags = flags & !(FLAG_NNAN | FLAG_NINF);
        let block = cx.block_of(operation);
        let props = crate::mir::generic::BinOp {
            flags: crate::mir::generic::Flags(flags),
            ..Default::default()
        };
        let result = halving_reduction(
            cx,
            block,
            |cx, low, high| {
                cx.build_value(block, step, cx.value_type(low), &[low, high], props.clone())
            },
            vector,
        );
        let env = super::generic_simplify::SimplifyEnv::new(cx.function, cx.data.as_ref(), false);
        let state = SimplifyState::sharing(cx.initializers.as_ref());
        let sx = env.context(cx, &state);
        let term = Term::Value(start);
        let neutral = if step == GenericOp::Fmul {
            is_fp_one(&sx, &term)
        } else {
            is_any_zero(&sx, &term) && (flags & FLAG_NSZ != 0 || !is_positive_zero(&sx, &term))
        };
        if neutral {
            return result;
        }
        return cx.build_value(block, step, &element, &[start, result], props);
    }
    let mut result = start;
    for n in 0..count {
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let lane = cx.build_value(
            cx.block_of(operation),
            GenericOp::ExtractElement,
            &element,
            &[vector, constant],
            crate::mir::generic::Plain,
        );
        result = cx.build_value(
            cx.block_of(operation),
            step,
            &element,
            &[result, lane],
            crate::mir::generic::BinOp::new(),
        );
    }
    result
}

fn minmax_vector(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Vector { element, .. } if matches!(**element, LlvmType::Float | LlvmType::Double))
}

fn float_minmax_reduction(cx: Cx<'_, '_>, op: OperationId) -> bool {
    if reads_or_returns_scalable(cx, op) {
        return false;
    }
    let vector = cx.call_arguments(op)[0];
    if !minmax_vector(&cx.value_type(vector)) {
        return false;
    }
    let name = cx.callee_name(op).unwrap();
    let kind = name.split('.').nth(3).unwrap();
    let &(_, stem) = super::expand::FLOAT_MINMAX_OPERATIONS
        .iter()
        .find(|(k, _)| *k == kind)
        .unwrap();
    let block = cx.block_of(op);
    let flags = matchers::call_view(cx.context, op).unwrap().flags.0;
    let result = halving_reduction(
        cx,
        block,
        |cx, low, high| {
            super::expand::float_minmax(cx, block, stem, &cx.value_type(low), low, high, flags)
        },
        vector,
    );
    replace_pure(cx.context, op, result);
    true
}

fn float_minmax(cx: Cx<'_, '_>, op: OperationId) -> bool {
    if reads_or_returns_scalable(cx, op) {
        return false;
    }
    let ty = cx.value_type(cx.result(op));
    if !minmax_vector(&ty) {
        return false;
    }
    let name = cx.callee_name(op).unwrap();
    let stem = name.split('.').nth(1).unwrap();
    let args = cx.call_arguments(op);
    let flags = matchers::call_view(cx.context, op).unwrap().flags.0;
    let result =
        super::expand::float_minmax(cx, cx.block_of(op), stem, &ty, args[0], args[1], flags);
    replace_pure(cx.context, op, result);
    true
}

fn count_mask_bits(
    cx: Cx<'_, '_>,
    operation: OperationId,
    mask: ValueId,
    zero_is_poison: ValueId,
    ty: &LlvmType,
) -> ValueId {
    let mask_lanes = lanes(&cx.value_type(mask));
    let mut bits = cx.build_value(
        cx.block_of(operation),
        GenericOp::Bitcast,
        LlvmType::Integer(mask_lanes as u32),
        &[mask],
        crate::mir::generic::Cast::new(),
    );
    let count_bits = (mask_lanes as u32).max(32);
    let count_type = LlvmType::Integer(count_bits);
    let flag: ValueId;
    if mask_lanes < 32 {
        bits = cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &count_type,
            &[bits],
            crate::mir::generic::Cast::new(),
        );
        if matchers::int_constant(cx.context, zero_is_poison) != Some(&BigInt::from(1)) {
            let constant = crate::isel::generic_build::build_iconst(
                cx.context,
                cx.function,
                LlvmType::Integer(count_bits),
                BigInt::from(1) << mask_lanes,
            );
            bits = cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &count_type,
                &[bits, constant],
                crate::mir::generic::BinOp::new(),
            );
        }
        flag = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(1),
            1,
        );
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
    cx.build_value(
        cx.block_of(operation),
        extend,
        ty,
        &[count],
        crate::mir::generic::generic_properties(extend, Fields::new())
            .expect("a well-formed record"),
    )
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
    let selected = cx.build_value(
        cx.block_of(operation),
        GenericOp::Select,
        &counts_type,
        &[arguments[0], counts, zero],
        crate::mir::generic::Select::new(),
    );
    let maximum = builtin(
        cx,
        operation,
        &format!("llvm.vector.reduce.umax.v{n}i{bits}"),
        &ty,
        vec![selected],
    );
    let constant = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(*bits),
        n,
    );
    Some(cx.build_value(
        cx.block_of(operation),
        GenericOp::Sub,
        &ty,
        &[constant, maximum],
        crate::mir::generic::BinOp::new(),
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
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let lane = cx.build_value(
            cx.block_of(operation),
            GenericOp::ExtractElement,
            &element,
            &[vector, constant],
            crate::mir::generic::Plain,
        );
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let active = cx.build_value(
            cx.block_of(operation),
            GenericOp::ExtractElement,
            i1(),
            &[mask, constant],
            crate::mir::generic::Plain,
        );
        let select = cx.build_value(
            cx.block_of(operation),
            GenericOp::Select,
            &element,
            &[active, lane, result],
            crate::mir::generic::Select::new(),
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
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        vector_of(lanes(ty), &i1()),
        &[left, right],
        crate::mir::generic::Compare::new(predicate),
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
    let wa = cx.build_value(
        cx.block_of(anchor),
        extend,
        &wide,
        &[a],
        crate::mir::generic::generic_properties(extend, Fields::new())
            .expect("a well-formed record"),
    );
    let wb = cx.build_value(
        cx.block_of(anchor),
        extend,
        &wide,
        &[b],
        crate::mir::generic::generic_properties(extend, Fields::new())
            .expect("a well-formed record"),
    );
    let product = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Mul,
        &wide,
        &[wa, wb],
        crate::mir::generic::BinOp::new(),
    );
    let low = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Trunc,
        &ty,
        &[product],
        crate::mir::generic::Cast::new(),
    );
    let constant = splat_vector(cx, &wide, 2 * bits, u64::from(bits));
    let shifted = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Lshr,
        &wide,
        &[product, constant],
        crate::mir::generic::BinOp::new(),
    );
    let high = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Trunc,
        &ty,
        &[shifted],
        crate::mir::generic::Cast::new(),
    );
    if !signed {
        let constant = zero_vector(cx, &ty);
        return (low, compare(cx, anchor, Predicate::Ne, high, constant, &ty));
    }
    let constant = splat_vector(cx, &ty, bits, u64::from(bits - 1));
    let sign = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Ashr,
        &ty,
        &[low, constant],
        crate::mir::generic::BinOp::new(),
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
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let x = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractElement,
            element,
            &[a, constant],
            crate::mir::generic::Plain,
        );
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let y = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractElement,
            element,
            &[b, constant],
            crate::mir::generic::Plain,
        );
        let call = builtin(cx, anchor, &callee, &pair, vec![x, y]);
        let lane = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractValue,
            element,
            &[call],
            crate::mir::generic::Indices::new(vec![0]),
        );
        let bit = cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractValue,
            i1(),
            &[call],
            crate::mir::generic::Indices::new(vec![1]),
        );
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let r = cx.build_value(
            cx.block_of(anchor),
            GenericOp::InsertElement,
            &ty,
            &[result, lane, constant],
            crate::mir::generic::Plain,
        );
        let constant = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(64),
            n,
        );
        let o = cx.build_value(
            cx.block_of(anchor),
            GenericOp::InsertElement,
            &mask_type,
            &[overflow, bit, constant],
            crate::mir::generic::Plain,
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
        result = cx.build_value(
            cx.block_of(operation),
            arithmetic,
            vector_type,
            &[a, b],
            crate::mir::generic::generic_properties(arithmetic, Fields::new())
                .expect("a well-formed record"),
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
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Xor,
                    mask_type,
                    &[below, sign],
                    crate::mir::generic::BinOp::new(),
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
        let pair = cx.build_value(
            cx.block_of(operation),
            GenericOp::InsertValue,
            &ty,
            &[constant, result],
            crate::mir::generic::Indices::new(vec![0]),
        );
        let whole = cx.build_value(
            cx.block_of(operation),
            GenericOp::InsertValue,
            &ty,
            &[pair, overflow],
            crate::mir::generic::Indices::new(vec![1]),
        );
        replace_pure(cx.context, operation, whole);
    } else {
        // Nothing reads the struct any more; only its state goes on.
        replace_pure(cx.context, operation, result);
    }
}

/// A fixed-vector splice of a constant offset is a shuffle.
fn fixed_vector_splice(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector {
        count: lanes,
        scalable: false,
        ..
    } = ty
    else {
        return false;
    };
    let arguments = cx.call_arguments(operation);
    let (first, second, offset) = (arguments[0], arguments[1], arguments[2]);
    let Some(count) = matchers::int_constant(cx.context, offset).cloned() else {
        return false;
    };
    let name = cx.callee_name(operation).expect("an intrinsic");
    let negative = count < BigInt::from(0);
    let width = BigInt::from(lanes);
    let start = if name.starts_with("llvm.vector.splice.right.") {
        if negative {
            BigInt::from(-1)
        } else {
            &width - count
        }
    } else if negative && !name.starts_with("llvm.vector.splice.left.") {
        // LLVM 21 used one intrinsic and signed offsets for both directions.
        &width + count
    } else {
        count
    };
    let block = cx.block_of(operation);
    let result = match u64::try_from(start).ok().filter(|&start| start <= lanes) {
        None => build_poison(cx.context, cx.function, &ty),
        Some(start) => {
            let indices: Vec<String> = (start..start + lanes).map(|i| format!("i32 {i}")).collect();
            let mask = build_constant(
                cx.context,
                cx.function,
                &Const::Text(
                    LlvmType::Vector {
                        count: lanes,
                        scalable: false,
                        element: Box::new(LlvmType::Integer(32)),
                    },
                    format!("<{}>", indices.join(", ")),
                ),
            );
            cx.build_value(
                block,
                GenericOp::ShuffleVector,
                &ty,
                &[first, second, mask],
                crate::mir::generic::Plain,
            )
        }
    };
    replace_pure(cx.context, operation, result);
    true
}

/// `llvm.scmp` and `llvm.ucmp` of vectors: -1, 0 or 1 in each lane, the mask of `a < b` minus that of
/// `a > b`, whose lanes are 0 and -1. Both comparisons read one choice of an undefined lane.
fn three_way_compare(cx: Cx<'_, '_>, call: OperationId) -> bool {
    if reads_or_returns_scalable(cx, call) {
        return false;
    }
    let name = cx.callee_name(call).unwrap_or_default();
    let result_type = cx.value_type(cx.result(call));
    let arguments = cx.call_arguments(call);
    let ty = cx.value_type(arguments[0]);
    let (LlvmType::Vector { count, element, .. }, LlvmType::Vector { .. }) = (&result_type, &ty)
    else {
        return false; // `expand_three_way_compare()`
    };
    let LlvmType::Integer(bits) = **element else {
        panic!("integer lanes")
    };
    // Lanes of less than a byte are computed in bytes.
    let computed = if bits < 8 {
        vector_of(*count, &LlvmType::Integer(8))
    } else {
        result_type.clone()
    };
    let block = cx.block_of(call);
    let frozen = [arguments[0], arguments[1]].map(|value| {
        cx.build_value(
            block,
            GenericOp::Freeze,
            &ty,
            &[value],
            crate::mir::generic::Plain,
        )
    });
    let predicates = if name.starts_with("llvm.scmp.") {
        [Predicate::Slt, Predicate::Sgt]
    } else {
        [Predicate::Ult, Predicate::Ugt]
    };
    let masks = predicates.map(|predicate| {
        let compare = cx.build_value(
            block,
            GenericOp::Icmp,
            vector_of(lanes(&ty), &i1()),
            &frozen,
            crate::mir::generic::Compare::new(predicate),
        );
        cx.build_value(
            block,
            GenericOp::Sext,
            &computed,
            &[compare],
            crate::mir::generic::Cast::new(),
        )
    });
    let mut result = cx.build_value(
        block,
        GenericOp::Sub,
        &computed,
        &masks,
        crate::mir::generic::BinOp::new(),
    );
    if computed != result_type {
        result = cx.build_value(
            block,
            GenericOp::Trunc,
            &result_type,
            &[result],
            crate::mir::generic::Cast::new(),
        );
    }
    replace_pure(cx.context, call, result);
    true
}

pub fn float_reductions() -> RewriteRule<()> {
    RewriteRule::new("R_FLOAT_REDUCTIONS", |cx, op| {
        if reads_or_returns_scalable(cx, op) {
            return false;
        }
        let replacement = expand_float_reduction(cx, op);
        replace_pure(cx.context, op, replacement);
        true
    })
    .on_callee_prefixes(&["llvm.vector.reduce.fadd.", "llvm.vector.reduce.fmul."])
}

pub fn vector_intrinsic_rules() -> Vec<RewriteRule<()>> {
    vec![
        RewriteRule::new("_three_way_compare", three_way_compare)
            .on_callee_prefixes(&["llvm.scmp.", "llvm.ucmp."]),
        RewriteRule::new("_fixed_vector_splice", fixed_vector_splice)
            .on_callee_prefixes(&["llvm.vector.splice.", "llvm.experimental.vector.splice."]),
        RewriteRule::new("R_FLOAT_MINMAX_REDUCTIONS", float_minmax_reduction).on_callee_prefixes(
            &[
                "llvm.vector.reduce.fmax.",
                "llvm.vector.reduce.fmin.",
                "llvm.vector.reduce.fmaximum.",
                "llvm.vector.reduce.fminimum.",
            ],
        ),
        RewriteRule::new("R_FLOAT_MINMAX", float_minmax).on_callee_prefixes(&[
            "llvm.maxnum.",
            "llvm.minnum.",
            "llvm.maximum.",
            "llvm.minimum.",
            "llvm.maximumnum.",
            "llvm.minimumnum.",
        ]),
        RewriteRule::new("R_LAST_ACTIVE_LANE", |cx, op| {
            if reads_or_returns_scalable(cx, op) {
                return false;
            }
            let replacement = last_active_lane(cx, op).expect("lanes");
            replace_pure(cx.context, op, replacement);
            true
        })
        .on_callee_prefixes(&["llvm.experimental.vector.extract.last.active."]),
        RewriteRule::new("R_FIRST_SET_LANE", |cx, op| {
            if reads_or_returns_scalable(cx, op) {
                return false;
            }
            let replacement = first_set_lane(cx, op).expect("a count");
            replace_pure(cx.context, op, replacement);
            true
        })
        .on_callee_prefixes(&["llvm.experimental.cttz.elts."]),
        RewriteRule::new("R_VECTOR_WITH_OVERFLOW", |cx, op| {
            if reads_or_returns_scalable(cx, op) {
                return false;
            }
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
