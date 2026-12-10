//! Inspect native counter-user order, operand slots and processed instructions.
use llparse::hash::HashMap;
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, GenerationOptions},
    lsr_fixups::group_fixups,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_uses::classify_counter_uses,
    recurrence::LoopRecurrences,
};
use llparse::llvm_ir::{DataLayout, InstructionId, Module};
use llparse::{llvm_parse, llvm_transform};
#[path = "support/fixups.rs"]
mod fixup_format;
#[path = "support/initial_formulas.rs"]
mod initial_formulas;
#[path = "support/local_candidates.rs"]
mod local_candidates;
use fixup_format::recurrence_format;
fn main() -> Result<(), String> {
    let path = std::env::args()
        .nth(1)
        .ok_or("usage: iv_users FILE.ll [--classify|--groups|--formulas|--candidates] [--no-compare-scales]")?;
    let candidates = std::env::args().nth(2).as_deref() == Some("--candidates");
    let formulas = std::env::args().nth(2).as_deref() == Some("--formulas");
    let groups = candidates || formulas || std::env::args().nth(2).as_deref() == Some("--groups");
    let classify = std::env::args().nth(2).as_deref() == Some("--classify");
    let source = std::fs::read_to_string(path).map_err(|e| e.to_string())?;
    let mut module = llvm_parse::parse_module(&source).map_err(|e| e.to_string())?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut module, &layout).map_err(|e| e.to_string())?;
    for (function, data) in module.functions().filter(|(_, f)| !f.declaration) {
        let function_name = module.name_str(data.value).unwrap().unwrap();
        let info = module.loop_info(function).map_err(|e| e.to_string())?;
        let labels = labels(&module, data.blocks());
        let mut analysis =
            LoopRecurrences::new(&module, function, &layout).map_err(|e| e.to_string())?;
        for natural in info.loops() {
            let header = natural.header();
            let name = module
                .name_str(module.block(header).unwrap().value)
                .unwrap()
                .unwrap_or("?");
            let report = collect_counter_uses(&mut analysis, header).map_err(|e| e.to_string())?;
            if groups {
                let classified = classify_counter_uses(&mut analysis, header, &report.uses)
                    .map_err(|e| e.to_string())?;
                let grouped = group_fixups(
                    &mut analysis,
                    header,
                    &classified,
                    &X86StrengthReductionPolicy::default(),
                )
                .map_err(|e| e.to_string())?;
                if candidates {
                    let inputs = CandidateInputs::collect(&mut analysis, header, &classified)
                        .map_err(|e| e.to_string())?;
                    for row in local_candidates::rows(
                        &mut analysis,
                        &grouped,
                        inputs,
                        GenerationOptions {
                            compare_scales: !std::env::args()
                                .any(|arg| arg == "--no-compare-scales"),
                        },
                    )
                    .map_err(|e| e.to_string())?
                    {
                        println!("{function_name}\t{name}\t{row}");
                    }
                } else {
                    for row in fixup_format::rows(&analysis, &grouped, &labels) {
                        println!("{function_name}\t{name}\t{row}");
                    }
                }
                if formulas {
                    for row in initial_formulas::formula_rows(&mut analysis, &grouped)
                        .map_err(|e| e.to_string())?
                    {
                        println!("{function_name}\t{name}\t{row}");
                    }
                }
            } else if classify {
                let classified = classify_counter_uses(&mut analysis, header, &report.uses)
                    .map_err(|e| e.to_string())?;
                for (index, use_) in classified.iter().enumerate() {
                    let llparse::llvm_ir::ValueKind::Instruction(source) =
                        module.value(use_.counter_use.operand).unwrap().kind
                    else {
                        unreachable!()
                    };
                    let base = use_
                        .expression
                        .base
                        .and_then(|value| module.name_str(value).unwrap())
                        .unwrap_or("-");
                    let roles = use_
                        .operands
                        .iter()
                        .map(|operand| {
                            let access = operand
                                .access
                                .as_ref()
                                .map(|ty| {
                                    llparse::llvm_print::display_type(&module, ty)
                                        .unwrap()
                                        .to_string()
                                })
                                .unwrap_or_else(|| "-".into());
                            format!(
                                "{}:{}:{}:{}",
                                module.operand(operand.slot).unwrap().index,
                                operand.kind.as_str(),
                                access,
                                operand.fully_outside_loop
                            )
                        })
                        .collect::<Vec<_>>()
                        .join("|");
                    println!(
                        "{function_name}\t{name}\tclassified\t{index}\t{}\t{}\t{}\t{base}\t{}\t{}\t{roles}",
                        labels[&source].1,
                        labels[&use_.counter_use.user].1,
                        use_.counter_use.post_increment,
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
            } else {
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
                        .and_then(|value| module.name_str(value).unwrap())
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
    let mut labels = HashMap::default();
    for &block in blocks {
        let name = module
            .name_str(module.block(block).unwrap().value)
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
