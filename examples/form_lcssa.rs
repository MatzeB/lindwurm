//! Put a selected natural loop into LCSSA using the native value graph.
use llparse::{llvm_parse, llvm_passes, llvm_print};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path, function_name, header_name] = args.as_slice() else {
        return Err("usage: form_lcssa input.ll FUNCTION HEADER".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name(f.value).ok().flatten() == Some(function_name.as_str()))
        .map(|(id, _)| id)
        .ok_or("function not found")?;
    let header = module
        .function(function)?
        .blocks()
        .iter()
        .copied()
        .find(|&b| {
            module.name(module.block(b).unwrap().value).ok().flatten() == Some(header_name.as_str())
        })
        .ok_or("loop header not found")?;
    llvm_passes::form_lcssa(&mut module, header)?
        .ok_or("loop is unsupported or requires general SSA reconstruction")?;
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
