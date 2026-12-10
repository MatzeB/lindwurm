use llparse::llvm_analysis::{
    lsr_registers::{Register, Registers},
    recurrence::{LoopRecurrences, RecurrenceError},
};
use llparse::llvm_ir::{BlockId, ValueId};
#[path = "recurrence.rs"]
mod recurrence_format;
fn encode(analysis: &LoopRecurrences<'_>, value: &Register) -> String {
    let module = analysis.module();
    format!(
        "{}\t{}\t{}\t{}",
        llparse::llvm_print::display_type(module, &value.ty).unwrap(),
        value
            .base
            .and_then(|v| module.name_str(v).unwrap())
            .unwrap_or("-"),
        recurrence_format::linear(analysis.expressions(), module, &value.start),
        recurrence_format::linear(analysis.expressions(), module, &value.step)
    )
}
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
        let (zero, constant, unknown, outer, parts, divisions) = {
            let mut registers = Registers::new(analysis, header)?;
            let zero = registers.is_zero(&expression)?;
            let constant = registers.constant_value(&expression)?;
            let unknown = registers.unknown_value(&expression)?;
            let outer = registers.outer_recurrence(&expression)?;
            let parts = registers.subexpressions(&expression)?;
            let divisions = [0, 1, -1, 2, -2, 3, 8]
                .into_iter()
                .map(|divisor| Ok((divisor, registers.exact_divide(&expression, divisor)?)))
                .collect::<Result<Vec<_>, RecurrenceError>>()?;
            (zero, constant, unknown, outer, parts, divisions)
        };
        let outer = outer
            .map(|term| match analysis.expressions().term(term).unwrap() {
                llparse::llvm_analysis::recurrence::Term::Recurrence { header, .. } => module
                    .name_str(module.block(*header).unwrap().value)
                    .unwrap()
                    .unwrap(),
                _ => unreachable!(),
            })
            .unwrap_or("-");
        rows.push(format!(
            "{name}\tsummary\t{zero}\t{}\t{}\t{outer}\t{}",
            constant
                .map(|c| c.to_string())
                .unwrap_or_else(|| "-".into()),
            unknown
                .and_then(|v| module.name_str(v).unwrap())
                .unwrap_or("-"),
            parts.len()
        ));
        for (index, part) in parts.iter().enumerate() {
            rows.push(format!("{name}\tpart\t{index}\t{}", encode(analysis, part)));
        }
        for (divisor, quotient) in divisions {
            rows.push(format!(
                "{name}\tdivide\t{divisor}\t{}",
                quotient
                    .as_ref()
                    .map(|q| encode(analysis, q))
                    .unwrap_or_else(|| "-".into())
            ));
        }
    }
    Ok(rows)
}
