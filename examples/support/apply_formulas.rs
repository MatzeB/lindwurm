//! Diagnostic caller-selected solutions; no cost solver is implied.
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan},
    lsr_fixups::group_fixups,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_uses::classify_counter_uses,
    recurrence::LoopRecurrences,
};
use llparse::llvm_ir::{BlockId, DataLayout, FunctionId, Module};
use llparse::llvm_transform::lsr_expand::{
    ApplicationPlan, ApplicationReport, ExpansionInputs, ExpressionExpander,
};
use std::collections::HashMap;
pub fn apply(
    module: &mut Module,
    function: FunctionId,
    header: BlockId,
    layout: &DataLayout,
    choices: &HashMap<usize, usize>,
) -> Result<ApplicationReport, String> {
    let mut analysis = LoopRecurrences::new(module, function, layout).map_err(|e| e.to_string())?;
    let raw = collect_counter_uses(&mut analysis, header).map_err(|e| e.to_string())?;
    let classified =
        classify_counter_uses(&mut analysis, header, &raw.uses).map_err(|e| e.to_string())?;
    let policy = X86StrengthReductionPolicy::default();
    let groups =
        group_fixups(&mut analysis, header, &classified, &policy).map_err(|e| e.to_string())?;
    let inputs =
        CandidateInputs::collect(&mut analysis, header, &classified).map_err(|e| e.to_string())?;
    let mut plan =
        CandidatePlan::new(&mut analysis, &groups, inputs, &policy).map_err(|e| e.to_string())?;
    while plan
        .generate_next(&mut analysis, &policy)
        .map_err(|e| e.to_string())?
        .is_some()
    {}
    if choices.keys().any(|&index| index >= plan.uses().len()) {
        return Err("unknown use index".into());
    }
    let mut selected = Vec::new();
    for (index, use_) in plan.uses().iter().enumerate() {
        let choice = choices.get(&index).copied().unwrap_or(0);
        let formula = use_
            .formulas()
            .get(choice)
            .ok_or_else(|| format!("use {index} has no formula {choice}"))?;
        selected.push((use_.group.clone(), formula.clone()));
    }
    let application = ApplicationPlan::prepare(&mut analysis, header, &selected, &policy)
        .map_err(|e| e.to_string())?;
    let inputs = ExpansionInputs::capture(analysis).map_err(|e| e.to_string())?;
    ExpressionExpander::new(module, function, layout, &inputs)
        .map_err(|e| e.to_string())?
        .apply(&application)
        .map_err(|e| e.to_string())
}
