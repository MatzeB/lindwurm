//! Apply selected LSR candidates; --auto uses provisional reference-style search.
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_print, llvm_transform};
#[path = "support/apply_formulas.rs"]
mod apply_formulas;
fn run() -> Result<(), String> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() < 3 {
        return Err("usage: lsr_apply FILE FUNCTION HEADER [--auto | USE:FORMULA ...]".into());
    }
    let mut m =
        llvm_parse::parse_module(&std::fs::read_to_string(&args[0]).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string())?;
    let f = m
        .functions()
        .find(|(_, f)| m.name_str(f.value).ok().flatten() == Some(args[1].as_str()))
        .map(|(f, _)| f)
        .ok_or("unknown function")?;
    let header = *m
        .function(f)
        .map_err(|e| e.to_string())?
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(args[2].as_str()))
        .ok_or("unknown header")?;
    let layout = DataLayout::for_module_with_default(&m, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut m, &layout).map_err(|e| e.to_string())?;
    llvm_transform::simplify_loop(&mut m, header)
        .map_err(|e| e.to_string())?
        .ok_or("loop preparation unsupported")?;
    if args[3..].iter().any(|arg| arg == "--auto") {
        if args.len() != 4 {
            return Err("--auto requires automatic selection without index overrides".into());
        }
        let report = llvm_transform::apply_lsr_solution_in_loop(
            &mut m,
            header,
            &layout,
            &llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy::default(),
            llparse::llvm_analysis::lsr_selection::SelectionOptions::default(),
        )
        .map_err(|e| e.to_string())?;
        eprintln!(
            "{:?} {:?}: choices {:?}; rewrote {} slots; emitted {} instructions",
            report.outcome,
            report.selection_status,
            report.formula_indices,
            report.rewritten_slots,
            report.emitted_instructions
        );
    } else {
        let choices = args[3..]
            .iter()
            .map(|arg| {
                let (u, f) = arg.split_once(':').ok_or("expected USE:FORMULA")?;
                Ok((
                    u.parse::<usize>().map_err(|e| e.to_string())?,
                    f.parse::<usize>().map_err(|e| e.to_string())?,
                ))
            })
            .collect::<Result<llparse::hash::HashMap<_, _>, String>>()?;
        let report = apply_formulas::apply(&mut m, f, header, &layout, &choices)?;
        eprintln!(
            "rewrote {} slots; emitted {} instructions",
            report.rewritten_slots,
            report.inserted.len()
        );
        llvm_transform::eliminate_dead_code(&mut m, f).map_err(|e| e.to_string())?;
    }
    print!(
        "{}",
        llvm_print::print_module(&m).map_err(|e| e.to_string())?
    );
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}
