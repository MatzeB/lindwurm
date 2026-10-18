//! Inspect native counter-user order, operand slots and processed instructions.
use llparse::llvm_analysis::{iv_users::collect_counter_uses, recurrence::LoopRecurrences};
use llparse::llvm_ir::{DataLayout, InstructionId, Module};
use llparse::{llvm_parse, llvm_passes};
use std::collections::HashMap;
#[path = "support/recurrence.rs"]
mod recurrence_format;
fn main() -> Result<(), String> {
    let path = std::env::args().nth(1).ok_or("usage: iv_users FILE.ll")?;
    let source = std::fs::read_to_string(path).map_err(|e| e.to_string())?;
    let mut module = llvm_parse::parse_module(&source).map_err(|e| e.to_string())?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::x86_default_data_layout());
    llvm_passes::lower_scalar_geps_in_module(&mut module, &layout).map_err(|e| e.to_string())?;
    for (function, data) in module.functions().filter(|(_, f)| !f.declaration) {
        let function_name = module.name(data.value).unwrap().unwrap();
        let info = module.loop_info(function).map_err(|e| e.to_string())?;
        let labels = labels(&module, data.blocks());
        let mut analysis =
            LoopRecurrences::new(&module, function, &layout).map_err(|e| e.to_string())?;
        for natural in info.loops() {
            let header = natural.header();
            let name = module
                .name(module.block(header).unwrap().value)
                .unwrap()
                .unwrap_or("?");
            let report = collect_counter_uses(&mut analysis, header).map_err(|e| e.to_string())?;
            for (index, use_) in report.uses.iter().enumerate() {
                let llparse::llvm_ir::ValueKind::Instruction(source) =
                    module.value(use_.operand).unwrap().kind
                else {
                    unreachable!()
                };
                let slots = use_
                    .slots
                    .iter()
                    .map(|&slot| module.operand(slot).unwrap().index.to_string())
                    .collect::<Vec<_>>()
                    .join(",");
                let base = use_
                    .expression
                    .base
                    .and_then(|value| module.name(value).unwrap())
                    .unwrap_or("-");
                println!(
                    "{function_name}\t{name}\tuse\t{index}\t{}\t{}\t{slots}\t{}\t{base}\t{}\t{}",
                    labels[&source].1,
                    labels[&use_.user].1,
                    use_.post_increment,
                    recurrence_format::linear(
                        analysis.expressions(),
                        &module,
                        &use_.expression.start
                    ),
                    recurrence_format::linear(
                        analysis.expressions(),
                        &module,
                        &use_.expression.step
                    )
                );
            }
            let mut processed: Vec<_> = report.processed.iter().map(|id| &labels[id]).collect();
            processed.sort_by_key(|(position, _)| position);
            println!(
                "{function_name}\t{name}\tprocessed\t{}",
                if processed.is_empty() {
                    "-".to_string()
                } else {
                    processed
                        .iter()
                        .map(|(_, label)| label.as_str())
                        .collect::<Vec<_>>()
                        .join(",")
                }
            );
        }
    }
    Ok(())
}
fn labels(
    module: &Module,
    blocks: &[llparse::llvm_ir::BlockId],
) -> HashMap<InstructionId, (usize, String)> {
    let mut labels = HashMap::new();
    for &block in blocks {
        let name = module
            .name(module.block(block).unwrap().value)
            .unwrap()
            .unwrap_or("?");
        for (index, &id) in module
            .block(block)
            .unwrap()
            .instructions()
            .iter()
            .enumerate()
        {
            labels.insert(id, (labels.len(), format!("{name}:{index}")));
        }
    }
    labels
}
