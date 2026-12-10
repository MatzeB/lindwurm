use crate::fixup_format::recurrence_format;
use llparse::llvm_analysis::{lsr_fixups::FixupGroups, recurrence::LoopRecurrences};

pub fn formula_rows(
    analysis: &mut LoopRecurrences<'_>,
    groups: &FixupGroups,
) -> Result<Vec<String>, llparse::llvm_analysis::recurrence::RecurrenceError> {
    use llparse::llvm_analysis::{
        lsr_formula::initial_formula, lsr_policy::X86StrengthReductionPolicy,
    };
    let mut rows = Vec::new();
    for (index, group) in groups.groups.iter().enumerate() {
        let formula = initial_formula(analysis, groups.header, &group.expression)?;
        let legal = formula.legal_for(
            analysis,
            groups.header,
            group,
            &X86StrengthReductionPolicy::default(),
        )?;
        let module = analysis.module();
        rows.push(format!(
            "formula\t{index}\t{}\t{legal}\t{}\t{}\t{}\t{}\t{}\t{}",
            formula.is_canonical(),
            formula.has_base_reg(),
            formula.scale(),
            formula
                .base_global
                .and_then(|v| module.name_str(v).unwrap())
                .unwrap_or("-"),
            formula.base_offset,
            formula.unfolded_offset,
            formula.base_regs.len()
        ));
        for (slot, value) in formula.base_regs.iter().enumerate() {
            rows.push(format!(
                "base_reg\t{index}\t{slot}\t{}\t{}\t{}\t{}",
                llparse::llvm_print::display_type(module, &value.ty).unwrap(),
                value
                    .base
                    .and_then(|v| module.name_str(v).unwrap())
                    .unwrap_or("-"),
                recurrence_format::linear(analysis.expressions(), module, &value.start),
                recurrence_format::linear(analysis.expressions(), module, &value.step)
            ));
        }
        if let Some(scaled) = &formula.scaled {
            let value = &scaled.register;
            rows.push(format!(
                "scaled_reg\t{index}\t{}\t{}\t{}\t{}",
                llparse::llvm_print::display_type(module, &value.ty).unwrap(),
                value
                    .base
                    .and_then(|v| module.name_str(v).unwrap())
                    .unwrap_or("-"),
                recurrence_format::linear(analysis.expressions(), module, &value.start),
                recurrence_format::linear(analysis.expressions(), module, &value.step)
            ));
        }
    }
    Ok(rows)
}
