//! Probe files against the editable LLVM value graph.
use llparse::{llvm_parse, llvm_print};

fn main() {
    let mut args = std::env::args().skip(1).peekable();
    let mut print = false;
    let mut unverified = false;
    loop {
        match args.peek().map(String::as_str) {
            Some("--print") => print = true,
            Some("--unverified") => unverified = true,
            _ => break,
        }
        args.next();
    }
    let parse = if unverified {
        llvm_parse::parse_value_module_unverified
    } else {
        llvm_parse::parse_value_module
    };
    let print_module = if unverified {
        llvm_print::print_value_module_unverified
    } else {
        llvm_print::print_value_module
    };
    let mut failed = false;
    for path in args {
        let result = std::fs::read_to_string(&path)
            .map_err(|error| error.to_string())
            .and_then(|source| {
                let module = parse(&source).map_err(|error| format!("{error:?}"))?;
                let printed = print_module(&module).map_err(|error| format!("{error:?}"))?;
                let reparsed = parse(&printed).map_err(|error| format!("reparse: {error:?}"))?;
                let reprinted =
                    print_module(&reparsed).map_err(|error| format!("reprint: {error:?}"))?;
                if printed != reprinted {
                    return Err("printer output changed after reparsing".to_string());
                }
                Ok(printed)
            });
        match result {
            Ok(printed) if print => print!("{printed}"),
            Ok(_) => println!("ok {}{path}", if unverified { "(unverified) " } else { "" }),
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
