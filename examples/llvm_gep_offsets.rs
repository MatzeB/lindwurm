//! Print scalar GEP decomposition for comparison with Python llparse.
use llparse::llvm_ir::{DataLayout, Opcode, decompose_gep};
use llparse::llvm_parse;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let path = std::env::args()
        .nth(1)
        .ok_or("expected an LLVM input path")?;
    let module = llvm_parse::parse(&std::fs::read_to_string(path)?)?;
    let layout = DataLayout::for_module(&module)?;
    for (function_index, (_, function)) in module.functions().enumerate() {
        let instructions = function
            .blocks()
            .iter()
            .flat_map(|&block| module.block(block).unwrap().instructions())
            .copied();
        for (index, id) in instructions.enumerate() {
            let instruction = module.instruction(id)?;
            if instruction.opcode != Opcode::GetElementPtr {
                continue;
            }
            match decompose_gep(&module, id, &layout) {
                Ok(offset) => {
                    let terms = offset
                        .terms
                        .iter()
                        .map(|term| {
                            let position = instruction
                                .operands()
                                .iter()
                                .position(|&slot| {
                                    module.operand(slot).unwrap().value == Some(term.index)
                                })
                                .unwrap();
                            format!("{position}:{}", term.stride)
                        })
                        .collect::<Vec<_>>()
                        .join(",");
                    println!(
                        "{function_index}\t{index}\t{}\t{}\t{terms}",
                        offset.index_bits, offset.constant
                    );
                }
                Err(_) => println!("{function_index}\t{index}\tunsupported"),
            }
        }
    }
    Ok(())
}
