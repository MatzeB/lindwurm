//! Run migrated native LSR stages; --report prints per-loop outcomes on stderr.
use llparse::llvm_ir::DataLayout;
use llparse::{llvm_parse, llvm_passes, llvm_print};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args: Vec<_> = std::env::args().skip(1).collect();
    let (mut selected, mut report) = (None, false);
    while args.first().is_some_and(|arg| arg.starts_with("--")) {
        match args.remove(0).as_str() {
            "--report" => report = true,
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
        return Err("usage: native_lsr [--report] [--function NAME] input.ll".into());
    };
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(path)?)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_passes::X86_DEFAULT_DATA_LAYOUT)?;
    let functions: Vec<_> = module
        .functions()
        .filter(|(_, f)| {
            !f.declaration
                && selected
                    .as_deref()
                    // The Python comparison uses an empty selector for unnamed definitions.
                    .is_none_or(|name| module.name(f.value).ok().flatten().unwrap_or("") == name)
        })
        .map(|(id, _)| id)
        .collect();
    if let Some(name) = selected
        && functions.is_empty()
    {
        return Err(format!("no definition of @{name}").into());
    }
    for function in functions {
        let outcome = llvm_passes::run_lsr_stages(&mut module, function, &layout)?;
        if report {
            eprintln!("{outcome:#?}");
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
