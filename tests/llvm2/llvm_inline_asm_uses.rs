use llparse::llvm_ir::{
    CallProperties, CastProperties, Constant, FunctionId, InlineAsmProperties, InstructionData,
    IrError, MemoryProperties, MetadataNodeData, MetadataValue, Module, Opcode, OperandBundle,
    Type, UseListTarget, ValueId,
};
use llparse::{llvm_parse, llvm_print};

fn assembly(module: &mut Module) -> ValueId {
    let id = module
        .add_inline_asm(
            Type::Function {
                result: Box::new(Type::Void),
                parameters: vec![],
                variadic: false,
            },
            0,
            InlineAsmProperties::default(),
        )
        .unwrap();
    module.inline_asm(id).unwrap().value
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    output
}
fn state(module: &Module) -> String {
    // Compare names by their value IDs; hash-map iteration order can change
    // when a rejected named result is inserted and then removed.
    let values: Vec<_> = module
        .values()
        .map(|(id, value)| {
            (
                id,
                value.ty.clone(),
                value.kind,
                value.constant.clone(),
                value.uses().to_vec(),
                module.value_name(id).unwrap().cloned(),
            )
        })
        .collect();
    let operands: Vec<_> = module
        .operands()
        .map(|(id, operand)| (id, *operand))
        .collect();
    let blocks: Vec<_> = module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .map(|&id| {
            let block = module.block(id).unwrap();
            (id, block.instructions().to_vec(), block.items().to_vec())
        })
        .collect();
    format!("{:?}", (module.items(), values, operands, blocks))
}

fn function(module: &Module) -> FunctionId {
    module.functions().find(|(_, f)| !f.declaration).unwrap().0
}

#[test]
fn native_construction_cannot_return_the_address_of_inline_assembly() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Pointer { address_space: 0 })
        .unwrap();
    let entry = module.append_block(f, Some("entry".into())).unwrap();
    let asm = assembly(&mut module);
    let before = format!("{module:?}");
    let result = module.append_instruction_with_operands(
        entry,
        Opcode::Ret,
        None,
        InstructionData::Plain,
        &[asm],
    );
    assert_eq!(result, Err(IrError::InvalidInlineAsmUse));
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn pointer_data_roles_reject_assembly_and_related_edits_roll_back() {
    let source = "define ptr @f(ptr %p, ptr %q, i1 %c) {\nentry:\n call void %p()\n %v = load ptr, ptr %p\n store ptr %q, ptr %p\n %n = ptrtoint ptr %p to i64\n %s = select i1 %c, ptr %p, ptr %q\n ret ptr %v\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module);
    let args = module.function(f).unwrap().arguments().to_vec();
    let block = module.function(f).unwrap().blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let asm = assembly(&mut module);
    let hint = module
        .reserve_use_list_order(Some(f), vec![4, 3, 2, 1, 0])
        .unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(args[0]))
        .unwrap();
    let mut slots = Vec::new();
    for &id in &instructions {
        let instruction = module.instruction(id).unwrap();
        if !instruction.opcode.is_call_like() {
            slots.extend(instruction.operands().iter().copied().filter(|&slot| {
                let value = module.operand(slot).unwrap().value.unwrap();
                module.value(value).unwrap().ty == (Type::Pointer { address_space: 0 })
            }));
        }
    }
    let before = format!("{module:?}");
    for &slot in &slots {
        assert_eq!(
            module.set_operand(slot, asm),
            Err(IrError::InvalidInlineAsmUse)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(
        module.set_operands(&[(slots[0], args[1]), (*slots.last().unwrap(), asm)]),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    // One selected use is the valid callee role, while the other uses are data.
    assert_eq!(
        module.replace_all_uses(args[0], asm),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let callee = module.instruction(instructions[0]).unwrap().operands()[0];
    module.set_operand(callee, asm).unwrap();
    assert!(stable(&module).contains("call void asm"));
}

#[test]
fn complete_constructors_reject_loads_arguments_and_bundles_before_exposing_state() {
    let mut module = Module::new();
    let ptr = Type::Pointer { address_space: 0 };
    let f = module.add_function_with_type("f", Type::Void).unwrap();
    let block = module.append_block(f, Some("entry".into())).unwrap();
    let sink = module
        .add_function_signature("sink", Type::Void, false, true)
        .unwrap();
    module.add_argument(sink, ptr.clone(), None).unwrap();
    let sink_value = module.function(sink).unwrap().value;
    let asm = assembly(&mut module);
    let before = state(&module);
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Load,
            Some((ptr.clone(), Some("bad".into()))),
            InstructionData::Memory(MemoryProperties::default()),
            &[asm]
        ),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(state(&module), before);
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(Type::Void, vec![ptr.clone()]))),
            &[sink_value, asm]
        ),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(state(&module), before);
    let mut properties = CallProperties::new(Type::Void, vec![]);
    properties.operand_bundles.push(OperandBundle {
        tag: b"deopt".to_vec(),
        input_types: vec![ptr],
    });
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(properties)),
            &[asm, asm]
        ),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(state(&module), before);
    module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(Type::Void, vec![]))),
            &[asm],
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn call_signature_edits_and_instruction_rewrites_check_operand_roles() {
    let mut module = llvm_parse::parse_module("declare void @sink(ptr)\ndefine i64 @f(ptr %p) {\nentry:\n call void @sink(ptr %p)\n %n = ptrtoint ptr %p to i64\n ret i64 %n\n}\n").unwrap();
    let f = function(&module);
    let p = module.function(f).unwrap().arguments()[0];
    let block = module.function(f).unwrap().blocks()[0];
    let instructions = module.block(block).unwrap().instructions().to_vec();
    let call = instructions[0];
    let cast = instructions[1];
    let properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let callee = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let callee = module.operand(callee).unwrap().value.unwrap();
    let asm = assembly(&mut module);
    let before = format!("{module:?}");
    assert_eq!(
        module.set_call_properties_and_operands(call, properties.clone(), &[callee, asm]),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut expanded = properties;
    expanded.operand_bundles.push(OperandBundle {
        tag: b"extra".to_vec(),
        input_types: vec![Type::Pointer { address_space: 0 }],
    });
    assert_eq!(
        module.set_call_properties_and_operands(call, expanded, &[callee, p, asm]),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.rewrite_instruction(
            cast,
            Opcode::PtrToInt,
            InstructionData::Cast(CastProperties::default()),
            &[asm]
        ),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn metadata_cannot_wrap_or_publish_inline_assembly_addresses() {
    let mut module = Module::new();
    let asm = assembly(&mut module);
    let before = format!("{module:?}");
    assert_eq!(
        module.add_value_as_metadata(asm),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let ptr = Type::Pointer { address_space: 0 };
    let null = module
        .add_constant_value(ptr.clone(), Constant::Null)
        .unwrap();
    let wrapper = module.add_value_as_metadata(null).unwrap();
    let wrapper_slot = match module.metadata_as_value(wrapper).unwrap().data() {
        llparse::llvm_ir::MetadataAsValueData::Value { operand, .. } => *operand,
        _ => unreachable!(),
    };
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    let data = MetadataNodeData::Tuple {
        operands: vec![MetadataValue::TypedValue {
            ty: ptr,
            operand: slot,
        }],
    };
    module
        .rewrite_metadata_data(node, false, data.clone(), &[(slot, null)])
        .unwrap();
    module
        .add_named_metadata("native".into(), vec![node])
        .unwrap();
    let before = format!("{module:?}");
    for slot in [wrapper_slot, slot] {
        assert_eq!(module.set_operand(slot, asm), Err(IrError::InvalidMetadata));
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(
        module.rewrite_metadata_data(node, false, data, &[(slot, asm)]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn all_call_forms_keep_inline_assembly_in_the_callee_role() {
    for source in [
        "define void @f() {\nentry:\n call void asm sideeffect \"\", \"\"()\n ret void\n}\n",
        "declare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n invoke void asm sideeffect unwind \"\", \"\"() to label %done unwind label %eh\ndone:\n ret void\neh:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n",
        include_str!("../fixtures/callbr_result_edges.ll"),
        "define ptr @f() {\nentry:\n %p = call ptr asm \"\", \"=r\"()\n %v = load ptr, ptr %p\n store ptr %v, ptr %p\n ret ptr %p\n}\n",
    ] {
        let module = llvm_parse::parse_module(source).unwrap();
        assert!(stable(&module).contains("asm"));
    }
}

#[test]
fn shared_assembly_does_not_emit_an_address_based_use_list_directive() {
    let mut module = Module::new();
    let f = module.add_function_with_type("f", Type::Void).unwrap();
    let block = module.append_block(f, Some("entry".into())).unwrap();
    let asm = assembly(&mut module);
    for _ in 0..2 {
        module
            .append_instruction_with_operands(
                block,
                Opcode::Call,
                None,
                InstructionData::Call(Some(CallProperties::new(Type::Void, vec![]))),
                &[asm],
            )
            .unwrap();
    }
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(asm))
        .unwrap();
    let before = format!("{module:?}");
    let output = stable(&module);
    assert!(!output.contains("uselistorder"));
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(format!("{module:?}"), before);
}
