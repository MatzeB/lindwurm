//! Exercise predecessor-group splitting and PHI merging through the native IR.
use llparse::{llvm_parse, llvm_print};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [path, function_name, destination_name, predecessors @ ..] = args.as_slice() else {
        return Err(
            "usage: split_predecessors input.ll FUNCTION DESTINATION PREDECESSOR...".into(),
        );
    };
    if predecessors.is_empty() {
        return Err("select at least one predecessor".into());
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).ok().flatten() == Some(function_name.as_str()))
        .map(|(id, _)| id)
        .ok_or("function not found")?;
    let find = |name: &str| {
        module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .find(|&b| {
                module
                    .name_str(module.block(b).unwrap().value)
                    .ok()
                    .flatten()
                    == Some(name)
            })
    };
    let destination = find(destination_name).ok_or("destination not found")?;
    let predecessors = predecessors
        .iter()
        .map(|name| find(name).ok_or("predecessor not found"))
        .collect::<Result<Vec<_>, _>>()?;
    module.split_predecessors(destination, &predecessors, None)?;
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
