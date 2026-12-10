//! Inspect congruent-IV cleanup before ordinary DCE.
use llparse::{llvm_parse, llvm_print, llvm_transform};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() != 3 {
        return Err("usage: lsr_congruent_ivs FILE FUNCTION HEADER".into());
    }
    let mut m = llvm_parse::parse_module(&std::fs::read_to_string(&args[0])?)?;
    let f = m
        .functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(args[1].as_str()))
        .ok_or("unknown function")?
        .0;
    let h = *m
        .function(f)?
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(args[2].as_str()))
        .ok_or("unknown header")?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_transform::x86_default_data_layout(),
    );
    let report = llvm_transform::replace_congruent_ivs(&mut m, h, &layout)?;
    eprintln!("{report:?}");
    print!("{}", llvm_print::print_module(&m)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1)
    }
}
