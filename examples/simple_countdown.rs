//! Exercise the native countdown subpass; other loop shapes remain unchanged.
use llparse::{llvm_parse, llvm_passes, llvm_print};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path] = args.as_slice() else {
        return Err("usage: simple_countdown input.ll".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
    for function in functions {
        llvm_passes::reduce_simple_countdown(&mut module, function)?;
    }
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
