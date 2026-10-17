//! Compose native scalar GEP preparation and scaled-address loop reduction.
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_passes, llvm_print};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let (selected, path) = match args.as_slice() {
        [path] => (None, path),
        [flag, name, path] if flag == "--function" => (Some(name.as_str()), path),
        _ => return Err("usage: scaled_address_reduction [--function NAME] input.ll".into()),
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::X86_DEFAULT_DATA_LAYOUT)?;
    let functions: Vec<_> = module
        .functions()
        .filter(|(_, function)| {
            !function.declaration
                && selected
                    .is_none_or(|name| module.name(function.value).ok().flatten() == Some(name))
        })
        .map(|(id, _)| id)
        .collect();
    if let Some(name) = selected
        && functions.is_empty()
    {
        return Err(format!("no definition of @{name}").into());
    }
    for function in functions {
        llvm_passes::lower_scalar_geps(&mut module, function, &layout)?;
        llvm_passes::reduce_scaled_address_loop(&mut module, function)?;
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
