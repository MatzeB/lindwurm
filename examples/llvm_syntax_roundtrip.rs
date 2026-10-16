use llparse::llvm_ir::syntax::{Constant, Item, verify_module};
use llparse::{llvm_parse, llvm_print};
use std::{env, fs, process};

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() == 2 && args[0] == "--print" {
        let input = fs::read_to_string(&args[1]).unwrap_or_else(|error| {
            eprintln!("{}: {error}", args[1]);
            process::exit(1);
        });
        let module = llvm_parse::syntax::parse(&input).unwrap_or_else(|error| {
            eprintln!("{}: {error}", args[1]);
            process::exit(1);
        });
        let printed = llvm_print::syntax::print_module(&module);
        let reparsed = llvm_parse::syntax::parse(&printed).unwrap_or_else(|error| {
            eprintln!("{}: reparse: {error}", args[1]);
            process::exit(1);
        });
        if module != reparsed {
            eprintln!("{}: parse/print/parse changed the module", args[1]);
            process::exit(1);
        }
        print!("{printed}");
        return;
    }
    let mut failed = false;
    let mut count = 0;
    let mut functions = 0;
    let mut instructions = 0;
    let mut retained_items = 0;
    let mut retained_constants = 0;
    let mut unknown_result_types = 0;
    for path in args {
        count += 1;
        let result = (|| -> Result<(usize, usize, usize, usize, usize), String> {
            let input = fs::read_to_string(&path).map_err(|e| e.to_string())?;
            let module = llvm_parse::syntax::parse(&input).map_err(|e| e.to_string())?;
            if env::var_os("LLPARSE_VERIFY").is_some() {
                verify_module(&module).map_err(|e| e.to_string())?;
            }
            let printed = llvm_print::syntax::print_module(&module);
            let reparsed =
                llvm_parse::syntax::parse(&printed).map_err(|e| format!("reparse: {e}"))?;
            if module != reparsed {
                return Err("parse/print/parse changed the module".into());
            }
            if env::var_os("LLPARSE_DETAILS").is_some() {
                for item in &module.items {
                    if let Item::Other(text) = item {
                        eprintln!("{path}: other item: {}", text.lines().next().unwrap_or(""));
                    }
                }
                for global in module.globals() {
                    if let Some(Constant::Other { text, .. }) = &global.initializer {
                        eprintln!("{path}: other constant @{}: {text}", global.name);
                    }
                }
                for function in module.functions() {
                    for instruction in function.instructions() {
                        if instruction.result.is_some() && instruction.result_type.is_none() {
                            eprintln!(
                                "{path}: unknown result type @{}: {}",
                                function.name,
                                instruction.text.lines().next().unwrap_or("")
                            );
                        }
                    }
                }
            }
            Ok((
                module.functions().count(),
                module.functions().map(|f| f.instructions().count()).sum(),
                module
                    .items
                    .iter()
                    .filter(|item| matches!(item, Item::Other(_)))
                    .count(),
                module
                    .globals()
                    .filter(|global| matches!(global.initializer, Some(Constant::Other { .. })))
                    .count(),
                module
                    .functions()
                    .flat_map(|function| function.instructions())
                    .filter(|instruction| {
                        instruction.result.is_some() && instruction.result_type.is_none()
                    })
                    .count(),
            ))
        })();
        match result {
            Ok((f, ins, others, constants, types)) => {
                functions += f;
                instructions += ins;
                retained_items += others;
                retained_constants += constants;
                unknown_result_types += types;
            }
            Err(message) => {
                eprintln!("{path}: {message}");
                failed = true;
            }
        }
    }
    eprintln!(
        "checked {count} files, {functions} functions, {instructions} instructions; {retained_items} other items, {retained_constants} other constants, {unknown_result_types} unknown result types"
    );
    if failed {
        process::exit(1);
    }
}
