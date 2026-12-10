use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/swift_error.ll");

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, _)| module.name_str(*id).unwrap() == Some(name))
        .unwrap()
        .0
}

fn instruction(module: &Module, name: &str) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(named(module, name)).unwrap().kind else {
        panic!()
    };
    id
}

fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .filter(|&id| module.instruction(id).unwrap().opcode.is_call_like())
        .collect()
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
}

#[test]
fn native_tags_load_store_and_call_inheritance_roundtrip() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    for name in ["arg", "err", "counted"] {
        assert_eq!(module.is_swift_error_value(named(&module, name)), Ok(true));
    }
    for name in ["ordinary", "other", "loaded", "take"] {
        assert_eq!(module.is_swift_error_value(named(&module, name)), Ok(false));
    }
    for call in &calls(&module)[..3] {
        assert_eq!(
            module.call_argument_has_attribute(*call, 0, AttributeKind::SwiftError),
            Ok(true)
        );
    }
    stable(&module);
}

#[test]
fn inalloca_and_swifterror_markers_can_coexist_without_weakening_shape_checks() {
    let mut module = Module::new();
    let function = module.add_function("f");
    let block = module.append_block(function, None).unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let properties = AllocaProperties {
        allocated_type: ptr.clone(),
        inalloca: true,
        swifterror: true,
        alignment: None,
        address_space: 0,
    };
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let instruction = module
        .append_instruction_with_operands(
            block,
            Opcode::Alloca,
            Some((ptr.clone(), Some("combined".into()))),
            InstructionData::Alloca(Some(properties.clone())),
            &[one],
        )
        .unwrap();
    let value = module.instruction(instruction).unwrap().result.unwrap();
    assert_eq!(module.is_swift_error_value(value), Ok(true));
    let mut invalid = properties.clone();
    invalid.allocated_type = Type::Integer(64);
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Alloca,
            Some((ptr, None)),
            InstructionData::Alloca(Some(invalid.clone())),
            &[one]
        ),
        Err(IrError::InvalidAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_alloca_properties(instruction, invalid),
        Err(IrError::InvalidAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut single = properties.clone();
    single.inalloca = false;
    module.set_alloca_properties(instruction, single).unwrap();
    module
        .set_alloca_properties(instruction, properties)
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("alloca inalloca swifterror ptr")
    );
    stable(&module);
}

#[test]
fn invalid_swift_allocas_and_escaping_uses_are_rejected() {
    for operation in [
        "%e = alloca swifterror i64",
        "%e = alloca swifterror ptr, i64 0",
        "%e = alloca swifterror ptr, i64 2",
        "%e = alloca swifterror ptr, i64 %n",
    ] {
        let source = format!("define void @f(i64 %n) {{ {operation}\n ret void }}\n");
        assert!(llvm_parse::parse_module(&source).is_err(), "{operation}");
    }
    for usage in [
        "store ptr %e, ptr %p",
        "%x = icmp eq ptr %e, null",
        "%x = getelementptr i8, ptr %e, i64 0",
        "%x = freeze ptr %e",
        "call void @plain(ptr %e)",
        "call void @take(ptr %p)",
        "call void @plain(ptr swifterror %p)",
    ] {
        let source = format!(
            "declare void @plain(ptr)\ndeclare void @take(ptr swifterror)\ndefine void @f(ptr %p) {{ %e = alloca swifterror ptr\n {usage}\n ret void }}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{usage}");
    }
}

#[test]
fn rejected_property_and_argument_edits_preserve_the_entire_graph() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let err = instruction(&module, "err");
    let ordinary = named(&module, "ordinary");
    let ValueKind::Argument { function, index } = module.value(ordinary).unwrap().kind else {
        panic!()
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(
            function,
            index,
            vec![Attribute::Flag(AttributeKind::SwiftError)]
        ),
        Err(IrError::InvalidAttribute)
    );
    // A second swifterror formal is separately rejected by signature checks.
    assert_eq!(format!("{module:?}"), before);
    let ValueKind::Argument { function, index } = module.value(named(&module, "arg")).unwrap().kind
    else {
        panic!()
    };
    assert_eq!(
        module.set_argument_attributes(function, index, vec![]),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = module
        .instruction(err)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    properties.swifterror = false;
    assert_eq!(
        module.set_alloca_properties(err, properties),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let explicit = calls(&module)[1];
    let mut properties = module
        .instruction(explicit)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.argument_attributes[0].clear();
    assert_eq!(
        module.set_call_properties(explicit, properties),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let ValueKind::Function(plain) = module.value(named(&module, "plain")).unwrap().kind else {
        panic!()
    };
    // A callee-side edit must inspect direct callers inheriting the new flag.
    assert_eq!(
        module.set_argument_attributes(plain, 0, vec![Attribute::Flag(AttributeKind::SwiftError)]),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn operand_replacement_rauw_and_instruction_rewrites_recheck_origins() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let call = calls(&module)[0];
    let (callee, argument) = {
        let operands = module.instruction(call).unwrap().call_operands().unwrap();
        (operands.callee, operands.arguments[0])
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(argument, named(&module, "other")),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_operand(callee, named(&module, "plain")),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(named(&module, "err"), named(&module, "other")),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let err = instruction(&module, "err");
    let mut properties = module
        .instruction(err)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    properties.swifterror = false;
    assert_eq!(
        module.rewrite_instruction(
            err,
            Opcode::Alloca,
            InstructionData::Alloca(Some(properties)),
            &[]
        ),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let counted = instruction(&module, "counted");
    let slot = module.instruction(counted).unwrap().operands()[0];
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.set_operand(slot, two), Err(IrError::InvalidAlloca));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn related_store_edits_validate_the_final_state() {
    let mut module = llvm_parse::parse_module("define void @f() {\n %a = alloca swifterror ptr\n %b = alloca swifterror ptr\n store ptr %a, ptr %a\n ret void\n}\n").unwrap();
    let store = module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Store)
        .unwrap();
    let slots = module.instruction(store).unwrap().operands().to_vec();
    let b = named(&module, "b");
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[0], b),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_operand(slots[1], b),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_operands(&[(slots[0], b), (slots[1], b)])
        .unwrap();
    stable(&module);
}

#[test]
fn native_construction_and_staged_calls_use_the_same_contract_checks() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let alloca = AllocaProperties {
        allocated_type: ptr.clone(),
        inalloca: false,
        swifterror: true,
        alignment: None,
        address_space: 0,
    };
    let err = module
        .append_instruction_with_operands(
            block,
            Opcode::Alloca,
            Some((ptr.clone(), Some("err".into()))),
            InstructionData::Alloca(Some(alloca)),
            &[],
        )
        .unwrap();
    let value = module.instruction(err).unwrap().result.unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Freeze,
            Some((ptr.clone(), None)),
            InstructionData::Plain,
            &[value]
        ),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let callee = module
        .add_function_signature("take", Type::Void, false, true)
        .unwrap();
    module.add_argument(callee, ptr.clone(), None).unwrap();
    module
        .set_argument_attributes(callee, 0, vec![Attribute::Flag(AttributeKind::SwiftError)])
        .unwrap();
    let call = module
        .append_instruction(block, Opcode::Call, None, 2)
        .unwrap();
    module
        .set_call_properties(call, CallProperties::new(Type::Void, vec![ptr]))
        .unwrap();
    // The unfilled callee might provide an inherited attribute.
    module
        .set_operand(module.instruction(call).unwrap().operands()[1], value)
        .unwrap();
    module
        .set_operand(
            module.instruction(call).unwrap().operands()[0],
            module.function(callee).unwrap().value,
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn staged_inputs_allow_related_caller_and_callee_contract_changes() {
    let mut module = llvm_parse::parse_module("declare void @take(ptr)\ndefine void @f(ptr %arg) { call void @take(ptr %arg)\n ret void }\n").unwrap();
    let arg = named(&module, "arg");
    let ValueKind::Argument {
        function: caller,
        index,
    } = module.value(arg).unwrap().kind
    else {
        panic!()
    };
    let ValueKind::Function(callee) = module.value(named(&module, "take")).unwrap().kind else {
        panic!()
    };
    let attributes = vec![Attribute::Flag(AttributeKind::SwiftError)];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(caller, index, attributes.clone()),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(
        module.set_argument_attributes(callee, 0, attributes.clone()),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    let call = calls(&module)[0];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    assert_eq!(module.clear_operand(slot), Ok(Some(arg)));
    module
        .set_argument_attributes(caller, index, attributes.clone())
        .unwrap();
    module
        .set_argument_attributes(callee, 0, attributes)
        .unwrap();
    module.set_operand(slot, arg).unwrap();
    assert_eq!(module.is_swift_error_value(arg), Ok(true));
    stable(&module);
}

#[test]
fn appending_a_forbidden_phi_input_fails_before_allocating_slots() {
    let mut module = llvm_parse::parse_module("define void @f(ptr swifterror %e) {\nentry: br label %loop\nloop:\n %p = phi ptr [ null, %entry ], [ null, %loop ]\n br label %loop\n}\n").unwrap();
    let phi = instruction(&module, "p");
    let block = module.instruction(phi).unwrap().parent;
    let value = named(&module, "e");
    let before = format!("{module:?}");
    assert_eq!(
        module.append_phi_incoming(phi, value, block),
        Err(IrError::InvalidSwiftError)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn unchecked_source_still_fails_final_verification_with_valid_links() {
    let module = llvm_parse::parse_module_unverified(
        "define void @f(ptr swifterror %e) { %x = freeze ptr %e\n ret void }\n",
    )
    .unwrap();
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidSwiftError));
}

#[test]
fn lcssa_declines_escaping_swift_storage_before_editing_the_loop() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/swift_error_lcssa.ll")).unwrap();
    let header = module
        .instruction(instruction(&module, "e"))
        .unwrap()
        .parent;
    let before = format!("{module:?}");
    assert_eq!(
        llparse::llvm_transform::form_lcssa(&mut module, header),
        Ok(None)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}
