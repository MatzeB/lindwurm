//! Contract single-use products into sums, unless the longer latency of an
//! FMA would lengthen a loop-carried dependency.
use super::generic_rewrite::{Cx, GenericExtra, ensure_loops};
use super::recurrences::{FloatLatencies, cycles_around_loop};
use super::rewrite::{RewriteContext, RewriteRule, builder::replace_pure, matchers as g};
use super::simplify::context::{FLAG_CONTRACT, FLAG_NINF, FLAG_NNAN, FLAG_NSZ, FLAG_REASSOC};
use crate::ir::{OpId, OperationId, ValueId};
use crate::mir::{
    Context, GenericOp, GenericProps, LlvmType,
    generic::{FMA, Flags},
};

fn flags(c: &Context, op: OperationId) -> u32 {
    match g::generic(c, op) {
        GenericProps::BinOp(p) => p.flags.0,
        GenericProps::FNeg(p) => p.flags.0,
        GenericProps::FMA(p) => p.flags.0,
        _ => 0,
    }
}

fn slows_recurrence(
    cx: Cx<'_, '_>,
    total: OperationId,
    product: OperationId,
    addend: ValueId,
    latencies: Option<FloatLatencies>,
) -> bool {
    let Some(l) = latencies.filter(|l| l.fused > l.add) else {
        return false;
    };
    ensure_loops(cx);
    let loops = cx.extra.loops.as_ref().unwrap();
    let cycles = |v| cycles_around_loop(cx.context, loops, total, v, l);
    let Some(by_addend) = cycles(addend) else {
        return false;
    };
    let Some(by_factors) = g::data_inputs(cx.context, product)
        .into_iter()
        .filter_map(cycles)
        .max()
    else {
        return true;
    };
    let separate = by_addend.max(by_factors + l.multiply) + l.add;
    by_addend.max(by_factors) + l.fused > separate
}

fn fused(
    cx: Cx<'_, '_>,
    total: OperationId,
    product: OperationId,
    addend: ValueId,
    props: FMA,
) -> ValueId {
    let inputs = g::data_inputs(cx.context, product);
    let ty = cx.value_type(cx.result(total));
    cx.build_value(
        cx.block_of(total),
        GenericOp::Fma,
        ty,
        &[inputs[0], inputs[1], addend],
        props,
    )
}

/// Remove dead links immediately so their factors' loads can fold.
fn discard(c: &mut Context, value: ValueId, negations: &[OpId]) {
    let mut pending = vec![value];
    while let Some(v) = pending.pop() {
        let Some(op) = g::defining_op(c, v) else {
            continue;
        };
        let code = c.opcode(op);
        if !c.value(v).uses().is_empty()
            || !(code == GenericOp::Fmul.id()
                || code == GenericOp::Fma.id()
                || negations.contains(&code))
        {
            continue;
        }
        pending.extend(g::data_inputs(c, op));
        c.invalidate_operation(op);
    }
}

fn shared_flags(c: &Context, total: OperationId, product: OperationId) -> Flags {
    Flags(flags(c, total) & flags(c, product) & !(FLAG_NNAN | FLAG_NINF))
}

/// Half precision is enabled for scalars only, on targets with native half FMA.
fn fused_type(ty: &LlvmType, scalar_half: bool) -> bool {
    let lane = match ty {
        LlvmType::Vector { element, .. } => element.as_ref(),
        _ => ty,
    };
    matches!(lane, LlvmType::Float | LlvmType::Double) || (scalar_half && *ty == LlvmType::Half)
}

fn contract_sum(
    cx: Cx<'_, '_>,
    total: OperationId,
    latencies: Option<FloatLatencies>,
    negations: &[OpId],
    scalar_half: bool,
) -> bool {
    let f = flags(cx.context, total);
    if f & FLAG_CONTRACT == 0 {
        return false;
    }
    let ty = cx.value_type(cx.result(total));
    if !fused_type(&ty, scalar_half) {
        return false;
    }
    let inputs = g::data_inputs(cx.context, total);
    if inputs[0] == inputs[1] {
        return false;
    }
    let sub = cx.context.opcode(total) == GenericOp::Fsub.id();
    for n in 0..2 {
        let taken = inputs[n];
        let addend = inputs[1 - n];
        let c = &*cx.context;
        if c.value(taken).uses().len() != 1 {
            continue;
        }
        let negated = g::defining_op(c, taken).is_some_and(|op| negations.contains(&c.opcode(op)));
        let value = if negated {
            g::input_value(c, taken, 0)
        } else {
            taken
        };
        let Some(product) = g::defining_op(c, value) else {
            continue;
        };
        if c.value(value).uses().len() != 1
            || c.opcode(product) != GenericOp::Fmul.id()
            || flags(c, product) & FLAG_CONTRACT == 0
            || c.operation(product).block != c.operation(total).block
            || slows_recurrence(cx, total, product, addend, latencies)
        {
            continue;
        }
        let props = FMA {
            negate_product: negated != (sub && n == 1),
            negate_addend: sub && n == 0,
            flags: shared_flags(cx.context, total, product),
        };
        let result = fused(cx, total, product, addend, props);
        replace_pure(cx.context, total, result);
        discard(cx.context, taken, negations);
        return true;
    }
    f & FLAG_REASSOC != 0 && contract_into_chain(cx, total, &inputs, latencies)
}

/// Reassociate (a*b + c*d) + e through any number of single-use FMAs.
fn contract_into_chain(
    cx: Cx<'_, '_>,
    total: OperationId,
    inputs: &[ValueId],
    latencies: Option<FloatLatencies>,
) -> bool {
    let total_flags = flags(cx.context, total);
    let sub = cx.context.opcode(total) == GenericOp::Fsub.id();
    for n in 0..2 {
        let rest = inputs[1 - n];
        let mut sign = sub && n == 1;
        let mut links = Vec::new();
        let mut value = inputs[n];
        let c = &*cx.context;
        let mut negated_sum = false;
        while let Some(op) = g::defining_op(c, value)
            && c.opcode(op) == GenericOp::Fma.id()
            && c.operation(op).block == c.operation(total).block
            && c.value(value).uses().len() == 1
            && let GenericProps::FMA(props) = g::generic(c, op)
            && props.flags.0 & FLAG_REASSOC != 0
        {
            negated_sum |= sign;
            links.push((op, sign != props.negate_product));
            sign ^= props.negate_addend;
            value = g::input_value(c, value, 2);
        }
        let Some(product) = g::defining_op(c, value) else {
            continue;
        };
        if links.is_empty()
            || c.opcode(product) != GenericOp::Fmul.id()
            || flags(c, product) & FLAG_CONTRACT == 0
            || flags(c, product) & FLAG_REASSOC == 0
            || c.operation(product).block != c.operation(total).block
            || c.value(value).uses().len() != 1
        {
            continue;
        }
        if let Some(l) = latencies {
            ensure_loops(cx);
            if cycles_around_loop(cx.context, cx.extra.loops.as_ref().unwrap(), total, rest, l)
                .is_some()
            {
                continue;
            }
        }
        // Moving a minus inside a sum can change the sign of exact zero.
        if negated_sum && total_flags & FLAG_NSZ == 0 {
            continue;
        }
        let props = FMA {
            negate_product: sign,
            negate_addend: sub && n == 0,
            flags: shared_flags(cx.context, total, product),
        };
        let mut result = fused(cx, total, product, rest, props);
        for (op, negate_product) in links.into_iter().rev() {
            let props = FMA {
                negate_product,
                negate_addend: false,
                flags: Flags(total_flags & flags(cx.context, op)),
            };
            result = fused(cx, total, op, result, props);
        }
        replace_pure(cx.context, total, result);
        discard(cx.context, inputs[n], &[]);
        return true;
    }
    false
}

fn negate_fused(cx: Cx<'_, '_>, negation: OperationId) -> bool {
    let value = g::data_inputs(cx.context, negation)[0];
    let Some(op) = g::defining_op(cx.context, value) else {
        return false;
    };
    if flags(cx.context, negation) & FLAG_NSZ == 0
        || cx.context.opcode(op) != GenericOp::Fma.id()
        || cx.context.value(value).uses().len() != 1
    {
        return false;
    }
    let GenericProps::FMA(props) = g::generic(cx.context, op) else {
        return false;
    };
    let props = FMA {
        negate_product: !props.negate_product,
        negate_addend: !props.negate_addend,
        ..props.clone()
    };
    let result = fused(cx, op, op, g::input_value(cx.context, value, 2), props);
    replace_pure(cx.context, negation, result);
    discard(cx.context, value, &[]);
    true
}

pub fn rules(
    latencies: Option<[u32; 3]>,
    lowered: OpId,
    scalar_half: bool,
) -> [RewriteRule<GenericExtra>; 2] {
    let latencies = latencies.map(|[add, multiply, fused]| FloatLatencies {
        add,
        multiply,
        fused,
    });
    [
        RewriteRule::new("R_NEGATE_FUSED", negate_fused).on_operations(&[GenericOp::Fneg]),
        RewriteRule::new("contract_sum", move |cx, op| {
            contract_sum(
                cx,
                op,
                latencies,
                &[GenericOp::Fneg.id(), lowered],
                scalar_half,
            )
        })
        .on_operations(&[GenericOp::Fadd, GenericOp::Fsub]),
    ]
}

/// A native fused multiply-add of `llvm.fma` and `llvm.fmuladd` of floats or doubles, or of
/// vectors of them: one `g.fma`, whose signs the negations of its operands then fold into
/// (Python's `_form_native_fma`).
fn form_native_fma<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    scalar_half: bool,
) -> bool {
    let view = g::call_view(cx.context, operation).expect("a call");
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
    if !fused_type(&ty, scalar_half) {
        return false;
    }
    let (lane, vector) = match &*ty {
        LlvmType::Vector { count, element, .. } => (&**element, format!("v{count}")),
        other => (other, String::new()),
    };
    let width = match lane {
        LlvmType::Half => 16,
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
    let flags = Flags(view.flags.0 & !(FLAG_NNAN | FLAG_NINF));
    let fused = cx.build_value(
        block,
        GenericOp::Fma,
        &*ty,
        &arguments,
        FMA {
            flags,
            ..FMA::new()
        },
    );
    replace_pure(cx.context, operation, fused);
    true
}

pub fn rule_form_fma<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_FORM_FMA", |cx, op| form_native_fma(cx, op, false))
        .on_callees(&["llvm.fmuladd.f32", "llvm.fmuladd.f64"])
        .on_callee_prefixes(&["llvm.fma.", "llvm.fmuladd.v"])
}

pub fn rule_form_fma_half<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_FORM_FMA_HALF", |cx, op| form_native_fma(cx, op, true))
        .on_callees(&["llvm.fmuladd.f16", "llvm.fmuladd.f32", "llvm.fmuladd.f64"])
        .on_callee_prefixes(&["llvm.fma.", "llvm.fmuladd.v"])
}
