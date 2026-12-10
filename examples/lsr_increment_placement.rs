//! Inspect placement of existing constant-step integer loop increments.
use llparse::{llvm_parse, llvm_print, llvm_transform};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if !(4..=5).contains(&args.len()) {
        return Err(
            "usage: lsr_increment_placement FILE FUNCTION HEADER BLOCK [BEFORE_VALUE]".into(),
        );
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(&args[0])?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).ok().flatten() == Some(args[1].as_str()))
        .map(|(id, _)| id)
        .ok_or("unknown function")?;
    let blocks = module.function(function)?.blocks().to_vec();
    let find_block = |name: &str| {
        blocks
            .iter()
            .copied()
            .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
    };
    let header = find_block(&args[2]).ok_or("unknown header")?;
    let block = find_block(&args[3]).ok_or("unknown insertion block")?;
    let instructions = module.block(block)?.instructions();
    let position = if let Some(name) = args.get(4) {
        instructions
            .iter()
            .copied()
            .find(|&id| {
                module
                    .instruction(id)
                    .unwrap()
                    .result
                    .is_some_and(|v| module.name_str(v).unwrap() == Some(name.as_str()))
            })
            .ok_or("unknown insertion value")?
    } else {
        *instructions.last().ok_or("empty insertion block")?
    };
    let report = llvm_transform::place_lsr_increments(&mut module, header, position)?;
    eprintln!("{report:?}");
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
