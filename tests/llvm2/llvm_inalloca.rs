use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/inalloca_provenance.ll");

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
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn verification_follows_casts_inbounds_offsets_and_returned_arguments() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    stable(&module);
    for body in [
        "%a = alloca i8\n call void @take(ptr %a)",
        "%a = alloca i8\n %p = getelementptr inbounds i8, ptr %a, i64 %i\n call void @take(ptr %p)",
        "%a = alloca i8\n %p = call ptr @id(ptr %a)\n call void @take(ptr %p)",
    ] {
        let source = format!(
            "declare void @take(ptr inalloca(i8))\ndeclare ptr @id(ptr returned)\ndefine void @f(i64 %i) {{ {body}\n ret void }}\n"
        );
        let unchecked = llvm_parse::parse_module_unverified(&source).unwrap();
        unchecked.verify_links().unwrap();
        assert_eq!(unchecked.verify(), Err(IrError::InvalidInAlloca));
        assert!(llvm_parse::parse_module(&source).is_err());
    }
}

#[test]
fn allocation_and_gep_property_edits_recheck_transitive_consumers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let frame = instruction(&module, "frame");
    let mut properties = module
        .instruction(frame)
        .unwrap()
        .alloca_properties()
        .unwrap()
        .clone();
    properties.inalloca = false;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_alloca_properties(frame, properties),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let barrier = instruction(&module, "barrier");
    let mut properties = module
        .instruction(barrier)
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    properties.inbounds = true;
    assert_eq!(
        module.set_gep_properties(barrier, properties.clone()),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut values: Vec<_> = module
        .instruction(barrier)
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    assert_eq!(
        module.set_gep_properties_and_operands(barrier, properties.clone(), &values),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    values[0] = named(&module, "frame");
    module
        .set_gep_properties_and_operands(barrier, properties, &values)
        .unwrap();
    stable(&module);
}

#[test]
fn pointer_operand_changes_and_rauw_restore_all_links_and_hints_on_failure() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let edge = instruction(&module, "edge");
    let slot = module.instruction(edge).unwrap().operands()[0];
    let ordinary = named(&module, "ordinary");
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, ordinary),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(named(&module, "frame"), ordinary),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let edge_properties = module
        .instruction(edge)
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    let operands: Vec<_> = module
        .instruction(edge)
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let mut changed = operands.clone();
    changed[0] = ordinary;
    assert_eq!(
        module.rewrite_instruction(
            edge,
            Opcode::GetElementPtr,
            InstructionData::GetElementPtr(Some(edge_properties)),
            &changed
        ),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn return_contract_and_callee_attribute_edits_use_proposed_properties() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let bridge = instruction(&module, "unknown_return");
    let mut properties = module
        .instruction(bridge)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.argument_attributes[0].push(Attribute::Flag(AttributeKind::Returned));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_call_properties(bridge, properties),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let ValueKind::Function(function) = module.value(named(&module, "unknown")).unwrap().kind
    else {
        panic!()
    };
    assert_eq!(
        module.set_argument_attributes(function, 0, vec![Attribute::Flag(AttributeKind::Returned)]),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let ValueKind::Function(function) = module.value(named(&module, "plain")).unwrap().kind else {
        panic!()
    };
    assert_eq!(
        module.set_argument_attributes(
            function,
            0,
            vec![Attribute::Type {
                kind: AttributeKind::InAlloca,
                ty: TypeRef::I8
            }]
        ),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    let last = *calls(&module).last().unwrap();
    let callee = module
        .instruction(last)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    assert_eq!(
        module.set_operand(callee, named(&module, "take")),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn zero_fixed_variadic_frames_are_checked_without_unsigned_indexing() {
    stable(&llvm_parse::parse_module(include_str!("../fixtures/inalloca_variadic.ll")).unwrap());
    for (marker, valid) in [("inalloca ", true), ("", false)] {
        let source = format!(
            "declare void @take(...)\ndefine void @f() {{ %a = alloca {marker}i8\n call void (...) @take(ptr inalloca(i8) %a)\n ret void }}\n"
        );
        let parsed = llvm_parse::parse_module(&source);
        assert_eq!(parsed.is_ok(), valid);
        if let Ok(module) = parsed {
            stable(&module);
        }
    }
    stable(&llvm_parse::parse_module("declare void @take(...)\ndefine void @f(ptr %p) { call void (...) @take(ptr inalloca(i8) %p)\n ret void }\n").unwrap());
    for (marker, valid) in [("inalloca ", true), ("", false)] {
        let source = format!(
            "declare void @take(ptr, ...)\ndefine void @f() {{ %prefix = alloca i8\n %frame = alloca {marker}i8\n call void (ptr, ...) @take(ptr %prefix, ptr inalloca(i8) %frame)\n ret void }}\n"
        );
        let parsed = llvm_parse::parse_module(&source);
        assert_eq!(parsed.is_ok(), valid);
        if let Ok(module) = parsed {
            stable(&module);
        }
    }
}

#[test]
fn native_creation_rejects_a_bad_frame_and_supports_staged_reconfiguration() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let ptr = TypeRef::PTR;
    let mut properties = AllocaProperties {
        allocated_type: TypeRef::I8,
        inalloca: false,
        swifterror: false,
        alignment: None,
        address_space: 0,
    };
    let allocation = module
        .append_instruction_with_operands(
            block,
            Opcode::Alloca,
            Some((ptr, None)),
            InstructionData::Alloca(Some(properties.clone())),
            &[],
        )
        .unwrap();
    let frame = module.instruction(allocation).unwrap().result.unwrap();
    let take = module
        .add_function_signature("take", Type::Void, false, true)
        .unwrap();
    module.add_argument(take, ptr, None).unwrap();
    module
        .set_argument_attributes(
            take,
            0,
            vec![Attribute::Type {
                kind: AttributeKind::InAlloca,
                ty: TypeRef::I8,
            }],
        )
        .unwrap();
    let target = module.function(take).unwrap().value;
    let call_properties = CallProperties::new(TypeRef::VOID, vec![ptr]);
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(call_properties.clone())),
            &[target, frame]
        ),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    properties.inalloca = true;
    module
        .set_alloca_properties(allocation, properties.clone())
        .unwrap();
    let call = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(call_properties)),
            &[target, frame],
        )
        .unwrap();
    let argument = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    module.clear_operand(argument).unwrap();
    properties.inalloca = false;
    module
        .set_alloca_properties(allocation, properties.clone())
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(argument, frame),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    properties.inalloca = true;
    module
        .set_alloca_properties(allocation, properties)
        .unwrap();
    module.set_operand(argument, frame).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn first_inalloca_after_parsing_rechecks_the_earlier_pointer_chain() {
    for indirect in [false, true] {
        let callee = if indirect { "%fn" } else { "@take" };
        let mut module = llvm_parse::parse_module(format!(
            "declare void @take(ptr)\ndefine void @f(ptr %fn) {{
             %a = alloca i8
             %p = getelementptr i8, ptr %a, i64 0
             call void {callee}(ptr %p)
             ret void
             }}"
        ))
        .unwrap();
        let gep = instruction(&module, "p");
        let mut properties = module
            .instruction(gep)
            .unwrap()
            .gep_properties()
            .unwrap()
            .clone();
        properties.inbounds = true;
        module.set_gep_properties(gep, properties.clone()).unwrap();
        properties.inbounds = false;
        module.set_gep_properties(gep, properties.clone()).unwrap();
        let marker = Attribute::Type {
            kind: AttributeKind::InAlloca,
            ty: TypeRef::I8,
        };
        if indirect {
            let call = calls(&module)[0];
            let mut data = module
                .instruction(call)
                .unwrap()
                .call_properties()
                .unwrap()
                .clone();
            data.argument_attributes[0].push(marker);
            module.set_call_properties(call, data).unwrap();
        } else {
            let ValueKind::Function(take) = module.value(named(&module, "take")).unwrap().kind
            else {
                panic!()
            };
            module
                .set_argument_attributes(take, 0, vec![marker])
                .unwrap();
        }
        properties.inbounds = true;
        assert_eq!(
            module.set_gep_properties(gep, properties),
            Err(IrError::InvalidInAlloca)
        );
        stable(&module);
    }
}

#[test]
fn a_first_proposed_marker_checks_existing_calls_before_publication() {
    let mut module = llvm_parse::parse_module(
        "declare void @take(ptr)\ndefine void @f() {
         %a = alloca i8
         %p = getelementptr inbounds i8, ptr %a, i64 0
         call void @take(ptr %p)
         ret void
         }",
    )
    .unwrap();
    let ValueKind::Function(take) = module.value(named(&module, "take")).unwrap().kind else {
        panic!()
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(take, 0, vec![Attribute::Flag(AttributeKind::InAlloca)]),
        Err(IrError::InvalidInAlloca)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn invalid_inalloca_precedes_a_later_return_type_error() {
    let bad = "declare void @consume(ptr inalloca(i8))
define i32 @bad() {
  %ptr = alloca i8
  %arg = getelementptr inbounds i8, ptr %ptr, i64 0
  call void @consume(ptr %arg)
  ret void
}";
    assert_eq!(
        llvm_parse::parse_module(bad).unwrap_err().to_string(),
        "line 1: InvalidInAlloca"
    );
}
