use llparse::llvm_analysis::{
    lsr_registers::Registers,
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{BlockId, ValueId};
#[path = "recurrence.rs"]
mod recurrence_format;
pub fn rows(
    analysis: &mut LoopRecurrences<'_>,
    header: BlockId,
    values: &[ValueId],
) -> Result<Vec<String>, RecurrenceError> {
    let module = analysis.module();
    let mut rows = Vec::new();
    for &value in values {
        let Some(name) = module.name_str(value)? else {
            continue;
        };
        let Some(expression) = analysis.describe_any(header, value)? else {
            continue;
        };
        let narrow = expression.start.bits();
        for bits in [narrow + 1, 2 * narrow, 2 * narrow + 1] {
            let extended = Registers::new(analysis, header)?.any_extend(&expression, bits)?;
            let encoded = extended
                .as_ref()
                .map(|r| {
                    format!(
                        "{}\t{}\t{}\t{}",
                        llparse::llvm_print::display_type(module, &r.ty).unwrap(),
                        r.base
                            .and_then(|v| module.name_str(v).unwrap())
                            .unwrap_or("-"),
                        recurrence_format::linear(analysis.expressions(), module, &r.start),
                        recurrence_format::linear(analysis.expressions(), module, &r.step)
                    )
                })
                .unwrap_or_else(|| "-".into());
            rows.push(format!("{name}\textend\t{bits}\t{encoded}"));
        }
    }
    Ok(rows)
}
