//! Print the supported value-based LLVM subset from its resolved operand graph.
use llparse::{llvm_parse, llvm_print};
use std::{env, fs, process};

fn main() {
    let args: Vec<_> = env::args().skip(1).collect();
    let path = match args.as_slice() {
        [path] => path,
        [flag, path] if flag == "--print" => path,
        _ => {
            eprintln!("usage: llvm_value_roundtrip [--print] input.ll");
            process::exit(2);
        }
    };
    let input = fs::read_to_string(path).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let module = llvm_parse::parse_value_module(&input).unwrap_or_else(|error| {
        eprintln!("{path}: {error}");
        process::exit(1);
    });
    let output = llvm_print::print_value_module(&module).unwrap_or_else(|error| {
        eprintln!("{path}: {error:?}");
        process::exit(1);
    });
    print!("{output}");
}
