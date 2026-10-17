//! Lower scalar GEPs through the linked LLVM IR API.
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_passes, llvm_print};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let (selected, path) = match args.as_slice() {
        [path] => (None, path),
        [flag, name, path] if flag == "--function" => (Some(name.as_str()), path),
        _ => return Err("usage: scalar_gep_preparation [--function NAME] input.ll".into()),
    };
    let mut module = llvm_parse::parse(&std::fs::read_to_string(path)?)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::x86_default_data_layout());
    if let Some(name) = selected {
        let function = module
            .functions()
            .find(|(_, function)| {
                !function.declaration && module.name(function.value).ok().flatten() == Some(name)
            })
            .map(|(id, _)| id)
            .ok_or_else(|| format!("no definition of @{name}"))?;
        llvm_passes::lower_scalar_geps(&mut module, function, &layout)?;
    } else {
        llvm_passes::lower_scalar_geps_in_module(&mut module, &layout)?;
    }
    let output = llvm_print::print_module(&module)?;
    let reparsed = llvm_parse::parse(&output)?;
    if llvm_print::print_module(&reparsed)? != output {
        return Err("printer output changed after reparsing".into());
    }
    print!("{output}");
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        if matches!(
            error.downcast_ref::<llvm_passes::GepPreparationError>(),
            Some(
                llvm_passes::GepPreparationError::Decomposition(_)
                    | llvm_passes::GepPreparationError::NonLiteralConstantIndex(_)
            )
        ) {
            eprintln!("scalar GEP preparation is not supported: {error}");
        } else {
            eprintln!("{error}");
        }
        std::process::exit(1);
    }
}
