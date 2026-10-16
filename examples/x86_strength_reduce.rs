//! Run the supported portion of cg_test.py's first stage on an LLVM module.
use llparse::llvm_ir::DataLayout;
use llparse::llvm_ir::syntax::Item;
use llparse::{llvm_parse, llvm_passes, llvm_print};
use std::{env, fs, process};

fn main() {
    let args: Vec<_> = env::args().skip(1).collect();
    let (selected, path) = match args.as_slice() {
        [path] => (None, path.as_str()),
        [flag, name, path] if flag == "--function" => (Some(name.as_str()), path.as_str()),
        _ => {
            eprintln!("usage: x86_strength_reduce [--function NAME] input.ll");
            process::exit(2);
        }
    };
    let input = fs::read_to_string(path).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let mut module = llvm_parse::syntax::parse(&input).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let layout =
        DataLayout::for_syntax_module_with_default(&module, llvm_passes::X86_DEFAULT_DATA_LAYOUT)
            .unwrap_or_else(|error| {
                eprintln!("{path}: {error}");
                process::exit(1);
            });
    let mut found = false;
    for item in &mut module.items {
        if let Item::Function(function) = item
            && !function.declaration
            && selected.is_none_or(|name| function.name == name)
        {
            found = true;
            llvm_passes::x86_strength_reduce_with_layout(function, &layout).unwrap_or_else(
                |error| {
                    eprintln!("{path}: {error}");
                    process::exit(1);
                },
            );
        }
    }
    if let Some(name) = selected
        && !found
    {
        eprintln!("{path}: no definition of @{name}");
        process::exit(1);
    }
    let printed = llvm_print::syntax::print_module(&module);
    if llvm_parse::syntax::parse(&printed).as_ref() != Ok(&module) {
        eprintln!("{path}: parse/print/parse changed the module");
        process::exit(1);
    }
    print!("{printed}");
}
