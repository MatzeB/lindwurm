//! Compose native loop/GEP preparation, LCSSA, scaled-address reduction and cleanup.
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_passes, llvm_print};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    let (mut selected, mut prepare_header) = (None, None);
    while args.first().is_some_and(|arg| arg.starts_with("--")) {
        let flag = args.remove(0);
        if args.is_empty() {
            return Err("option requires a value".into());
        }
        let value = args.remove(0);
        match flag.as_str() {
            "--function" => selected = Some(value),
            "--prepare-header" => prepare_header = Some(value),
            _ => return Err("unknown option".into()),
        }
    }
    let [path] = args.as_slice() else {
        return Err(
            "usage: scaled_address_reduction [--function NAME] [--prepare-header HEADER] input.ll"
                .into(),
        );
    };
    if prepare_header.is_some() && selected.is_none() {
        return Err("--prepare-header requires --function".into());
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::x86_default_data_layout());
    let functions: Vec<_> = module
        .functions()
        .filter(|(_, function)| {
            !function.declaration
                && selected
                    .as_deref()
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
        let temporary = if let Some(name) = prepare_header.as_deref() {
            let header = module
                .function(function)?
                .blocks()
                .iter()
                .copied()
                .find(|&b| module.name(module.block(b).unwrap().value).ok().flatten() == Some(name))
                .ok_or("loop header not found")?;
            llvm_passes::simplify_loop(&mut module, header)?
                .ok_or("loop preparation requires unsupported edge handling")?;
            llvm_passes::form_lcssa(&mut module, header)?
                .ok_or("LCSSA requires general SSA reconstruction")?
        } else {
            Vec::new()
        };
        llvm_passes::lower_scalar_geps(&mut module, function, &layout)?;
        llvm_passes::reduce_scaled_address_loop(&mut module, function)?;
        if !temporary.is_empty() {
            llvm_passes::remove_trivial_phis(&mut module, &temporary)?;
        }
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
