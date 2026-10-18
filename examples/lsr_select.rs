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
use llparse::{llvm_parse, llvm_passes};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let source = std::fs::read_to_string(
        args.first()
            .ok_or("usage: lsr_select FILE [--unlimited|--limit=N] [--no-compare-scales]")?,
    )?;
    let mut options = SelectionOptions::default();
    let mut generation = GenerationOptions::default();
    for arg in &args[1..] {
        if arg == "--no-compare-scales" {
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
        llvm_passes::x86_default_data_layout(),
    );
    llvm_passes::lower_scalar_geps_in_module(&mut m, &layout)?;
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
            while plan.generate_next(&mut analysis, &policy)?.is_some() {}
            let prefix = format!(
                "{}\t{}",
                m.name(data.value)?.unwrap_or("-"),
                m.name(m.block(header)?.value)?.unwrap_or("-")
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
