use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_print, llvm_transform};
pub fn run(program: &str) -> Result<(), Box<dyn std::error::Error>> {
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    let (mut selected, mut report) = (None, false);
    let mut options = llvm_parse::ParseOptions::default();
    while args.first().is_some_and(|arg| arg.starts_with("--")) {
        match args.remove(0).as_str() {
            "--report" => report = true,
            "--no-llvm-intrinsic-attributes" => options.llvm_intrinsic_attributes = false,
            "--function" => {
                if args.is_empty() {
                    return Err("--function requires a value".into());
                }
                selected = Some(args.remove(0));
            }
            _ => return Err("unknown option".into()),
        }
    }
    let [path] = args.as_slice() else {
        return Err(format!("usage: {program} [--report] [--function NAME] input.ll").into());
    };
    let mut module =
        llvm_parse::parse_module_with_options(&std::fs::read_to_string(path)?, options)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    let functions: Vec<_> = module
        .functions()
        .filter(|(_, f)| {
            !f.declaration
                && selected
                    .as_deref()
                    // The Python comparison uses an empty selector for unnamed definitions.
                    .is_none_or(|name| {
                        module.name_str(f.value).ok().flatten().unwrap_or("") == name
                    })
        })
        .map(|(id, _)| id)
        .collect();
    if let Some(name) = selected
        && functions.is_empty()
    {
        return Err(format!("no definition of @{name}").into());
    }
    for function in functions {
        let outcome =
            llvm_transform::x86_strength_reduce_with_layout(&mut module, function, &layout)?;
        if report {
            eprintln!("{outcome:#?}");
        }
    }
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
