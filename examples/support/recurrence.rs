use llparse::llvm_analysis::recurrence::{Linear, RecurrenceExpressions, Term};
use llparse::llvm_ir::Module;
fn render_term(
    context: &RecurrenceExpressions<'_>,
    module: &Module,
    id: llparse::llvm_analysis::recurrence::TermId,
) -> String {
    use llparse::llvm_analysis::recurrence::Factor;
    match context.term(id).unwrap() {
        Term::Value(value) => module.name_str(*value).unwrap().unwrap_or("?").to_string(),
        Term::Extended {
            value,
            signed,
            bits,
            ..
        } => format!(
            "{}{bits}({})",
            if *signed { "s" } else { "u" },
            linear(context, module, value)
        ),
        Term::Recurrence {
            header,
            start,
            step,
        } => format!(
            "r{}({};{})",
            module
                .name_str(module.block(*header).unwrap().value)
                .unwrap()
                .unwrap(),
            linear(context, module, start),
            linear(context, module, step)
        ),
        Term::MinMax {
            kind,
            bits,
            operands,
        } => {
            let mut operands: Vec<_> = operands
                .iter()
                .map(|operand| linear(context, module, operand))
                .collect();
            operands.sort();
            format!("{}{}({})", kind.as_str(), bits, operands.join(","))
        }
        Term::Quotient { numerator, divisor } => {
            format!("q{}({})", divisor, linear(context, module, numerator))
        }
        Term::Product { bits, factors } => {
            let mut factors: Vec<_> = factors
                .iter()
                .map(|factor| match factor {
                    Factor::Term(term) => render_term(context, module, *term),
                    Factor::Sum(value) => format!("l({})", linear(context, module, value)),
                })
                .collect();
            factors.sort();
            format!("p{bits}({})", factors.join(","))
        }
    }
}
pub fn linear(context: &RecurrenceExpressions<'_>, module: &Module, form: &Linear) -> String {
    let mut terms: Vec<_> = form
        .terms()
        .iter()
        .map(|(term, coefficient)| format!("{}={coefficient}", render_term(context, module, *term)))
        .collect();
    terms.sort();
    format!("{}:{}:{}", form.bits(), form.constant(), terms.join(";"))
}
