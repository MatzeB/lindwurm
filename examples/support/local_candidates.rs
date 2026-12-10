use crate::recurrence_format;
use llparse::llvm_analysis::{
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationError, GenerationOptions},
    lsr_fixups::FixupGroups,
    lsr_policy::X86StrengthReductionPolicy,
    recurrence::LoopRecurrences,
};
fn snapshot(analysis: &LoopRecurrences<'_>, plan: &CandidatePlan, stage: &str) -> Vec<String> {
    let module = analysis.module();
    let mut rows = Vec::new();
    for (index, use_) in plan.uses().iter().enumerate() {
        rows.push(format!(
            "candidates\t{stage}\t{index}\t{}\t{}\t{}",
            use_.group.kind.as_str(),
            use_.formulas().len(),
            use_.registers().len()
        ));
        for (position, formula) in use_.formulas().iter().enumerate() {
            let registers = formula
                .registers()
                .map(|r| {
                    format!(
                        "{}~{}~{}~{}",
                        llparse::llvm_print::display_type(module, &r.ty).unwrap(),
                        r.base
                            .and_then(|v| module.name_str(v).unwrap())
                            .unwrap_or("-"),
                        recurrence_format::linear(analysis.expressions(), module, &r.start),
                        recurrence_format::linear(analysis.expressions(), module, &r.step)
                    )
                })
                .collect::<Vec<_>>()
                .join("|");
            rows.push(format!(
                "candidate\t{stage}\t{index}\t{position}\t{}\t{}\t{}\t{}\t{}\t{}\t{}",
                formula.has_base_reg(),
                formula.scale(),
                formula
                    .base_global
                    .and_then(|v| module.name_str(v).unwrap())
                    .unwrap_or("-"),
                formula.base_offset,
                formula.unfolded_offset,
                formula.base_regs.len(),
                if registers.is_empty() {
                    "-"
                } else {
                    &registers
                }
            ));
        }
    }
    if stage == "cross_use_offset" {
        for (index, register) in plan.register_uses().registers().iter().enumerate() {
            let users = plan
                .register_uses()
                .indices(register)
                .unwrap()
                .iter()
                .map(ToString::to_string)
                .collect::<Vec<_>>()
                .join(",");
            rows.push(format!(
                "register_use\t{index}\t{users}\t{}~{}~{}~{}",
                llparse::llvm_print::display_type(module, &register.ty).unwrap(),
                register
                    .base
                    .and_then(|v| module.name_str(v).unwrap())
                    .unwrap_or("-"),
                recurrence_format::linear(analysis.expressions(), module, &register.start),
                recurrence_format::linear(analysis.expressions(), module, &register.step)
            ));
        }
    }
    rows
}
pub fn rows(
    analysis: &mut LoopRecurrences<'_>,
    groups: &FixupGroups,
    inputs: CandidateInputs,
    options: GenerationOptions,
) -> Result<Vec<String>, GenerationError> {
    let list = |values: Vec<String>| {
        if values.is_empty() {
            "-".to_string()
        } else {
            values.join(",")
        }
    };
    let mut rows = vec![format!(
        "inputs\t{}\t{}",
        list(inputs.factors.iter().map(ToString::to_string).collect()),
        list(inputs.types.iter().map(ToString::to_string).collect())
    )];
    let policy = X86StrengthReductionPolicy::default();
    let mut plan = CandidatePlan::new_with_options(analysis, groups, inputs, &policy, options)?;
    rows.extend(snapshot(analysis, &plan, "initial"));
    while let Some(stage) = plan.generate_next(analysis, &policy)? {
        rows.extend(snapshot(analysis, &plan, stage.as_str()));
    }
    Ok(rows)
}
