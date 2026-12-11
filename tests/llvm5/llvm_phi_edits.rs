use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{InstructionData, InstructionId, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/phi_edits.ll");
fn phi(module: &Module) -> InstructionId {
    let (_, f) = module.functions().next().unwrap();
    module.block(f.blocks()[1]).unwrap().instructions()[0]
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn replacing_parallel_inputs_preserves_phi_identity_flags_metadata_and_slots() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = phi(&module);
    let (_, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let x = f.arguments()[1];
    let y = f.arguments()[2];
    let order = f.use_list_orders()[0];
    let original = module.instruction(id).unwrap();
    let slots = original.operands().to_vec();
    let data = original.data().clone();
    let metadata = original.metadata().to_vec();
    let result = original.result.unwrap();
    let result_uses = module.value(result).unwrap().uses().to_vec();
    let before = stable(&module);
    let x_uses = module.value_uses(x).unwrap();
    module
        .set_phi_incomings(id, &[(x, entry), (x, entry)])
        .unwrap();
    assert_eq!(module.value_uses(x).unwrap(), x_uses);
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_eq!(stable(&module), before);
    module
        .set_phi_incomings(id, &[(y, entry), (y, entry)])
        .unwrap();
    let current = module.instruction(id).unwrap();
    assert_eq!(current.result, Some(result));
    assert_eq!(current.operands(), slots);
    assert_eq!(current.data(), &data);
    assert_eq!(current.metadata(), metadata);
    assert_eq!(module.name_str(result).unwrap(), Some("result"));
    assert_eq!(module.value(result).unwrap().uses(), result_uses);
    assert!(module.value_uses(x).unwrap().is_empty());
    assert_eq!(module.value_uses(y).unwrap().len(), 2);
    assert!(!module.use_list_order_is_active(order).unwrap());
    stable(&module);
}

#[test]
fn resizing_reuses_prefix_slots_and_retires_removed_slots_without_recycling() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = phi(&module);
    let (_, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let join = f.blocks()[1];
    let condition = f.arguments()[0];
    let x = f.arguments()[1];
    let old = module.instruction(id).unwrap().operands().to_vec();
    module
        .set_phi_incomings(id, &[(x, entry), (x, entry), (x, entry)])
        .unwrap();
    let grown = module.instruction(id).unwrap().operands().to_vec();
    assert_eq!(&grown[..old.len()], old);
    assert_eq!(module.verify(), Err(IrError::InvalidPhi)); // edge repair is staged
    let terminator = *module.block(entry).unwrap().instructions().last().unwrap();
    module.erase_instruction(terminator).unwrap();
    let zero = module
        .add_constant_value(Type::Integer(1), llparse::llvm_ir::Constant::Bool(false))
        .unwrap();
    let one = module
        .add_constant_value(Type::Integer(1), llparse::llvm_ir::Constant::Bool(true))
        .unwrap();
    let label = module.block(join).unwrap().value;
    let switch = module
        .append_instruction_with_operands(
            entry,
            Opcode::Switch,
            None,
            InstructionData::Plain,
            &[condition, label, zero, label, one, label],
        )
        .unwrap();
    stable(&module);
    module.set_phi_incomings(id, &[(x, entry)]).unwrap();
    assert_eq!(module.instruction(id).unwrap().operands(), &old[..2]);
    for &slot in &grown[2..] {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
    }
    module.erase_instruction(switch).unwrap();
    let branch = module
        .append_instruction_with_operands(entry, Opcode::Br, None, InstructionData::Plain, &[label])
        .unwrap();
    stable(&module);
    module
        .set_phi_incomings(id, &[(x, entry), (x, entry)])
        .unwrap();
    for &slot in &module.instruction(id).unwrap().operands()[2..] {
        assert!(!grown.contains(&slot));
    }
    module.erase_instruction(branch).unwrap();
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[condition, label, label],
        )
        .unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_lists_preserve_uses_hints_and_the_complete_original_phi() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = phi(&module);
    let (_, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let x = f.arguments()[1];
    let y = f.arguments()[2];
    let order = f.use_list_orders()[0];
    let before = stable(&module);
    let uses = module.value_uses(x).unwrap();
    assert_eq!(
        module.set_phi_incomings(id, &[(x, entry), (y, entry)]),
        Err(IrError::InvalidPhi)
    );
    let wrong = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.set_phi_incomings(id, &[(wrong, entry)]),
        Err(IrError::TypeMismatch)
    );
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let other_phi = phi(&other);
    let (_, f) = other.functions().next().unwrap();
    let foreign_block = f.blocks()[0];
    let foreign_value = f.arguments()[1];
    assert_eq!(
        module.set_phi_incomings(id, &[(x, foreign_block)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_phi_incomings(id, &[(foreign_value, entry)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_phi_incomings(other_phi, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(module.value_uses(x).unwrap(), uses);
    assert!(module.use_list_order_is_active(order).unwrap());
    // A block in this module but another function is a scope error.
    let local_function = module.add_function_with_type("g", Type::Void).unwrap();
    let wrong_value = module
        .add_argument(local_function, Type::Float, None)
        .unwrap();
    let wrong_block = module.append_block(local_function, None).unwrap();
    module
        .append_instruction_with_operands(
            wrong_block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[],
        )
        .unwrap();
    let with_g = stable(&module);
    assert_eq!(
        module.set_phi_incomings(id, &[(x, wrong_block)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.set_phi_incomings(id, &[(wrong_value, entry)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(stable(&module), with_g);
    assert_eq!(module.value_uses(x).unwrap(), uses);
}

#[test]
fn empty_lists_and_self_references_support_staged_native_loop_construction() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f() {\nentry:\n ret i32 0\ndead:\n %p = phi i32\n ret i32 %p\n}\n",
    )
    .unwrap();
    let id = phi(&module);
    let (_, f) = module.functions().next().unwrap();
    let dead = f.blocks()[1];
    let result = module.instruction(id).unwrap().result.unwrap();
    let ret = *module.block(dead).unwrap().instructions().last().unwrap();
    module.erase_instruction(ret).unwrap();
    let label = module.block(dead).unwrap().value;
    module
        .append_instruction_with_operands(dead, Opcode::Br, None, InstructionData::Plain, &[label])
        .unwrap();
    module.set_phi_incomings(id, &[(result, dead)]).unwrap();
    stable(&module);
    module.set_phi_incomings(id, &[]).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidPhi));
    let branch = *module.block(dead).unwrap().instructions().last().unwrap();
    module.erase_instruction(branch).unwrap();
    module
        .append_instruction_with_operands(
            dead,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[result],
        )
        .unwrap();
    stable(&module);
}

#[test]
fn staged_inputs_can_be_replaced_while_reusing_existing_operand_slots() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    let phi = module
        .append_instruction(block, Opcode::Phi, Some((TypeRef::I32, None)), 2)
        .unwrap();
    let value = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    let appended = module.append_phi_incoming(phi, value, block).unwrap();
    assert_eq!(module.operand(slots[0]).unwrap().value, None);
    module.set_phi_incomings(phi, &[(value, block)]).unwrap();
    assert_eq!(module.instruction(phi).unwrap().operands()[0], slots[0]);
    assert_eq!(module.instruction(phi).unwrap().operands()[1], slots[1]);
    for slot in appended {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
    }
    assert_eq!(
        module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        1
    );
    module.verify_links().unwrap();
}
