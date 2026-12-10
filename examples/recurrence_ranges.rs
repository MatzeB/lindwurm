//! Inspect native entry guards, backedge bounds and expression-start ranges.
use llparse::llvm_analysis::recurrence::{LoopRecurrences, ValueRange};
use llparse::{llvm_ir::DataLayout, llvm_parse, llvm_transform::x86_default_data_layout};
fn range(value: Option<ValueRange>) -> String {
    value
        .map(|r| format!("{}:{}", r.low, r.high))
        .unwrap_or_else(|| "?".into())
}
fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: recurrence_ranges FILE.ll")?;
    let source = std::fs::read_to_string(path).map_err(|e| e.to_string())?;
    let module = llvm_parse::parse_module(&source).map_err(|e| format!("{e:?}"))?;
    let layout = DataLayout::for_module_with_default(&module, x86_default_data_layout());
    for (function, data) in module.functions().filter(|(_, f)| !f.declaration) {
        let name = module.name_str(data.value).unwrap().unwrap();
        let info = module.loop_info(function).map_err(|e| e.to_string())?;
        let mut analysis =
            LoopRecurrences::new(&module, function, &layout).map_err(|e| e.to_string())?;
        let values: Vec<_> = data
            .arguments()
            .iter()
            .copied()
            .chain(data.blocks().iter().flat_map(|&b| {
                module
                    .block(b)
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
                .unwrap();
            let count = analysis
                .max_backedge_count(header)
                .map_err(|e| e.to_string())?
                .map(|n| n.to_string())
                .unwrap_or_else(|| "?".into());
            println!("{name}\t{header_name}\tcount\t{count}");
            let mut guards: Vec<_> = analysis
                .entry_guards(header)
                .map_err(|e| e.to_string())?
                .iter()
                .map(|(&value, r)| (module.name_str(value).unwrap().unwrap(), r))
                .collect();
            guards.sort_by_key(|(name, _)| *name);
            for (value, r) in guards {
                println!(
                    "{name}\t{header_name}\tguard\t{value}\t{}:{}",
                    r.low, r.high
                );
            }
            for &value in &values {
                let Some(value_name) = module.name_str(value).unwrap() else {
                    continue;
                };
                let Some(expression) = analysis
                    .describe_any(header, value)
                    .map_err(|e| e.to_string())?
                else {
                    continue;
                };
                let signed = range(
                    analysis
                        .value_range(header, &expression.start, true)
                        .map_err(|e| e.to_string())?,
                );
                let unsigned = range(
                    analysis
                        .value_range(header, &expression.start, false)
                        .map_err(|e| e.to_string())?,
                );
                println!("{name}\t{header_name}\tvalue\t{value_name}\t{signed}\t{unsigned}");
                if !expression.has_zero_step()
                    && !analysis
                        .has_variant_terms(header, &expression)
                        .map_err(|e| e.to_string())?
                {
                    let recurrence = analysis
                        .expressions_mut()
                        .recurrence(header, &expression.start, &expression.step)
                        .map_err(|e| e.to_string())?;
                    let signed = range(
                        analysis
                            .value_range(header, &recurrence, true)
                            .map_err(|e| e.to_string())?,
                    );
                    let unsigned = range(
                        analysis
                            .value_range(header, &recurrence, false)
                            .map_err(|e| e.to_string())?,
                    );
                    println!("{name}\t{header_name}\tcounter\t{value_name}\t{signed}\t{unsigned}");
                }
            }
        }
    }
    Ok(())
}
