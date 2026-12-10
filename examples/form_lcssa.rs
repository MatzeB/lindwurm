//! Put a selected natural loop into LCSSA using the native value graph.
use llparse::{llvm_parse, llvm_print, llvm_transform};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    let (mut cleanup, mut simplify) = (false, false);
    while args.first().is_some_and(|arg| arg.starts_with("--")) {
        match args.remove(0).as_str() {
            "--cleanup" => cleanup = true,
            "--simplify" => simplify = true,
            _ => return Err("unknown option".into()),
        }
    }
    let [path, function_name, header_name] = args.as_slice() else {
        return Err("usage: form_lcssa [--simplify] [--cleanup] input.ll FUNCTION HEADER".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).ok().flatten() == Some(function_name.as_str()))
        .map(|(id, _)| id)
        .ok_or("function not found")?;
    let header = module
        .function(function)?
        .blocks()
        .iter()
        .copied()
        .find(|&b| {
            module
                .name_str(module.block(b).unwrap().value)
                .ok()
                .flatten()
                == Some(header_name.as_str())
        })
        .ok_or("loop header not found")?;
    if simplify {
        llvm_transform::simplify_loop(&mut module, header)?
            .ok_or("loop preparation requires unsupported edge handling")?;
    }
    let added = llvm_transform::form_lcssa(&mut module, header)?
        .ok_or("loop requires unsupported value or edge handling")?;
    if cleanup {
        llvm_transform::remove_trivial_phis(&mut module, &added)?;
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
