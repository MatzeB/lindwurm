//! Inspect native per-loop expressions without running a transformation.
use llparse::llvm_analysis::recurrence::LoopRecurrences;
use llparse::llvm_ir::DataLayout;
use llparse::llvm_parse;
#[path = "support/recurrence.rs"]
mod recurrence_format;
use recurrence_format::linear;

fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: recurrence_descriptions FILE.ll [--extended]")?;
    let extended = std::env::args().nth(2).as_deref() == Some("--extended");
    let source = std::fs::read_to_string(path).map_err(|error| error.to_string())?;
    let module = llvm_parse::parse_module(&source).map_err(|error| format!("{error:?}"))?;
    let layout = DataLayout::for_module_with_default(
        &module,
        llparse::llvm_transform::x86_default_data_layout(),
    );
    for (function, data) in module.functions().filter(|(_, data)| !data.declaration) {
        let function_name = module.name_str(data.value).unwrap().unwrap_or("?");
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
                .name_str(module.block(header).unwrap().value)
                .unwrap()
                .unwrap_or("?");
            for &value in &values {
                let Some(name) = module.name_str(value).unwrap() else {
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
                        .and_then(|value| module.name_str(value).unwrap())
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
