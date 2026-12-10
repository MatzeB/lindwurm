//! Inspect native exit-value rewriting before ordinary dead-code cleanup.
use llparse::{llvm_parse, llvm_print, llvm_transform};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() != 3 {
        return Err("usage: lsr_exit_values FILE FUNCTION HEADER".into());
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(&args[0])?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(args[1].as_str()))
        .ok_or("unknown function")?
        .0;
    let header = *module
        .function(function)?
        .blocks()
        .iter()
        .find(|&&b| {
            module.name_str(module.block(b).unwrap().value).unwrap() == Some(args[2].as_str())
        })
        .ok_or("unknown header")?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &module,
        llvm_transform::x86_default_data_layout(),
    );
    let report = llvm_transform::rewrite_lsr_exit_values(&mut module, header, &layout)?;
    eprintln!("{report:?}");
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1)
    }
}
