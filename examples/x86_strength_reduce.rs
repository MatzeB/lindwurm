//! Run the supported portion of cg_test.py's first stage on an LLVM module.
use llparse::llvm_ir::{DataLayout, Item};
use llparse::{llvm_parse, llvm_passes, llvm_print};
use std::{env, fs, process};

fn main() {
    let path = env::args().nth(1).unwrap_or_else(|| {
        eprintln!("usage: x86_strength_reduce input.ll");
        process::exit(2);
    });
    let input = fs::read_to_string(&path).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let mut module = llvm_parse::parse(&input).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let layout = DataLayout::for_module(&module).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    for item in &mut module.items {
        if let Item::Function(function) = item
            && !function.declaration
        {
            llvm_passes::x86_strength_reduce_with_layout(function, &layout).unwrap_or_else(
                |error| {
                    eprintln!("{path}: {error}");
                    process::exit(1);
                },
            );
        }
    }
    let printed = llvm_print::print_module(&module);
    if llvm_parse::parse(&printed).as_ref() != Ok(&module) {
        eprintln!("{path}: parse/print/parse changed the module");
        process::exit(1);
    }
    print!("{printed}");
}
