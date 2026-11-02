//! `legalize_x86_vectors` (Python's `x86/isel/vector_legalize.py`), as far as it is ported:
//! vector masks as integer lanes.
use super::policy::X86Policy;
use super::vector_masks::X86MaskTarget;
use crate::isel::rewrite::{RewriteContext, module_layout};
use crate::isel::vector_components::is_constant_operation;
use crate::isel::vector_masks::lower_vector_masks;
use crate::isel::generic_rewrite::signed_low_bits;
use crate::isel::rewrite::builder::{Arg, Const, replace_pure};
use crate::isel::rewrite::{RewriteRule, apply_rewrites, matchers, rewrites_of};
use crate::ir::OperationId;
use crate::mir::{GenericOp, LlvmType, Module};
use num_bigint::BigInt;
use std::collections::HashSet;

pub fn legalize_x86_vectors(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module { context, functions, data, target, .. } = module;
    let policy = X86Policy::for_function_parts(functions, function, target, data.as_ref())?;
    let layout = module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    let target = X86MaskTarget { features: policy.features.clone() };
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            changed |= packed_memory(&mut cx, operation);
        }
    }
    changed |= apply_rewrites(&rewrites_of(vec![rule_narrow_truncated_arithmetic()]), &mut cx, false)?;
    changed |= apply_rewrites(&rewrites_of(vec![rule_truncations_as_shuffles()]), &mut cx, false)?;
    changed |= lower_vector_masks(&mut cx, &target, &HashSet::new());
    // What the pass leaves unused of the constants that were there (`legalize_vectors()`).
    let operations: Vec<_> =
        cx.blocks().into_iter().flat_map(|b| cx.context.block(b).operations().to_vec()).collect();
    for operation in operations {
        if cx.context.is_live(operation)
            && is_constant_operation(cx.context.opcode(operation))
            && cx.context.operation(operation).results().iter().all(|&r| cx.context.value(r).uses().is_empty())
        {
            cx.context.invalidate_operation(operation);
            changed = true;
        }
    }
    Ok(changed)
}

const NARROWABLE: [GenericOp; 6] =
    [GenericOp::Add, GenericOp::Sub, GenericOp::Mul, GenericOp::And, GenericOp::Or, GenericOp::Xor];

/// The integer vector constant `value` truncated to `ty`, or none.
fn truncated_constant(cx: &RewriteContext<'_, ()>, value: crate::ir::ValueId, ty: &LlvmType) -> Option<Const> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant]) || matchers::is_zeroinitializer(cx.context, value) {
        return None;
    }
    let LlvmType::Vector { count, element, .. } = ty else { return None };
    let LlvmType::Integer(bits) = **element else { return None };
    let mut lanes = Vec::new();
    for lane in 0..*count as usize {
        let (_, text) = matchers::vector_constant_lane(cx.context, value, lane)?;
        lanes.push(match text.as_str() {
            "undef" | "poison" => format!("{} undef", element.mir_text()),
            other => format!("{} {}", element.mir_text(), signed_low_bits(&other.parse::<BigInt>().ok()?, bits)),
        });
    }
    Some(Const::Text(ty.clone(), format!("<{}>", lanes.join(", "))))
}

/// Truncate before arithmetic with a constant, or a square, whose result is only truncated:
/// `trunc (add <8 x i64> %x, C)` to `<8 x i32>` becomes `add (trunc %x), (trunc C)`, as LLVM's
/// DAG combiner narrows a binary operation under a truncation when one operand is a constant.
fn narrow_truncated_arithmetic(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let Some(&result) = cx.context.operation(operation).results().first() else { return false };
    let uses = cx.context.value(result).uses().to_vec();
    let users: Vec<OperationId> = uses
        .iter()
        .filter_map(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(o) => Some(o),
            _ => None,
        })
        .collect();
    if users.is_empty()
        || users.len() != uses.len()
        || users.iter().any(|&u| cx.context.opcode(u) != GenericOp::Trunc.id())
    {
        return false;
    }
    let ty = cx.value_type(cx.result(users[0]));
    if !matches!(ty, LlvmType::Vector { .. }) || users.iter().any(|&u| cx.value_type(cx.result(u)) != ty) {
        return false;
    }
    let inputs: Vec<_> = matchers::data_inputs(cx.context, operation).into_iter().take(2).collect();
    let constants: Vec<Option<Const>> = inputs.iter().map(|&v| truncated_constant(cx, v, &ty)).collect();
    let square = cx.context.opcode(operation) == GenericOp::Mul.id() && inputs[0] == inputs[1];
    if constants[0].is_none() && constants[1].is_none() && !square {
        return false;
    }
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("arithmetic");
    for user in users {
        let narrowed: Vec<Arg> = if square {
            let operand = cx.build(GenericOp::Trunc).before(user).fresh().ty(&ty).operand(inputs[0]).emit().expect("trunc");
            vec![Arg::Op(operand), Arg::Op(operand)]
        } else {
            let mut narrowed = Vec::new();
            for (&value, constant) in inputs.iter().zip(&constants) {
                narrowed.push(match constant {
                    None => Arg::Op(cx.build(GenericOp::Trunc).before(user).fresh().ty(&ty).operand(value).emit().expect("trunc")),
                    Some(c) => Arg::Const(c.clone()),
                });
            }
            narrowed
        };
        let made = cx.build(name).before(user).fresh().ty(&ty).operands(narrowed).emit().expect("an operation");
        replace_pure(cx.context, user, &Arg::Op(made));
    }
    cx.context.invalidate_operation(operation);
    true
}

fn rule_narrow_truncated_arithmetic() -> RewriteRule<()> {
    RewriteRule::new(|cx, op| narrow_truncated_arithmetic(cx, op)).on_operations(&NARROWABLE)
}

/// Truncate qword lanes to dwords by a shuffle of the low dwords, as LLVM's x86 lowering does
/// (`combineVectorTruncation()`): `trunc <8 x i64>` to `<8 x i32>` is the even lanes of the vector
/// as `<16 x i32>`.
fn truncation_as_shuffle(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let source = matchers::data_inputs(cx.context, operation)[0];
    let (source_type, ty) = (cx.value_type(source), cx.value_type(cx.result(operation)));
    let (LlvmType::Vector { element: from, .. }, LlvmType::Vector { count: lanes, element: to, .. }) = (&source_type, &ty)
    else {
        return false;
    };
    if **from != LlvmType::Integer(64) || **to != LlvmType::Integer(32) || *lanes < 4 || lanes % 4 != 0 {
        return false;
    }
    let dwords = LlvmType::Vector { count: 2 * lanes, scalable: false, element: Box::new(LlvmType::Integer(32)) };
    let cast = cx.build(GenericOp::Bitcast).before(operation).fresh().ty(&dwords).operand(source).emit().expect("bitcast");
    let index_type = LlvmType::Vector { count: *lanes, scalable: false, element: Box::new(LlvmType::Integer(32)) };
    let indices: Vec<String> = (0..*lanes).map(|i| format!("i32 {}", 2 * i)).collect();
    let mask = Const::Text(index_type, format!("<{}>", indices.join(", ")));
    let shuffle = cx
        .build(GenericOp::ShuffleVector)
        .before(operation)
        .fresh()
        .ty(&ty)
        .operands([Arg::Op(cast), Arg::Const(Const::Poison(dwords)), Arg::Const(mask)])
        .emit()
        .expect("shuffle");
    replace_pure(cx.context, operation, &Arg::Op(shuffle));
    true
}

fn rule_truncations_as_shuffles() -> RewriteRule<()> {
    RewriteRule::new(|cx, op| truncation_as_shuffle(cx, op)).on_operations(&[GenericOp::Trunc])
}

/// Load or store a vector of lanes that are no whole bytes, `<4 x i2>`, as the integer of its
/// bits, which a bitcast takes apart or puts together: the data layout packs such lanes, lane 0 in
/// the low bits on a little-endian target. The access keeps its attributes and its state.
/// Element-wise accesses stay as they are.
fn packed_memory(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    use crate::mir::generic::GenericProps;
    let (value, loading, elementwise) = match matchers::generic(cx.context, operation) {
        GenericProps::Load(record) => (cx.result(operation), true, record.elementwise),
        GenericProps::Store(_) => (matchers::data_inputs(cx.context, operation)[0], false, false),
        _ => return false,
    };
    let ty = cx.value_type(value);
    let LlvmType::Vector { count, element, .. } = &ty else { return false };
    let LlvmType::Integer(lane_bits) = **element else { return false };
    if lane_bits % 8 == 0 || elementwise {
        return false;
    }
    let integer = LlvmType::Integer(lane_bits * *count as u32);
    if !loading {
        let packed = cx.build(GenericOp::Bitcast).before(operation).fresh().ty(&integer).operand(value).emit().expect("bitcast");
        let packed = cx.result(packed);
        let slot = cx.context.operation(operation).operands()[0];
        cx.context.set_operand(slot, Some(packed));
        return true;
    }
    let uses = cx.context.value(value).uses().to_vec();
    cx.context.set_value_type(value, crate::mir::Type::Llvm(integer.mir_text()));
    let block = cx.block_of(operation);
    let operations = cx.context.block(block).operations();
    let after = operations[operations.iter().position(|&o| o == operation).unwrap() + 1];
    let vector = cx.build(GenericOp::Bitcast).before(after).fresh().ty(&ty).operand(value).emit().expect("bitcast");
    let vector = cx.result(vector);
    for use_ in uses {
        cx.context.set_operand(use_, Some(vector));
    }
    true
}
