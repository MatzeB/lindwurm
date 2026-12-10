//! Inspect reference-style selection with provisional costs, without IR edits.
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationOptions},
    lsr_fixups::group_fixups,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_selection::{SelectionOptions, select_formulas},
    lsr_uses::classify_counter_uses,
    recurrence::LoopRecurrences,
};
use llparse::{llvm_parse, llvm_transform};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let source = std::fs::read_to_string(args.first().ok_or(
        "usage: lsr_select FILE [--unlimited|--limit=N] [--no-compare-scales] [--invariant-fixups]",
    )?)?;
    let mut options = SelectionOptions::default();
    let mut generation = GenerationOptions::default();
    let mut invariant_fixups = false;
    for arg in &args[1..] {
        if arg == "--invariant-fixups" {
            invariant_fixups = true;
        } else if arg == "--no-compare-scales" {
            generation.compare_scales = false;
        } else if arg == "--unlimited" {
            options.max_states = usize::MAX;
        } else {
            options.max_states = arg
                .strip_prefix("--limit=")
                .ok_or("unknown selection option")?
                .parse()?;
        }
    }
    let mut m = llvm_parse::parse_module(&source)?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_transform::x86_default_data_layout(),
    );
    llvm_transform::lower_scalar_geps_in_module(&mut m, &layout)?;
    for (f, data) in m.functions().filter(|(_, f)| !f.declaration) {
        let mut analysis = LoopRecurrences::new(&m, f, &layout)?;
        let headers: Vec<_> = analysis
            .loop_info()
            .loops()
            .iter()
            .map(|l| l.header())
            .collect();
        for header in headers {
            let raw = collect_counter_uses(&mut analysis, header)?;
            let uses = classify_counter_uses(&mut analysis, header, &raw.uses)?;
            let policy = X86StrengthReductionPolicy::default();
            let groups = group_fixups(&mut analysis, header, &uses, &policy)?;
            let inputs = CandidateInputs::collect(&mut analysis, header, &uses)?;
            let mut plan = CandidatePlan::new_with_options(
                &mut analysis,
                &groups,
                inputs,
                &policy,
                generation,
            )?;
            if invariant_fixups {
                let original: llparse::hash::HashSet<_> = plan
                    .uses()
                    .iter()
                    .flat_map(|u| u.group.fixups.iter().map(|f| f.slot))
                    .collect();
                plan.collect_invariant_fixups(&mut analysis, &policy)?;
                for fixup in plan
                    .uses()
                    .iter()
                    .flat_map(|u| &u.group.fixups)
                    .filter(|f| !original.contains(&f.slot))
                {
                    let instruction = m.instruction(fixup.user)?;
                    let position = m
                        .block(instruction.parent)?
                        .instructions()
                        .iter()
                        .position(|&id| id == fixup.user)
                        .unwrap();
                    println!(
                        "{}\t{}\tinvariant_fixup\t{}\t{}\t{}\t{}\t{}",
                        m.name_str(data.value)?.unwrap_or("-"),
                        m.name_str(m.block(header)?.value)?.unwrap_or("-"),
                        m.name_str(fixup.operand)?.unwrap_or("-"),
                        m.name_str(m.block(instruction.parent)?.value)?
                            .unwrap_or("-"),
                        position,
                        m.operand(fixup.slot)?.index,
                        fixup.fully_outside_loop
                    );
                }
            }
            while plan.generate_next(&mut analysis, &policy)?.is_some() {}
            let prefix = format!(
                "{}\t{}",
                m.name_str(data.value)?.unwrap_or("-"),
                m.name_str(m.block(header)?.value)?.unwrap_or("-")
            );
            if let Some(selection) = select_formulas(&mut analysis, &plan, &policy, options)? {
                let indices = selection
                    .indices()
                    .iter()
                    .map(ToString::to_string)
                    .collect::<Vec<_>>()
                    .join(",");
                let c = selection.cost();
                println!(
                    "{prefix}\tselection\t{}\t{},{},{},{},{},{},{},{}\t{:?}",
                    if indices.is_empty() { "-" } else { &indices },
                    c.insns,
                    c.num_regs,
                    c.addrec_cost,
                    c.num_iv_muls,
                    c.num_base_adds,
                    c.imm_cost,
                    c.setup_cost,
                    c.scale_cost,
                    selection.status()
                );
            } else {
                println!("{prefix}\tnone\t-\t-\tComplete");
            }
        }
    }
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}
