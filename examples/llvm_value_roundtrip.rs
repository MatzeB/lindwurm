//! Probe files against the editable LLVM value graph.
use llparse::{llvm_parse, llvm_print};

fn main() {
    let mut args = std::env::args().skip(1).peekable();
    let print = args.peek().is_some_and(|arg| arg == "--print");
    if print {
        args.next();
    }
    let mut failed = false;
    for path in args {
        let result = std::fs::read_to_string(&path)
            .map_err(|error| error.to_string())
            .and_then(|source| {
                let module = llvm_parse::parse_value_module(&source)
                    .map_err(|error| format!("{error:?}"))?;
                let printed = llvm_print::print_value_module(&module)
                    .map_err(|error| format!("{error:?}"))?;
                llvm_parse::parse_value_module(&printed)
                    .map_err(|error| format!("reparse: {error:?}"))?;
                Ok(printed)
            });
        match result {
            Ok(printed) if print => print!("{printed}"),
            Ok(_) => println!("ok {path}"),
            Err(error) => {
                eprintln!("failed {path}: {error}");
                failed = true;
            }
        }
    }
    if failed {
        std::process::exit(1);
    }
}
