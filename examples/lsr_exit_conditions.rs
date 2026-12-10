//! Inspect native rotated-loop exit preparation without formula application.
use llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
use llparse::llvm_ir::{BranchOperands, InstructionId, Module, ValueKind};
use llparse::{llvm_parse, llvm_print, llvm_transform};
fn label(
    module: &Module,
    function: llparse::llvm_ir::FunctionId,
    instruction: InstructionId,
) -> String {
    for &block in module.function(function).unwrap().blocks() {
        let Some(&terminator) = module.block(block).unwrap().instructions().last() else {
            continue;
        };
        let name = module
            .name_str(module.block(block).unwrap().value)
            .unwrap()
            .unwrap_or("-");
        if terminator == instruction {
            return format!("terminator:{name}");
        }
        if let Some(BranchOperands::Conditional { condition, .. }) =
            module.instruction(terminator).unwrap().branch_operands()
        {
            let value = module.operand(condition).unwrap().value.unwrap();
            if module.value(value).unwrap().kind == ValueKind::Instruction(instruction) {
                return format!("condition:{name}");
            }
        }
    }
    module
        .instruction(instruction)
        .unwrap()
        .result
        .and_then(|v| module.name_str(v).unwrap())
        .unwrap_or("-")
        .into()
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if args.len() != 3 && !(args.len() == 4 && args[3] == "--summary") {
        return Err("usage: lsr_exit_conditions FILE FUNCTION HEADER [--summary]".into());
    }
    let mut module = llvm_parse::parse_module(&std::fs::read_to_string(&args[0])?)?;
    let function = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(args[1].as_str()))
        .ok_or("unknown function")?
        .0;
    let block = *module
        .function(function)?
        .blocks()
        .iter()
        .find(|&&b| {
            module.name_str(module.block(b).unwrap().value).unwrap() == Some(args[2].as_str())
        })
        .ok_or("unknown header")?;
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &module,
        llvm_transform::x86_default_data_layout(),
    );
    let report = llvm_transform::prepare_lsr_exit_conditions(
        &mut module,
        block,
        &layout,
        &X86StrengthReductionPolicy::default(),
    )?;
    if args.len() == 4 {
        println!(
            "position\t{}",
            report
                .increment_position()
                .map(|id| label(&module, function, id))
                .unwrap_or("-".into())
        );
        for &(user, value) in report.post_increment_uses() {
            println!(
                "post\t{}\t{}",
                label(&module, function, user),
                module.name_str(value)?.unwrap_or("-")
            );
        }
        for &id in report.moved() {
            println!(
                "moved\t{}\t{}",
                module
                    .name_str(module.instruction(id)?.result.unwrap())?
                    .unwrap_or("-"),
                module
                    .name_str(module.block(module.instruction(id)?.parent)?.value)?
                    .unwrap_or("-")
            );
        }
        for &(source, cloned) in report.cloned() {
            println!(
                "cloned\t{}\t{}",
                module
                    .name_str(module.instruction(source)?.result.unwrap())?
                    .unwrap_or("-"),
                label(&module, function, cloned)
            );
        }
    } else {
        eprintln!("{report:#?}");
        print!("{}", llvm_print::print_module(&module)?);
    }
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}
