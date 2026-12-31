//! The x86 policy for branching and selecting on the parts of an and/or (Python's
//! `x86/isel/branch_conditions.py`): X86TargetLowering's getJumpConditionMergingParams() without
//! CCMP, with operation latencies approximating LLVM's TCK_Latency cost model for x86.
use crate::ir::OperationId;
use crate::isel::branch_conditions::{
    BranchSplitPolicy, rule_select_condition_chain, split_branch_conditions,
};
use crate::isel::rewrite::{RewriteContext, apply_rewrites, matchers, rewrites_of};
use crate::mir::{Context, GenericOp, Module};

/// Roughly what x86's TTI reports as TCK_Latency: 4 for a load (the generic estimate), 3 for
/// floating-point arithmetic and selects and for integer multiplication, nothing for casts that
/// need no instruction and addresses that fold into their users, 1 for the rest.
pub fn latency(context: &Context, operation: OperationId) -> i64 {
    use GenericOp::*;
    let Some(op) = GenericOp::from_id(context.opcode(operation)) else {
        return 1;
    };
    match op {
        Trunc | Bitcast | Ptrtoint | Inttoptr | Gep | PtrAdd | Freeze => 0,
        Load | Fcmp => 4,
        Udiv | Sdiv | Urem | Srem => 20,
        Fdiv | Frem => 11,
        Call | BuiltinCall | InlineAsmCall | Invoke => 40,
        Mul | Fadd | Fsub | Fmul | Fpext | Fptrunc | Sitofp | Uitofp | Fptosi | Fptoui => 3,
        Select
            if matchers::value_type(context, matchers::result_value(context, operation))
                .is_float() =>
        {
            3
        }
        _ => 1,
    }
}

/// Select and branch on the parts of an and/or as LLVM's x86 lowering does.
pub fn split_x86_conditions(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module {
        contexts,
        functions,
        data,
        ..
    } = module;
    let context = &mut contexts[function];
    let mut cx = RewriteContext::new(context, &functions[function], data, ());
    let selects = apply_rewrites(
        &rewrites_of(vec![rule_select_condition_chain()]),
        &mut cx,
        false,
    )?;
    let policy = BranchSplitPolicy::new(latency);
    let branches = split_branch_conditions(&mut cx, &policy);
    Ok(selects || branches)
}

/// Choose profitable conditional scalar FP computations: keep small expressions and
/// FP-conditioned patterns branchless (Python's `x86/isel/lower_selects.py`).
fn profitable(
    context: &Context,
    select: OperationId,
    true_slice: &[OperationId],
    false_slice: &[OperationId],
) -> bool {
    use crate::mir::LlvmType;
    let result = matchers::result_value(context, select);
    if !matches!(
        matchers::value_type(context, result),
        LlvmType::Float | LlvmType::Double
    ) {
        return false;
    }
    let operand = |index: usize| {
        matchers::operand_value(context, context.operation(select).operands()[index])
    };
    let mut condition = operand(0);
    while matchers::matches(context, condition, &[GenericOp::Freeze]) {
        condition = matchers::input_value(context, condition, 0);
    }
    if matchers::matches(context, condition, &[GenericOp::Fcmp]) {
        return false;
    }
    let block = context.operation(select).block;
    for (arm, instructions) in [(1, true_slice), (2, false_slice)] {
        let arithmetic: Vec<OperationId> = instructions
            .iter()
            .copied()
            .filter(|&op| {
                [
                    GenericOp::Fadd,
                    GenericOp::Fsub,
                    GenericOp::Fmul,
                    GenericOp::Fdiv,
                ]
                .iter()
                .any(|o| o.id() == context.opcode(op))
            })
            .collect();
        if arithmetic.is_empty() {
            continue;
        }
        if arithmetic.len() >= 3
            || arithmetic
                .iter()
                .any(|&op| context.opcode(op) == GenericOp::Fdiv.id())
        {
            return true;
        }
        let other = operand(3 - arm);
        if let crate::ir::ValueProducer::Block(owner) = context.value(other).owner
            && Some(owner) == block
            && context.block(owner).incoming().iter().any(|&edge| {
                matchers::operand_value(
                    context,
                    context.edge(edge).operands()[context.value(other).number()],
                ) == result
            })
            && arithmetic
                .iter()
                .any(|&op| matchers::data_inputs(context, op).contains(&other))
        {
            return true;
        }
    }
    false
}

/// FP selects go along with a branch on their condition; an integer conditional move between
/// general registers is cheap.
fn fp_sibling(context: &Context, select: OperationId) -> bool {
    let result = context.operation(select).results()[0];
    matches!(
        matchers::value_type(context, result),
        crate::mir::LlvmType::Float | crate::mir::LlvmType::Double
    )
}

/// Keep small expressions and FP-conditioned patterns branchless.
pub fn lower_x86_selects(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = crate::x86::policy::X86Policy::of_function(&module.functions[function])?;
    if !policy.select_diamonds {
        return Ok(false);
    }
    let Module {
        contexts,
        functions,
        data,
        ..
    } = module;
    let context = &mut contexts[function];
    let mut cx = RewriteContext::new(context, &functions[function], data, ());
    let mut policy = crate::isel::lower_selects::SelectLoweringPolicy::new(&profitable);
    // The selects a profile predicts (LLVM's 99%), and those of a load only the select reads
    // (LLVM's x86-cmov-converter-force-mem-operand).
    policy.predictable_percent = Some(99);
    policy.load_arms = true;
    policy.siblings = Some(&fp_sibling);
    Ok(crate::isel::lower_selects::lower_selects(&mut cx, &policy))
}

/// Choose x86 switch strategies and materialize their CFG before legalization (Python's
/// `x86/isel/lower_switch.py`).
pub fn lower_x86_switches(module: &mut Module, function: usize) -> Result<bool, String> {
    let policy = crate::x86::policy::X86Policy::of_function(&module.functions[function])?;
    let Module {
        contexts,
        functions,
        data,
        target,
        ..
    } = module;
    let context = &mut contexts[function];
    let layout = crate::isel::rewrite::module_layout(target, data.as_ref());
    let mut cx = RewriteContext::new(context, &functions[function], data, ()).with_layout(layout);
    let switch_policy = crate::isel::switch::SwitchLoweringPolicy {
        allow_jump_tables: policy.jump_tables,
        allow_value_tables: false,
        bit_test_cost: 0.0,
        jump_table_cost: 2.0,
        min_table_density: policy.jump_table_density,
        ..Default::default()
    };
    crate::isel::lower_switch::lower_switches(&mut cx, &switch_policy)
}
