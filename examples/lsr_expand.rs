//! Materialize one value's recurrence at a return or an explicit block anchor.
//! This is an expansion diagnostic, not formula selection or the LSR pipeline.
use llparse::llvm_analysis::recurrence::LoopRecurrences;
use llparse::llvm_ir::{DataLayout, Opcode};
use llparse::llvm_transform::{
    self,
    lsr_expand::{ExpansionInputs, ExpansionOptions, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() < 4 {
        return Err(
            "usage: lsr_expand FILE FUNCTION HEADER VALUE [--before=BLOCK] [--post-increment=HEADER ...]".into(),
        );
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(&args[0])?)?;
    let layout =
        DataLayout::for_module_with_default(&module, llvm_transform::x86_default_data_layout());
    llvm_transform::lower_scalar_geps_in_module(&mut module, &layout)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).ok().flatten() == Some(args[1].as_str()))
        .map(|(id, _)| id)
        .ok_or("function not found")?;
    let blocks = module.function(function)?.blocks().to_vec();
    let header = blocks
        .iter()
        .copied()
        .find(|&b| {
            module.name_str(module.block(b).unwrap().value).unwrap() == Some(args[2].as_str())
        })
        .ok_or("header not found")?;
    let instructions: Vec<_> = blocks
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .collect();
    let value = module
        .function(function)?
        .arguments()
        .iter()
        .copied()
        .chain(
            instructions
                .iter()
                .filter_map(|&i| module.instruction(i).unwrap().result),
        )
        .find(|&v| module.name_str(v).unwrap() == Some(args[3].as_str()))
        .ok_or("value not found")?;
    let mut explicit_anchor = None;
    let mut options = ExpansionOptions::default();
    for option in &args[4..] {
        if let Some(name) = option.strip_prefix("--before=") {
            if explicit_anchor.is_some() {
                return Err("duplicate --before option".into());
            }
            let block = blocks
                .iter()
                .copied()
                .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
                .ok_or("insertion block not found")?;
            explicit_anchor = module.block(block)?.instructions().last().copied();
            continue;
        }
        let name = option
            .strip_prefix("--post-increment=")
            .ok_or("unknown expansion option")?;
        let header = blocks
            .iter()
            .copied()
            .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
            .ok_or("post-increment header not found")?;
        options.post_increment.insert(header);
    }
    let (before, slot) = if let Some(before) = explicit_anchor {
        (before, None)
    } else {
        let returns: Vec<_> = instructions
            .iter()
            .copied()
            .filter(|&i| module.instruction(i).unwrap().opcode == Opcode::Ret)
            .collect();
        if returns.len() != 1 {
            return Err("diagnostic requires one return instruction or --before=BLOCK".into());
        }
        let ret = returns[0];
        let slot = *module
            .instruction(ret)?
            .operands()
            .first()
            .ok_or("return has no value")?;
        (ret, Some(slot))
    };
    let mut analysis = LoopRecurrences::new(&module, function, &layout)?;
    let expression = analysis
        .describe_any(header, value)?
        .ok_or("no scalar expression for value")?;
    let data = ExpansionInputs::capture(analysis)?;
    let mut expander = ExpressionExpander::new(&mut module, function, &layout, &data)?;
    let replacement = expander.expand(&expression, header, before, &options)?;
    eprintln!(
        "emitted {} instructions; reused source: {}",
        expander.inserted().len(),
        replacement == value
    );
    drop(expander);
    if let Some(slot) = slot {
        module.set_operands_and_verify(&[(slot, replacement)])?;
    }
    module.verify()?;
    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
