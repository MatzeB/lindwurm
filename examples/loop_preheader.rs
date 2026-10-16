//! Split a branching entry edge of a supported self-loop.
use llparse::llvm_ir::syntax::Item;
use llparse::{llvm_parse, llvm_passes, llvm_print};
use std::{env, fs, process};

fn main() {
    let Some(path) = env::args().nth(1) else {
        eprintln!("usage: loop_preheader input.ll");
        process::exit(2);
    };
    let source = fs::read_to_string(&path).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let mut module = llvm_parse::syntax::parse(&source).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    for item in &mut module.items {
        if let Item::Function(function) = item
            && !function.declaration
        {
            llvm_passes::split_self_loop_preheader(function);
        }
    }
    let printed = llvm_print::syntax::print_module(&module);
    if llvm_parse::syntax::parse(&printed).as_ref() != Ok(&module) {
        eprintln!("{path}: parse/print/parse changed the module");
        process::exit(1);
    }
    print!("{printed}");
}
