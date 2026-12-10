use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/preallocated_protocol.ll");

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
fn call_named(module: &Module, name: &str) -> InstructionId {
    let target = named(module, name);
    module
        .value(target)
        .unwrap()
        .uses()
        .iter()
        .find_map(|&slot| match module.operand(slot).unwrap().owner {
            OperandOwner::Instruction(id) => Some(id),
            _ => None,
        })
        .unwrap()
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
fn standalone_protocol_requires_literals_bounds_origins_and_callsite_attributes() {
    stable(&llvm_parse::parse_module(SOURCE).unwrap());
    let mut invalid = vec![
        SOURCE.replace("setup(i32 2)", "setup(i32 %n)"),
        SOURCE.replace("setup(i32 2)", "setup(i32 undef)"),
        SOURCE.replace("i32 0) preallocated(i32)", "i32 0)"),
        SOURCE.replace("i32 1) #0", "i32 1)"),
        SOURCE.replace("teardown(token %unused)", "teardown(token %other)"),
    ];
    for index in ["-1", "2", "%n", "undef"] {
        invalid.push(SOURCE.replace(
            "arg(token %setup, i32 0)",
            &format!("arg(token %setup, i32 {index})"),
        ));
    }
    invalid.push(
        SOURCE
            .replace(
                "%p = call ptr",
                "%early = call token @llvm.coro.save(ptr null)\n  %p = call ptr",
            )
            .replace("arg(token %setup,", "arg(token %early,"),
    );
    invalid.push(
        SOURCE
            .replace(
                "declare void @take",
                "declare void @llvm.test.consume(token)\ndeclare void @take",
            )
            .replace(
                "  ret void",
                "  call void @llvm.test.consume(token %setup)\n  ret void",
            ),
    );
    invalid.push(
        SOURCE
            .replace(
                "declare ptr @llvm.call.preallocated.arg(token, i32)",
                "declare ptr @llvm.call.preallocated.arg(token, i32) preallocated(i32)",
            )
            .replace("i32 0) preallocated(i32)", "i32 0)"),
    );
    for source in invalid {
        let source = source.replace("  uselistorder token %setup, { 2, 1, 0 }\n", "");
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        module.verify_links().unwrap();
        assert_eq!(
            module.verify(),
            Err(IrError::InvalidPreallocated),
            "{source}"
        );
    }
}

#[test]
fn intrinsic_schemas_validate_unused_declarations_and_incompatible_call_types() {
    for source in [
        "declare token @llvm.call.preallocated.setup(i64)\n",
        "declare token @llvm.call.preallocated.setup(i32, ...)\n",
        "declare i32 @llvm.call.preallocated.arg(token, i32)\n",
        "declare ptr addrspace(1) @llvm.call.preallocated.arg(token, i32)\n",
        "declare ptr @llvm.call.preallocated.teardown(token)\n",
        "define token @llvm.call.preallocated.setup(i32 %n) { ret token none }\n",
        "declare token @llvm.call.preallocated.setup(i32)\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\n %s = invoke token @llvm.call.preallocated.setup(i32 0) to label %normal unwind label %exception\nnormal: ret void\nexception: %lp = landingpad {ptr,i32} cleanup\n resume {ptr,i32} %lp\n}\n",
        "declare token @llvm.call.preallocated.setup(i32)\ndefine void @f() { %s = call token @llvm.call.preallocated.setup(i64 1)\n ret void }\n",
    ] {
        let module = llvm_parse::parse_module_unverified(source).unwrap();
        module.verify_links().unwrap();
        assert_eq!(
            module.verify(),
            Err(IrError::InvalidPreallocated),
            "{source}"
        );
    }
    stable(&llvm_parse::parse_module("declare token @llvm.call.preallocated.setup(i32)\ndefine void @f() { %zero = call token @llvm.call.preallocated.setup(i32 0)\n %negative = call token @llvm.call.preallocated.setup(i32 -1)\n ret void }\n").unwrap());
}

#[test]
fn integer_index_count_edits_and_rauw_preserve_exact_state_on_failure() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let p = instruction(&module, "p");
    let q = instruction(&module, "q");
    let setup = instruction(&module, "setup");
    let zero = module
        .operand(module.instruction(p).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    let index = module.instruction(q).unwrap().operands()[2];
    let count = module.instruction(setup).unwrap().operands()[1];
    let two = module.operand(count).unwrap().value.unwrap();
    let one = module.operand(index).unwrap().value.unwrap();
    let before = format!("{module:?}");
    for value in [two, named(&module, "n")] {
        assert_eq!(
            module.set_operand(index, value),
            Err(IrError::InvalidPreallocated)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(
        module.set_operand(count, one),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(zero, two),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    module.clear_operand(count).unwrap();
    let staged = format!("{module:?}");
    assert_eq!(
        module.set_operand(count, one),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), staged);
    module.set_operand(count, two).unwrap();
    stable(&module);
}

#[test]
fn token_callee_property_and_symbol_edits_recheck_standalone_users() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let p = instruction(&module, "p");
    let q = instruction(&module, "q");
    let teardown = call_named(&module, "llvm.call.preallocated.teardown");
    let before = format!("{module:?}");
    let p_slots = module.instruction(p).unwrap().operands().to_vec();
    assert_eq!(
        module.set_operand(p_slots[0], named(&module, "fn")),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(
        module.set_operand(p_slots[1], named(&module, "unused")),
        Err(IrError::InvalidPreallocated)
    );
    let slot = module.instruction(teardown).unwrap().operands()[1];
    assert_eq!(
        module.set_operand(slot, named(&module, "other")),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(
        module.replace_all_uses(named(&module, "setup"), named(&module, "unused")),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    for name in [
        "llvm.call.preallocated.arg",
        "llvm.call.preallocated.teardown",
    ] {
        assert_eq!(
            module.set_name(named(&module, name), Some("ordinary".into())),
            Err(IrError::InvalidPreallocated)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let mut properties = module
        .instruction(q)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.attribute_groups.clear();
    assert_eq!(
        module.set_call_properties(q, properties),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn attribute_group_changes_validate_the_proposed_callsite_contents() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    module
        .define_attribute_group(0, vec![Attribute::Flag(AttributeKind::NoInline)])
        .unwrap();
    stable(&module);
    let mut module = llvm_parse::parse_module("declare void @ordinary()\ndefine void @f() { call void @ordinary() #1\n ret void }\nattributes #1 = { noinline }\n").unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.define_attribute_group(
            1,
            vec![Attribute::Type {
                kind: AttributeKind::Preallocated,
                ty: Type::Integer(32)
            }]
        ),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn native_forward_group_construction_and_staged_indices_are_supported() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let setup_fn = module
        .add_function_signature("llvm.call.preallocated.setup", Type::Token, false, true)
        .unwrap();
    module
        .add_argument(setup_fn, Type::Integer(32), None)
        .unwrap();
    let arg_fn = module
        .add_function_signature("llvm.call.preallocated.arg", ptr.clone(), false, true)
        .unwrap();
    module.add_argument(arg_fn, Type::Token, None).unwrap();
    module
        .add_argument(arg_fn, Type::Integer(32), None)
        .unwrap();
    let zero = module
        .add_constant_value(Type::Integer(32), Constant::Integer(0.into()))
        .unwrap();
    let one = module
        .add_constant_value(Type::Integer(32), Constant::Integer(1.into()))
        .unwrap();
    let setup = module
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
    let token = module.instruction(setup).unwrap().result.unwrap();
    let group = module.attribute_group_reference(0);
    let mut properties = CallProperties::new(ptr.clone(), vec![Type::Token, Type::Integer(32)]);
    properties.attribute_groups.push(group);
    let argument = module
        .append_instruction(block, Opcode::Call, Some((ptr, None)), 3)
        .unwrap();
    module.set_call_properties(argument, properties).unwrap();
    let slots = module.instruction(argument).unwrap().operands().to_vec();
    module
        .set_operands(&[
            (slots[0], module.function(arg_fn).unwrap().value),
            (slots[1], token),
            (slots[2], zero),
        ])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.define_attribute_group(0, vec![Attribute::Flag(AttributeKind::NoInline)]),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .define_attribute_group(
            0,
            vec![Attribute::Type {
                kind: AttributeKind::Preallocated,
                ty: Type::Integer(32),
            }],
        )
        .unwrap();
    let index = module.instruction(argument).unwrap().operands()[2];
    module.clear_operand(index).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(index, one),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_operand(index, zero).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn cloning_argument_materialization_and_whole_blocks_preserves_setup_identity() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let p = instruction(&module, "p");
    let consumer = call_named(&module, "take");
    let clone = module
        .clone_instruction_before(p, consumer, Some("extra".into()), &[])
        .unwrap();
    let token = named(&module, "setup");
    assert_eq!(
        module
            .operand(module.instruction(clone).unwrap().operands()[1])
            .unwrap()
            .value,
        Some(token)
    );
    let block = module.instruction(p).unwrap().parent;
    let function = module.block(block).unwrap().parent;
    let copied = module
        .clone_block_to_end(block, function, Some("copy".into()), &[])
        .unwrap();
    assert_ne!(
        copied
            .values
            .iter()
            .find(|(old, _)| *old == token)
            .unwrap()
            .1,
        token
    );
    stable(&module);
}
