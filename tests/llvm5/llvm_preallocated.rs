use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/preallocated_frame.ll");

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, _)| module.name_str(*id).unwrap() == Some(name))
        .unwrap()
        .0
}
fn setup(module: &Module) -> InstructionId {
    let ValueKind::Instruction(id) = module.value(named(module, "setup")).unwrap().kind else {
        panic!()
    };
    id
}
fn consumer(module: &Module) -> InstructionId {
    let block = module.instruction(setup(module)).unwrap().parent;
    module.block(block).unwrap().instructions()[1]
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn completed_calls_require_a_matching_frame_or_musttail() {
    stable(&llvm_parse::parse_module(SOURCE).unwrap());
    for source in [
        SOURCE.replace(" [ \"preallocated\"(token %setup) ]", ""),
        SOURCE.replace("i32 1)", "i32 2)"),
        SOURCE.replace("i32 1)", "i32 undef)"),
        SOURCE.replace("ptr preallocated(i32), ptr", "ptr, ptr"),
        SOURCE.replace("call void @take", "musttail call void @take"),
        "declare void @take(ptr)\ndefine void @f(ptr %p) { call void @take(ptr preallocated(i32) %p)\n ret void }\n".into(),
    ] {
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidPreallocated), "{source}");
    }
    stable(&llvm_parse::parse_module("declare void @take(ptr preallocated(i32))\ndefine void @f(ptr preallocated(i32) %p) { musttail call void @take(ptr preallocated(i32) %p)\n ret void }\n").unwrap());
}

#[test]
fn call_property_edits_reject_mismatched_counts_and_tail_markers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = consumer(&module);
    let properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let mut changed = properties.clone();
    changed.tail_kind = TailCallKind::MustTail;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_call_properties(id, changed),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut changed = properties.clone();
    changed.argument_attributes[1].push(Attribute::Type {
        kind: AttributeKind::Preallocated,
        ty: Type::Integer(32),
    });
    assert_eq!(
        module.set_call_properties(id, changed),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut changed = properties;
    changed.operand_bundles.clear();
    let values = [
        named(&module, "take"),
        named(&module, "p"),
        named(&module, "p"),
    ];
    assert_eq!(
        module.set_call_properties_and_operands(id, changed, &values),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn callee_and_parameter_contract_can_change_together() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = consumer(&module);
    let ptr = Type::Pointer { address_space: 0 };
    let plain = module
        .add_function_signature("plain", Type::Void, false, true)
        .unwrap();
    module.add_argument(plain, ptr.clone(), None).unwrap();
    module.add_argument(plain, ptr, None).unwrap();
    let target = module.function(plain).unwrap().value;
    let mut properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.argument_attributes[1].push(Attribute::Type {
        kind: AttributeKind::Preallocated,
        ty: Type::Integer(32),
    });
    let slot = module.instruction(id).unwrap().operands()[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, target),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(
        module.set_call_properties(id, properties.clone()),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let values = [
        target,
        named(&module, "p"),
        named(&module, "p"),
        named(&module, "setup"),
    ];
    module
        .set_call_properties_and_operands(id, properties.clone(), &values)
        .unwrap();
    let before = format!("{module:?}");
    module
        .set_call_properties_and_operands(id, properties, &values)
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn setup_input_callee_rewrites_and_names_preserve_consumers_on_rejection() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = setup(&module);
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let two = module
        .add_constant_value(Type::Integer(32), Constant::Integer(2.into()))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[1], two),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let target = named(&module, "fn");
    assert_eq!(
        module.set_operand(slots[0], target),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let size = module.operand(slots[1]).unwrap().value.unwrap();
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Call,
            InstructionData::Call(Some(properties)),
            &[target, size]
        ),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let function = named(&module, "llvm.call.preallocated.setup");
    assert_eq!(
        module.set_name(function, Some("ordinary".into())),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn inherited_attribute_edits_recheck_call_frame_consumers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ValueKind::Function(function) = module.value(named(&module, "take")).unwrap().kind else {
        panic!()
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(function, 0, vec![]),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_argument_attributes(
            function,
            1,
            vec![Attribute::Type {
                kind: AttributeKind::Preallocated,
                ty: Type::Integer(32)
            }]
        ),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut plain = llvm_parse::parse_module(
        "declare void @take(ptr)\ndefine void @f(ptr %p) { call void @take(ptr %p)\n ret void }\n",
    )
    .unwrap();
    let ValueKind::Function(function) = plain.value(named(&plain, "take")).unwrap().kind else {
        panic!()
    };
    let before = format!("{plain:?}");
    assert_eq!(
        plain.set_argument_attributes(
            function,
            0,
            vec![Attribute::Type {
                kind: AttributeKind::Preallocated,
                ty: Type::Integer(32)
            }]
        ),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{plain:?}"), before);
    stable(&module);
}

#[test]
fn frame_tokens_can_be_swapped_atomically_but_not_shared_by_two_calls() {
    let source = "declare token @llvm.call.preallocated.setup(i32)\ndeclare void @take(ptr preallocated(i32))\ndefine void @f(ptr %p) {\n %first = call token @llvm.call.preallocated.setup(i32 1)\n %second = call token @llvm.call.preallocated.setup(i32 1)\n call void @take(ptr %p) [\"preallocated\"(token %first)]\n call void @take(ptr %p) [\"preallocated\"(token %second)]\n ret void\n uselistorder ptr %p, {1, 0}\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let first = named(&module, "first");
    let second = named(&module, "second");
    let first_use = module.value(first).unwrap().uses()[0];
    let second_use = module.value(second).unwrap().uses()[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(first_use, second),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(first, second),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_operands(&[(first_use, second), (second_use, first)])
        .unwrap();
    stable(&module);
    let invalid = source.replace("(token %second)", "(token %first)");
    let unchecked = llvm_parse::parse_module_unverified(&invalid).unwrap();
    unchecked.verify_links().unwrap();
    assert_eq!(unchecked.verify(), Err(IrError::InvalidPreallocated));
}

#[test]
fn cloning_a_frame_copies_its_setup_and_rejects_an_isolated_consumer() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let call = consumer(&module);
    let block = module.instruction(call).unwrap().parent;
    let ret = *module.block(block).unwrap().instructions().last().unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_instruction_before(call, ret, None, &[]),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    let copy = module.add_function("copy");
    let ptr = Type::Pointer { address_space: 0 };
    let p = module.add_argument(copy, ptr.clone(), None).unwrap();
    let function = module.add_argument(copy, ptr, None).unwrap();
    let copied = module
        .clone_block_to_end(
            block,
            copy,
            None,
            &[(named(&module, "p"), p), (named(&module, "fn"), function)],
        )
        .unwrap();
    let original = named(&module, "setup");
    let token = copied
        .values
        .iter()
        .find(|(old, _)| *old == original)
        .unwrap()
        .1;
    assert_ne!(token, original);
    assert_eq!(module.value(original).unwrap().uses().len(), 1);
    assert_eq!(module.value(token).unwrap().uses().len(), 1);
    stable(&module);
}

#[test]
fn native_construction_and_staged_setup_count_links_need_no_source() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let setup_fn = module
        .add_function_signature("llvm.call.preallocated.setup", Type::Token, false, true)
        .unwrap();
    module
        .add_argument(setup_fn, Type::Integer(32), None)
        .unwrap();
    let one = module
        .add_constant_value(Type::Integer(32), Constant::Integer(1.into()))
        .unwrap();
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            Some((Type::Token, None)),
            InstructionData::Call(Some(CallProperties::new(
                Type::Token,
                vec![Type::Integer(32)],
            ))),
            &[module.function(setup_fn).unwrap().value, one],
        )
        .unwrap();
    let token = module.instruction(id).unwrap().result.unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let take = module
        .add_function_signature("take", Type::Void, false, true)
        .unwrap();
    module.add_argument(take, ptr.clone(), None).unwrap();
    module
        .set_argument_attributes(
            take,
            0,
            vec![Attribute::Type {
                kind: AttributeKind::Preallocated,
                ty: Type::Integer(32),
            }],
        )
        .unwrap();
    let callee = module.function(take).unwrap().value;
    let value = module
        .add_constant_value(ptr.clone(), Constant::Null)
        .unwrap();
    let mut properties = CallProperties::new(Type::Void, vec![ptr]);
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(properties.clone())),
            &[callee, value]
        ),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    properties.operand_bundles.push(OperandBundle::new(
        OperandBundleKind::Preallocated,
        vec![Type::Token],
    ));
    module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(properties)),
            &[callee, value, token],
        )
        .unwrap();
    let size = module.instruction(id).unwrap().operands()[1];
    module.clear_operand(size).unwrap();
    let zero = module
        .add_constant_value(Type::Integer(32), Constant::Integer(0.into()))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(size, zero),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_operand(size, one).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}
