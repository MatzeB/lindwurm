//! Build, inspect, edit and transform LLVM IR without reading LLVM source.
use llparse::llvm_ir::{
    InstructionData, IntegerFlags, MetadataNodeData, MetadataValue, Module, Opcode, OperandOwner,
    Type,
};
use llparse::{llvm_print, llvm_transform};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut module = Module::new();
    let i32 = Type::Integer(32);
    let function = module.add_function_with_type("increment", i32.clone())?;
    let x = module.add_argument(function, i32.clone(), Some("x".into()))?;
    let block = module.append_block(function, Some("entry".into()))?;
    let one = module.add_integer_constant(i32.clone(), 1)?;
    let two = module.add_integer_constant(i32.clone(), 2)?;
    let sum = module.append_instruction_with_operands(
        block,
        Opcode::Add,
        Some((i32.clone(), Some("sum".into()))),
        InstructionData::IntegerArithmetic(IntegerFlags::default()),
        &[x, one],
    )?;
    let dead = module.append_instruction_with_operands(
        block,
        Opcode::Add,
        Some((i32.clone(), Some("unused".into()))),
        InstructionData::IntegerArithmetic(IntegerFlags::default()),
        &[x, x],
    )?;
    let result = module.instruction(sum)?.result.unwrap();
    module.append_instruction_with_operands(
        block,
        Opcode::Ret,
        None,
        InstructionData::Plain,
        &[result],
    )?;

    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0)?;
    module.rewrite_metadata_data(
        node,
        false,
        MetadataNodeData::Tuple {
            operands: vec![MetadataValue::TypedValue {
                ty: i32,
                operand: slot,
            }],
        },
        &[(slot, one)],
    )?;
    module.add_named_metadata("native.values".into(), vec![node])?;
    module.verify()?;

    // Replacement updates both the instruction and the metadata input.
    assert_eq!(module.value(one)?.uses().len(), 2);
    module.replace_all_uses(one, two)?;
    assert!(module.value(one)?.uses().is_empty());
    assert_eq!(module.value(two)?.uses().len(), 2);
    assert_eq!(module.operand(slot)?.value, Some(two));
    assert_eq!(module.value_function(x)?, Some(function));
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(node))?
            .collect::<Vec<_>>(),
        [slot]
    );
    assert_eq!(
        llvm_transform::eliminate_dead_code(&mut module, function)?,
        1
    );
    assert!(module.instruction(dead).is_err());
    module.verify()?;

    print!("{}", llvm_print::print_module(&module)?);
    Ok(())
}
