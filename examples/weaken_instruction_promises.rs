//! Apply native promise-weakening operations to a module for inspection.
use llparse::{llvm_parse, llvm_print};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    let mode = args
        .next()
        .ok_or("expected poison-metadata, poison, ub or unknown")?;
    if !matches!(
        mode.as_str(),
        "poison-metadata" | "poison" | "ub" | "unknown"
    ) {
        return Err("expected poison-metadata, poison, ub or unknown".into());
    }
    let path = args.next().ok_or("expected input .ll path")?;
    if args.next().is_some() {
        return Err("unexpected extra argument".into());
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let instructions: Vec<_> = module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect();
    for id in instructions {
        match mode.as_str() {
            "poison-metadata" => module.drop_poison_generating_metadata(id)?,
            "poison" => module.drop_poison_generating_flags_and_metadata(id)?,
            "ub" => module.drop_ub_implying_attributes_and_metadata(id)?,
            "unknown" => module.drop_ub_implying_attributes_and_unknown_metadata(id, &[])?,
            _ => unreachable!(),
        };
    }
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
