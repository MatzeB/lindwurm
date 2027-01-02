//! Intrinsics rewritten before quad lowering, half promotion and vector legalization.
use super::generic_build::{
    Const, ResultType, build_constant, build_iconst, build_poison, build_values,
};
use super::half_bits::is_half_type;
use super::rewrite::{RewriteContext, RewriteRule, builder::replace_pure, matchers};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::generic::{Alloca, BinOp, Cast, Fields, Indices, Load, Plain, generic_properties};
use crate::mir::{GenericOp as Op, GenericProps, LlvmType as Ty, Type};
use num_bigint::Sign;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;
const I32: Ty = Ty::Integer(32);

fn element(ty: &Ty) -> &Ty {
    if let Ty::Vector { element, .. } = ty {
        element
    } else {
        ty
    }
}

fn intrinsic_name(ty: &Ty) -> String {
    let prefix = if let Ty::Vector { count, .. } = ty {
        format!("v{count}")
    } else {
        String::new()
    };
    let suffix = match element(ty) {
        Ty::Float => "f32",
        Ty::Double => "f64",
        Ty::X86Fp80 => "f80",
        Ty::Fp128 => "f128",
        _ => unreachable!("floating point"),
    };
    format!("{prefix}{suffix}")
}

pub(super) fn build_math_call(
    cx: Cx<'_, '_>,
    block: BlockId,
    name: &str,
    result: &Ty,
    args: &[ValueId],
) -> ValueId {
    let signature = Ty::Function {
        result: Box::new(result.clone()),
        parameters: args.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    let entry = cx.function.entry(cx.context).unwrap();
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let call = cx.build_external_call(
        block,
        name,
        &signature,
        args,
        Some(state),
        Some(super::call_state::unordered_attributes()),
    );
    cx.result(call)
}

fn float_one(cx: Cx<'_, '_>, ty: &Ty) -> ValueId {
    let lane = element(ty);
    let llvm = lane.to_llvm().unwrap();
    let bits = crate::llvm_ir::floating::exact_integer_bits(llvm.get(), &1.into()).unwrap();
    let text = crate::llvm_print::format_value_literal(llvm.get(), bits).unwrap();
    let constant = if let Ty::Vector { count, .. } = ty {
        let lanes = vec![format!("{lane} {text}"); *count as usize];
        Const::Text(ty.clone(), format!("<{}>", lanes.join(", ")))
    } else {
        Const::Float(ty.clone(), text)
    };
    build_constant(cx.context, cx.function, &constant)
}

/// Square from the least significant digit first, in the order of compiler-rt.
fn expand_powi(for_size: bool, cx: Cx<'_, '_>, call: OperationId) -> bool {
    let args = cx.call_arguments(call);
    let props = matchers::call_view(cx.context, call).unwrap();
    let Some(exponent) =
        matchers::int_constant(cx.context, args[1]).filter(|_| props.bundles.is_empty())
    else {
        return false;
    };
    let negative = exponent.sign() == Sign::Minus;
    let magnitude = exponent.magnitude();
    let digits = magnitude.bits();
    // A quad product itself calls the runtime. For size, stop at seven steps.
    let steps = (digits + magnitude.count_ones()).saturating_sub(1);
    let ty = cx.value_type(args[0]);
    if (element(&ty) == &Ty::Fp128 && steps > 2) || (for_size && steps >= 7) {
        return false;
    }
    let magnitude = magnitude.clone();
    let flags = props.flags;
    let block = cx.block_of(call);
    let binary = |cx: Cx<'_, '_>, op, a, b| {
        cx.build_value(
            block,
            op,
            &ty,
            &[a, b],
            generic_properties(op, Fields::new().flags(flags)).unwrap(),
        )
    };
    let mut result = None;
    let mut square = args[0];
    for bit in 0..digits {
        if magnitude.bit(bit) {
            result = Some(match result {
                None => square,
                Some(product) => binary(cx, Op::Fmul, product, square),
            });
        }
        if bit + 1 < digits {
            square = binary(cx, Op::Fmul, square, square);
        }
    }
    let result = match result {
        None => float_one(cx, &ty),
        Some(product) if negative => {
            let one = float_one(cx, &ty);
            binary(cx, Op::Fdiv, one, product)
        }
        Some(product) => product,
    };
    replace_pure(cx.context, call, result);
    true
}

/// A scalar `llvm.frexp`, `llvm.modf` or `llvm.sincos` as the call of the C library's function
/// (`call_float_pair()`), which this returns for the target to lower as any call. With `extracts`,
/// each `extractvalue` of the pair reads its value instead, for a target without aggregate values;
/// a pair is built only for other readers. `suffix` replaces that of the type's C functions (`l`
/// for an `fp128` that is `long double`).
pub fn lower_float_pair<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    extracts: bool,
    suffix: Option<&str>,
) -> OperationId {
    let name = cx.callee_name(operation).expect("an intrinsic");
    let argument = cx.call_arguments(operation)[0];
    let state = crate::mir::state::input_state(cx.context, operation);
    let input = (!crate::mir::state::is_arbitrary(cx.context, state)).then_some(state);
    let block = cx.block_of(operation);
    let stem = name.split('.').nth(1).unwrap();
    let ([first, second, after], call) =
        call_float_pair_as(cx, block, stem, argument, input, suffix);
    let value = cx.result(operation);
    let pair_type = cx.value_type(value);
    assert!(
        pair_type
            == Ty::Struct {
                fields: vec![cx.value_type(first), cx.value_type(second)],
                packed: false
            },
        "Invalid signature for {name}"
    );
    if extracts {
        for use_ in cx.context.value(value).uses().to_vec() {
            let crate::ir::OperandOwner::Operation(reader) = cx.context.operand(use_).owner else {
                continue;
            };
            if cx.context.opcode(reader) != Op::ExtractValue.id() {
                continue;
            }
            let GenericProps::Indices(record) = matchers::generic(cx.context, reader) else {
                panic!("an extractvalue without its indices")
            };
            let [index] = record.indices[..] else {
                panic!("one index into a pair")
            };
            let member = [first, second][index as usize];
            let read = cx.result(reader);
            cx.context.replace_uses_with(read, Some(member));
            cx.context.invalidate_operation(reader);
        }
    }
    if !cx.context.value(value).uses().is_empty() {
        let pair = build_pair(cx, block, &pair_type, [first, second]);
        cx.context.replace_uses_with(value, Some(pair));
    }
    for result in cx.context.operation(operation).results().to_vec() {
        if cx.context.value(result).ty == Type::State {
            cx.context.replace_uses_with(result, Some(after));
        }
    }
    cx.context.invalidate_operation(operation);
    call
}

/// The library writes one or both results. Order the call and loads from
/// the block state when the intrinsic does not belong to a state chain.
pub fn call_float_pair<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    stem: &str,
    argument: ValueId,
    state: Option<ValueId>,
) -> [ValueId; 3] {
    call_float_pair_as(cx, block, stem, argument, state, None).0
}

fn call_float_pair_as<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    stem: &str,
    argument: ValueId,
    state: Option<ValueId>,
    suffix: Option<&str>,
) -> ([ValueId; 3], OperationId) {
    let ty = cx.value_type(argument);
    let suffix = suffix.unwrap_or(match ty {
        Ty::Float => "f",
        Ty::Double => "",
        Ty::X86Fp80 => "l",
        Ty::Fp128 => "f128",
        _ => unreachable!("scalar libm argument"),
    });
    let stored = if stem == "frexp" { &I32 } else { &ty };
    let entry = cx.function.entry(cx.context).unwrap();
    let mut args = vec![argument];
    let both = stem == "sincos";
    let slots = if both { 2 } else { 1 };
    for _ in 0..slots {
        let one = build_iconst(cx.context, cx.function, I32, 1);
        args.push(
            build_values(
                cx.context,
                entry,
                Op::Alloca,
                [&Ty::Pointer { address_space: 0 }],
                &[one],
                Alloca::new(stored.result_type()),
            )[0],
        );
    }
    let input = state.unwrap_or_else(|| cx.context.block(block).arguments()[0]);
    let call = crate::isel::runtime_calls::build_runtime_call(
        cx,
        block,
        &format!("{stem}{suffix}"),
        if both { &Ty::Void } else { &ty },
        &args,
        Some(input),
        false,
    );
    let mut after = crate::mir::state::state_result(cx.context, call);
    let mut values = Vec::new();
    if !both {
        values.push(cx.result(call));
    }
    let llvm = stored.to_llvm().unwrap();
    let align = cx.layout.abi_alignment(&llvm.types, llvm.get()).unwrap() as i64;
    for &slot in &args[1..] {
        let loaded = build_values(
            cx.context,
            block,
            Op::Load,
            [stored.result_type(), Type::State],
            &[slot, after],
            Load {
                align,
                ..Load::new()
            },
        );
        values.push(loaded[0]);
        after = loaded[1];
    }
    ([values[0], values[1], after], call)
}

pub fn build_pair<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &Ty,
    values: [ValueId; 2],
) -> ValueId {
    let mut pair = build_poison(cx.context, cx.function, ty);
    for (index, value) in values.into_iter().enumerate() {
        pair = cx.build_value(
            block,
            Op::InsertValue,
            ty,
            &[pair, value],
            Indices::new(vec![index as i64]),
        );
    }
    pair
}

fn scalar_pair(cx: Cx<'_, '_>, block: BlockId, stem: &str, arg: ValueId) -> [ValueId; 2] {
    let ty = cx.value_type(arg);
    if is_half_type(&ty) {
        let wide = cx.build_value(block, Op::Fpext, &Ty::Float, &[arg], Cast::new());
        let mut values = scalar_pair(cx, block, stem, wide);
        for value in values.iter_mut().take(if stem == "frexp" { 1 } else { 2 }) {
            *value = cx.build_value(block, Op::Fptrunc, &ty, &[*value], Cast::new());
        }
        return values;
    }
    if ty == Ty::Fp128 {
        let [first, second, _] = call_float_pair(cx, block, stem, arg, None);
        return [first, second];
    }
    let fields = [ty.clone(), if stem == "frexp" { I32 } else { ty.clone() }];
    let pair_ty = Ty::Struct {
        fields: fields.to_vec(),
        packed: false,
    };
    let name = format!(
        "llvm.{stem}.{}{}",
        intrinsic_name(&ty),
        if stem == "frexp" { ".i32" } else { "" }
    );
    let pair = build_math_call(cx, block, &name, &pair_ty, &[arg]);
    [0, 1].map(|i| {
        cx.build_value(
            block,
            Op::ExtractValue,
            &fields[i],
            &[pair],
            Indices::new(vec![i as i64]),
        )
    })
}

fn expand_pair(cx: Cx<'_, '_>, call: OperationId) -> bool {
    let arg = cx.call_arguments(call)[0];
    let ty = cx.value_type(arg);
    if !matchers::call_view(cx.context, call)
        .unwrap()
        .bundles
        .is_empty()
        || (!matches!(ty, Ty::Vector { .. } | Ty::Fp128) && !is_half_type(&ty))
    {
        return false;
    }
    let name = cx.callee_name(call).unwrap();
    let stem = name.split('.').nth(1).unwrap();
    let pair_ty = cx.value_type(cx.result(call));
    let second = if stem != "frexp" {
        ty.clone()
    } else if let Ty::Vector { count, .. } = ty {
        Ty::Vector {
            count,
            scalable: false,
            element: Box::new(I32),
        }
    } else {
        I32
    };
    let fields = [ty.clone(), second];
    assert!(
        pair_ty
            == Ty::Struct {
                fields: fields.to_vec(),
                packed: false
            },
        "Invalid signature for {name}"
    );
    let block = cx.block_of(call);
    let values = if let Ty::Vector { count, element, .. } = &ty {
        let mut values = fields
            .each_ref()
            .map(|t| build_poison(cx.context, cx.function, t));
        for n in 0..*count {
            let index = build_iconst(cx.context, cx.function, Ty::Integer(64), n);
            let lane = cx.build_value(block, Op::ExtractElement, &**element, &[arg, index], Plain);
            let pair = scalar_pair(cx, block, stem, lane);
            for i in 0..2 {
                values[i] = cx.build_value(
                    block,
                    Op::InsertElement,
                    &fields[i],
                    &[values[i], pair[i], index],
                    Plain,
                );
            }
        }
        values
    } else {
        scalar_pair(cx, block, stem, arg)
    };
    let result = build_pair(cx, block, &pair_ty, values);
    replace_pure(cx.context, call, result);
    true
}

fn expand_canonicalize(cx: Cx<'_, '_>, call: OperationId) -> bool {
    let mut value = cx.call_arguments(call)[0];
    let ty = cx.value_type(value);
    let block = cx.block_of(call);
    let half = is_half_type(element(&ty));
    let wide = if half {
        let wide = if let Ty::Vector { count, .. } = ty {
            Ty::Vector {
                count,
                scalable: false,
                element: Box::new(Ty::Float),
            }
        } else {
            Ty::Float
        };
        value = cx.build_value(block, Op::Fpext, &wide, &[value], Cast::new());
        wide
    } else {
        ty.clone()
    };
    let one = float_one(cx, &wide);
    let mut result = if wide == Ty::Fp128 {
        build_math_call(cx, block, "__multf3", &wide, &[value, one])
    } else {
        // Hide the identity from the simplifier until selection.
        let name = format!("llvm.arithmetic.fence.{}", intrinsic_name(&wide));
        let fenced = build_math_call(cx, block, &name, &wide, &[one]);
        cx.build_value(block, Op::Fmul, &wide, &[value, fenced], BinOp::new())
    };
    if half {
        result = cx.build_value(block, Op::Fptrunc, &ty, &[result], Cast::new());
    }
    replace_pure(cx.context, call, result);
    true
}

fn drop_fence(cx: Cx<'_, '_>, call: OperationId) -> bool {
    let value = cx.call_arguments(call)[0];
    let ty = cx.value_type(value);
    if !is_half_type(element(&ty)) && *element(&ty) != Ty::Fp128 {
        return false;
    }
    replace_pure(cx.context, call, value);
    true
}

fn expand_wide_minmax(cx: Cx<'_, '_>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap();
    let stem = name.split('.').nth(1).unwrap();
    let ty = cx.value_type(cx.result(call));
    if !matches!(ty, Ty::Fp128 | Ty::X86Fp80) || matches!(stem, "maxnum" | "minnum") {
        return false;
    }
    let args = cx.call_arguments(call);
    let result = super::expand::float_minmax(
        cx,
        cx.block_of(call),
        stem,
        &ty,
        args[0],
        args[1],
        super::rewrite::matchers::call_view(cx.context, call)
            .unwrap()
            .flags
            .0,
    );
    replace_pure(cx.context, call, result);
    true
}

fn expand_class_test(cx: Cx<'_, '_>, call: OperationId) -> bool {
    let args = cx.call_arguments(call);
    let ty = cx.value_type(args[0]);
    if !is_half_type(element(&ty)) && ty != Ty::Fp128 {
        return false;
    }
    let mask = matchers::int_constant(cx.context, args[1])
        .and_then(|n| i64::try_from(n).ok())
        .unwrap_or_else(|| panic!("Invalid {}", cx.callee_name(call).unwrap()))
        as u64;
    let block = cx.block_of(call);
    let test = |cx: Cx<'_, '_>, arg| {
        super::expand::float_class_test(cx, call, element(&ty), arg, mask).unwrap()
    };
    let result = if let Ty::Vector { count, .. } = &ty {
        let out = cx.value_type(cx.result(call));
        let mut result = build_poison(cx.context, cx.function, &out);
        for n in 0..*count {
            let index = build_iconst(cx.context, cx.function, Ty::Integer(64), n);
            let lane = cx.build_value(
                block,
                Op::ExtractElement,
                element(&ty),
                &[args[0], index],
                Plain,
            );
            let flag = test(cx, lane);
            result = cx.build_value(
                block,
                Op::InsertElement,
                &out,
                &[result, flag, index],
                Plain,
            );
        }
        result
    } else {
        test(cx, args[0])
    };
    replace_pure(cx.context, call, result);
    true
}

fn expand_quad_saturation(cx: Cx<'_, '_>, call: OperationId) -> bool {
    if cx.value_type(cx.call_arguments(call)[0]) != Ty::Fp128 {
        return false;
    }
    let Some(result) = super::expand::expand_saturating_conversion(cx, call).unwrap() else {
        return false;
    };
    replace_pure(cx.context, call, result);
    true
}

fn expand_half_reduction(cx: Cx<'_, '_>, call: OperationId) -> bool {
    if !is_half_type(&cx.value_type(cx.result(call))) {
        return false;
    }
    let result = super::vector_intrinsics::expand_float_reduction(cx, call);
    replace_pure(cx.context, call, result);
    true
}

pub fn math_intrinsic_rules(for_size: bool) -> Vec<RewriteRule<()>> {
    let minmax = super::expand::FLOAT_MINMAX_OPERATIONS.map(|(_, stem)| format!("llvm.{stem}."));
    vec![
        RewriteRule::new("expand_powi", move |cx, op| expand_powi(for_size, cx, op))
            .on_callee_prefixes(&["llvm.powi."]),
        RewriteRule::new("expand_pair", expand_pair).on_callee_prefixes(&[
            "llvm.frexp.",
            "llvm.modf.",
            "llvm.sincos.",
        ]),
        RewriteRule::new("expand_canonicalize", expand_canonicalize)
            .on_callee_prefixes(&["llvm.canonicalize."]),
        RewriteRule::new("drop_fence", drop_fence).on_callee_prefixes(&["llvm.arithmetic.fence."]),
        RewriteRule::new("expand_wide_minmax", expand_wide_minmax)
            .on_callee_prefixes(&minmax.each_ref().map(String::as_str)),
        RewriteRule::new("expand_class_test", expand_class_test)
            .on_callee_prefixes(&["llvm.is.fpclass."]),
        RewriteRule::new("expand_quad_saturation", expand_quad_saturation)
            .on_callee_prefixes(&["llvm.fptosi.sat.", "llvm.fptoui.sat."]),
        RewriteRule::new("expand_half_reduction", expand_half_reduction)
            .on_callee_prefixes(&["llvm.vector.reduce.fadd.", "llvm.vector.reduce.fmul."]),
    ]
}
