//! Inspect native per-loop expressions without running a transformation.
use llparse::llvm_analysis::recurrence::{Linear, LoopRecurrences, RecurrenceExpressions, Term};
use llparse::llvm_ir::{DataLayout, Module};
use llparse::llvm_parse;
fn render_term(
    context: &RecurrenceExpressions<'_>,
    module: &Module,
    id: llparse::llvm_analysis::recurrence::TermId,
) -> String {
    use llparse::llvm_analysis::recurrence::Factor;
    match context.term(id).unwrap() {
        Term::Value(value) => module.name(*value).unwrap().unwrap_or("?").to_string(),
        Term::Extended {
            value,
            signed,
            bits,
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
                .name(module.block(*header).unwrap().value)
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
fn linear(context: &RecurrenceExpressions<'_>, module: &Module, form: &Linear) -> String {
    let mut terms: Vec<_> = form
        .terms()
        .iter()
        .map(|(term, coefficient)| format!("{}={coefficient}", render_term(context, module, *term)))
        .collect();
    terms.sort();
    format!("{}:{}:{}", form.bits(), form.constant(), terms.join(";"))
}

fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: recurrence_descriptions FILE.ll [--extended]")?;
    let extended = std::env::args().nth(2).as_deref() == Some("--extended");
    let source = std::fs::read_to_string(path).map_err(|error| error.to_string())?;
    let module = llvm_parse::parse_module(&source).map_err(|error| format!("{error:?}"))?;
    let layout = DataLayout::for_module_with_default(
        &module,
        llparse::llvm_passes::x86_default_data_layout(),
    );
    for (function, data) in module.functions().filter(|(_, data)| !data.declaration) {
        let function_name = module.name(data.value).unwrap().unwrap_or("?");
        let info = module
            .loop_info(function)
            .map_err(|error| format!("{error:?}"))?;
        let mut analysis = LoopRecurrences::new(&module, function, &layout)
            .map_err(|error| format!("{error:?}"))?;
        let values: Vec<_> = data
            .arguments()
            .iter()
            .copied()
            .chain(data.blocks().iter().flat_map(|&block| {
                module
                    .block(block)
                    .unwrap()
                    .instructions()
                    .iter()
                    .filter_map(|&id| module.instruction(id).unwrap().result)
            }))
            .collect();
        for natural in info.loops() {
            let header = natural.header();
            let header_name = module
                .name(module.block(header).unwrap().value)
                .unwrap()
                .unwrap_or("?");
            for &value in &values {
                let Some(name) = module.name(value).unwrap() else {
                    continue;
                };
                let queries = if extended {
                    if !matches!(
                        module
                            .resolve_type(&module.value(value).unwrap().ty)
                            .unwrap(),
                        llparse::llvm_ir::Type::Integer(_)
                    ) {
                        continue;
                    }
                    let bits = analysis
                        .expressions()
                        .value_bits(value)
                        .map_err(|error| error.to_string())?
                        .unwrap()
                        * 2
                        + 1;
                    vec![Some((true, bits)), Some((false, bits))]
                } else {
                    vec![None]
                };
                for query in queries {
                    let expression = match query {
                        Some((signed, bits)) => {
                            analysis.describe_extended_any(header, value, signed, bits)
                        }
                        None => analysis.describe_any(header, value),
                    }
                    .map_err(|error| format!("{error:?}"))?;
                    let Some(expression) = expression else {
                        continue;
                    };
                    let base = expression
                        .base
                        .and_then(|value| module.name(value).unwrap())
                        .unwrap_or("-");
                    let prefix = query
                        .map(|(signed, bits)| format!("{signed}\t{bits}\t"))
                        .unwrap_or_default();
                    println!(
                        "{function_name}\t{header_name}\t{name}\t{prefix}{}\t{base}\t{}\t{}",
                        analysis
                            .has_variant_terms(header, &expression)
                            .map_err(|error| format!("{error:?}"))?,
                        linear(analysis.expressions(), &module, &expression.start),
                        linear(analysis.expressions(), &module, &expression.step)
                    );
                }
            }
        }
    }
    Ok(())
}
