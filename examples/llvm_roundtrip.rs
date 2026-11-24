//! Probe files against the editable LLVM value graph.
use llparse::{llvm_parse, llvm_print};

fn main() {
    let mut args = std::env::args().skip(1).peekable();
    let mut print = false;
    let mut unverified = false;
    let mut dce = false;
    let mut merge_blocks = false;
    let mut options = llvm_parse::ParseOptions::default();
    loop {
        match args.peek().map(String::as_str) {
            Some("--print") => print = true,
            Some("--unverified") => unverified = true,
            Some("--dce") => dce = true,
            Some("--merge-blocks") => merge_blocks = true,
            // Keep intrinsic declarations as written, as Python does by default.
            Some("--no-llvm-intrinsic-attributes") => options.llvm_intrinsic_attributes = false,
            Some("--llvm-intrinsic-attributes") => options.llvm_intrinsic_attributes = true,
            _ => break,
        }
        args.next();
    }
    let parse = |source: &str| {
        if unverified {
            llvm_parse::parse_module_unverified(source)
        } else {
            llvm_parse::parse_module_with_options(source, options)
        }
    };
    let print_module = if unverified {
        llvm_print::print_module_unverified
    } else {
        llvm_print::print_module
    };
    let mut failed = false;
    for path in args {
        let result = std::fs::read_to_string(&path)
            .map_err(|error| error.to_string())
            .and_then(|source| {
                let mut module = parse(&source).map_err(|error| format!("{error:?}"))?;
                let mut merged = 0;
                if merge_blocks {
                    loop {
                        let blocks: Vec<_> = module
                            .functions()
                            .flat_map(|(_, function)| function.blocks().iter().copied())
                            .collect();
                        let previous = merged;
                        for block in blocks {
                            if module
                                .merge_block_into_predecessor(block)
                                .map_err(|error| format!("merge: {error:?}"))?
                                .is_some()
                            {
                                merged += 1;
                            }
                        }
                        if merged == previous {
                            break;
                        }
                    }
                }
                let removed = if dce {
                    llparse::llvm_transform::eliminate_dead_code_in_module(&mut module)
                        .map_err(|error| format!("dce: {error:?}"))?
                } else {
                    0
                };
                let printed = print_module(&module).map_err(|error| format!("{error:?}"))?;
                let reparsed = parse(&printed).map_err(|error| format!("reparse: {error:?}"))?;
                let reprinted =
                    print_module(&reparsed).map_err(|error| format!("reprint: {error:?}"))?;
                if printed != reprinted {
                    return Err("printer output changed after reparsing".to_string());
                }
                Ok((printed, removed, merged))
            });
        match result {
            Ok((printed, _, _)) if print => print!("{printed}"),
            Ok((_, removed, merged)) if merge_blocks => {
                println!("ok (merged={merged}) (dce removed={removed}) {path}");
            }
            Ok((_, removed, _)) if dce => println!("ok (dce removed={removed}) {path}"),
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
