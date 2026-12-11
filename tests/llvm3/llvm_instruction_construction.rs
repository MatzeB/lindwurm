// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    CallProperties, FastMathFlags, InstructionData, IntegerFlags, IrError, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn complete_native_instructions_have_typed_properties_and_reciprocal_uses() {
    let mut module = Module::new();
    let i32 = TypeRef::I32;
    let callee = module
        .add_function_signature("callee", i32, false, true)
        .unwrap();
    module.add_argument(callee, i32, None).unwrap();
    let callee = module.function(callee).unwrap().value;
    let function = module.add_function_with_type("f", i32).unwrap();
    let x = module
        .add_argument(function, i32, Some("x".into()))
        .unwrap();
    let entry = module.append_block(function, Some("entry".into())).unwrap();
    let product = module
        .append_instruction_with_operands(
            entry,
            Opcode::Mul,
            Some((i32, Some("product".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags {
                nsw: true,
                ..IntegerFlags::default()
            }),
            &[x, x],
        )
        .unwrap();
    let product = module.instruction(product).unwrap().result.unwrap();
    let call = module
        .append_instruction_with_operands(
            entry,
            Opcode::Call,
            Some((i32, Some("call".into()))),
            InstructionData::Call(Some(CallProperties::new(i32, vec![TypeRef::I32]))),
            &[callee, product],
        )
        .unwrap();
    let result = module.instruction(call).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[result],
        )
        .unwrap();
    assert_eq!(module.value(x).unwrap().uses().len(), 2);
    assert_eq!(module.value(product).unwrap().uses().len(), 1);
    assert_eq!(module.value(result).unwrap().uses().len(), 1);
    let text = stable(&module);
    assert!(text.contains("mul nsw i32 %x, %x"));
    assert!(text.contains("call i32 @callee(i32 %product)"));
}

#[test]
fn complete_cfg_and_phi_construction_can_finish_a_native_function() {
    let mut module = Module::new();
    let function = module
        .add_function_with_type("diamond", Type::Integer(32))
        .unwrap();
    let condition = module
        .add_argument(function, Type::Integer(1), Some("condition".into()))
        .unwrap();
    let x = module
        .add_argument(function, Type::Integer(32), Some("x".into()))
        .unwrap();
    let entry = module.append_block(function, Some("entry".into())).unwrap();
    let left = module.append_block(function, Some("left".into())).unwrap();
    let right = module.append_block(function, Some("right".into())).unwrap();
    let join = module.append_block(function, Some("join".into())).unwrap();
    let left_value = module.block(left).unwrap().value;
    let right_value = module.block(right).unwrap().value;
    let join_value = module.block(join).unwrap().value;
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[condition, left_value, right_value],
        )
        .unwrap();
    for block in [left, right] {
        module
            .append_instruction_with_operands(
                block,
                Opcode::Br,
                None,
                InstructionData::Plain,
                &[join_value],
            )
            .unwrap();
    }
    let phi = module
        .append_instruction_with_operands(
            join,
            Opcode::Phi,
            Some((TypeRef::I32, Some("phi".into()))),
            InstructionData::Phi(FastMathFlags::default()),
            &[x, left_value, x, right_value],
        )
        .unwrap();
    let result = module.instruction(phi).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(
            join,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[result],
        )
        .unwrap();
    assert_eq!(module.predecessors(join).unwrap(), [left, right]);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn rejected_insertions_preserve_names_order_uses_and_use_list_hints() {
    let mut module = llvm_parse::parse("define i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, %x\n ret i32 %sum\n uselistorder i32 %x, { 1, 0 }\n}\n").unwrap();
    let (function, f) = module.functions().next().unwrap();
    let x = f.arguments()[0];
    let block = f.blocks()[0];
    let order = f.use_list_orders()[0];
    let anchor = module.block(block).unwrap().instructions()[1];
    let items = module.block(block).unwrap().items().to_vec();
    let uses = module.value(x).unwrap().uses().to_vec();
    let before = stable(&module);
    for (opcode, result, data, values, expected) in [
        (
            Opcode::Add,
            Some((TypeRef::I64, Some("bad".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            vec![x, x],
            IrError::TypeMismatch,
        ),
        (
            Opcode::Freeze,
            Some((TypeRef::I32, Some("bad".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            vec![x],
            IrError::InvalidInstructionData,
        ),
        (
            Opcode::Ret,
            None,
            InstructionData::Plain,
            vec![],
            IrError::TypeMismatch,
        ),
    ] {
        assert_eq!(
            module.insert_instruction_with_operands_before(anchor, opcode, result, data, &values),
            Err(expected)
        );
        assert_eq!(module.block(block).unwrap().items(), items);
        assert_eq!(module.value(x).unwrap().uses(), uses);
        assert!(module.use_list_order_is_active(order).unwrap());
        assert_eq!(stable(&module), before);
    }
    let mut foreign_module = Module::new();
    let foreign_function = foreign_module.add_function("foreign");
    let foreign_value = foreign_module
        .add_argument(foreign_function, Type::Integer(32), None)
        .unwrap();
    assert_eq!(
        module.insert_instruction_with_operands_before(
            anchor,
            Opcode::Freeze,
            Some((TypeRef::I32, None)),
            InstructionData::Plain,
            &[foreign_value]
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
    let other_function = module.add_function("other");
    let other = module
        .add_argument(other_function, Type::Integer(32), None)
        .unwrap();
    assert_eq!(
        module.insert_instruction_with_operands_before(
            anchor,
            Opcode::Freeze,
            Some((TypeRef::I32, None)),
            InstructionData::Plain,
            &[other]
        ),
        Err(IrError::CrossFunction)
    );
    assert!(module.value(other).unwrap().uses().is_empty());
    let other_block = module.append_block(other_function, None).unwrap(); // Still staged during insertion below.
    let inserted = module
        .insert_instruction_with_operands_before(
            anchor,
            Opcode::Freeze,
            Some((TypeRef::I32, Some("new".into()))),
            InstructionData::Plain,
            &[x],
        )
        .unwrap();
    assert_eq!(module.instruction(inserted).unwrap().parent, block);
    assert!(!module.use_list_order_is_active(order).unwrap());
    assert_eq!(module.function(function).unwrap().blocks(), &[block]);
    module.verify_links().unwrap();
    module
        .append_instruction_with_operands(
            other_block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[],
        )
        .unwrap();
    stable(&module);
}
