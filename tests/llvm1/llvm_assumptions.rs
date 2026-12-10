use llparse::{llvm_ir::*, llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/assumption_facts.ll");
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn call(module: &Module) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .find(|&i| module.instruction(i).unwrap().opcode == Opcode::Call)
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
fn typed_views_preserve_all_fact_families_repeated_order_and_wide_values() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let before = format!("{module:?}");
    let facts = module.assume_facts(id).unwrap().unwrap();
    assert_eq!(facts.len(), 13);
    assert!(matches!(
        facts[0],
        AssumeFact::Alignment {
            offset: Some(_),
            ..
        }
    ));
    assert!(matches!(facts[1], AssumeFact::SeparateStorage { .. }));
    assert!(matches!(
        facts[2],
        AssumeFact::Attribute {
            kind: AttributeKind::NonNull,
            subject: Some(_),
            argument: None
        }
    ));
    let AssumeFact::Attribute {
        kind: AttributeKind::Dereferenceable,
        argument: Some(wide),
        ..
    } = facts[3]
    else {
        panic!()
    };
    assert_eq!(module.value(wide).unwrap().ty, Type::Integer(128));
    let IntegerConstantFold::Value(integer) = module.fold_integer_constant(wide).unwrap() else {
        panic!()
    };
    assert_eq!(integer.to_bigint().to_string(), "1208925819614629174706176");
    assert!(matches!(
        facts[5],
        AssumeFact::Attribute {
            kind: AttributeKind::Cold,
            subject: None,
            argument: None
        }
    ));
    assert!(matches!(
        facts[6],
        AssumeFact::Attribute {
            kind: AttributeKind::Memory,
            argument: Some(_),
            ..
        }
    ));
    assert!(matches!(
        facts[7],
        AssumeFact::Attribute {
            kind: AttributeKind::Captures,
            argument: Some(_),
            ..
        }
    ));
    assert!(matches!(
        facts[10],
        AssumeFact::StringAttribute {
            kind: AssumeStringAttribute::NoNansFPMath,
            ..
        }
    ));
    assert!(matches!(facts[11], AssumeFact::Ignore(_)));
    assert!(matches!(
        facts[12],
        AssumeFact::Alignment { offset: None, .. }
    ));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn fact_edits_reuse_call_identity_and_slots_keep_attributes_and_noops_keep_hints() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    let p = args[0];
    let q = args[1];
    let alignment = args[2];
    let uses = module.value(p).unwrap().uses().len();
    let hint = module
        .reserve_use_list_order(Some(f), (0..uses).rev().map(|index| index as u32).collect())
        .unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(p))
        .unwrap();
    let facts = module.assume_facts(id).unwrap().unwrap();
    let before = format!("{module:?}");
    module.set_assume_facts(id, &facts).unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let old = module.instruction(id).unwrap();
    let callee = old.operands()[0];
    let condition = old.operands()[1];
    let first = old.bundle_inputs(0).unwrap()[0];
    let metadata = old.metadata().to_vec();
    let properties = old.call_properties().unwrap().clone();
    let new = vec![
        AssumeFact::SeparateStorage { left: q, right: p },
        AssumeFact::Alignment {
            pointer: p,
            alignment,
            offset: None,
        },
        AssumeFact::Attribute {
            kind: AttributeKind::NonNull,
            subject: Some(p),
            argument: None,
        },
    ];
    module.set_assume_facts(id, &new).unwrap();
    assert_eq!(module.assume_facts(id), Ok(Some(new)));
    let changed = module.instruction(id).unwrap();
    assert_eq!(changed.operands()[0], callee);
    assert_eq!(changed.operands()[1], condition);
    assert_eq!(changed.bundle_inputs(0).unwrap()[0], first);
    assert_eq!(changed.metadata(), metadata);
    let current = changed.call_properties().unwrap();
    assert_eq!(current.attributes, properties.attributes);
    assert_eq!(current.argument_attributes, properties.argument_attributes);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}

#[test]
fn invalid_fact_setters_and_operand_edits_are_atomic_and_respect_owner_scope() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    let p = args[0];
    let alignment = args[2];
    let four = module.add_integer_constant(Type::Integer(64), 4).unwrap();
    let undef = module
        .add_constant_value(Type::Integer(64), Constant::Undef)
        .unwrap();
    let folded = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [four, four],
        )
        .unwrap();
    let argument = module.instruction(id).unwrap().bundle_inputs(6).unwrap()[1];
    module.set_operand(argument, folded).unwrap();
    let constant_input = module
        .value(folded)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    let before = format!("{module:?}");
    for fact in [
        AssumeFact::SeparateStorage {
            left: p,
            right: alignment,
        },
        AssumeFact::Attribute {
            kind: AttributeKind::Cold,
            subject: Some(p),
            argument: None,
        },
        AssumeFact::Attribute {
            kind: AttributeKind::DereferenceableOrNull,
            subject: Some(p),
            argument: Some(alignment),
        },
        AssumeFact::Ignore(vec![p, p, p]),
    ] {
        assert_eq!(
            module.set_assume_facts(id, &[fact]),
            Err(IrError::InvalidAssumption)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let slot = module.instruction(id).unwrap().bundle_inputs(6).unwrap()[1];
    assert_eq!(
        module.set_operand(slot, alignment),
        Err(IrError::InvalidAssumption)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_operand(constant_input, undef),
        Err(IrError::InvalidAssumption)
    );
    assert_eq!(format!("{module:?}"), before);
    let other = module
        .add_function_signature("foreign_scope", Type::Void, false, true)
        .unwrap();
    let local = module
        .add_argument(other, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_assume_facts(
            id,
            &[AssumeFact::Attribute {
                kind: AttributeKind::NonNull,
                subject: Some(local),
                argument: None
            }]
        ),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn invalid_later_facts_are_not_hidden_by_ignore_or_string_attributes_and_can_be_repaired() {
    for prefix in ["\"ignore\"(), ", "\"no-nans-fp-math\"(), ", ""] {
        let source = format!(
            "declare void @llvm.assume(i1)\ndefine void @f() {{ call void @llvm.assume(i1 true) [{prefix}\"nonnull\"()]\n ret void }}\n"
        );
        let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
        let id = call(&module);
        assert_eq!(module.assume_facts(id), Err(IrError::InvalidAssumption));
        assert_eq!(module.verify(), Err(IrError::InvalidAssumption));
        assert!(llvm_parse::parse_module(&source).is_err());
        module
            .set_assume_facts(
                id,
                &[AssumeFact::Attribute {
                    kind: AttributeKind::Cold,
                    subject: None,
                    argument: None,
                }],
            )
            .unwrap();
        stable(&module);
    }
}

#[test]
fn native_declaration_and_construction_need_no_source_and_unused_bad_prototypes_follow_llvm() {
    let mut module = Module::new();
    let assume = module.declare_assume_intrinsic().unwrap();
    assert_eq!(module.declare_assume_intrinsic(), Ok(assume));
    let f = module.add_function("f");
    let p = module
        .add_argument(f, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    let yes = module.add_integer_constant(Type::Integer(1), 1).unwrap();
    let align = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let target = module.function(assume).unwrap().value;
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(
                Type::Void,
                vec![Type::Integer(1)],
            ))),
            &[target, yes],
        )
        .unwrap();
    module
        .set_assume_facts(
            id,
            &[AssumeFact::Alignment {
                pointer: p,
                alignment: align,
                offset: None,
            }],
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
    let mut bad = llvm_parse::parse_module("declare i32 @llvm.assume(i32)\n").unwrap();
    let before = format!("{bad:?}");
    assert_eq!(
        bad.declare_assume_intrinsic(),
        Err(IrError::InvalidAssumption)
    );
    assert_eq!(format!("{bad:?}"), before);
}

#[test]
fn callee_changes_and_names_validate_the_proposed_assumption_context() {
    let mut module=llvm_parse::parse_module("declare void @other(i1)\ndefine void @f() { call void @other(i1 true) [\"extension\"()]\n ret void }\n").unwrap();
    let id = call(&module);
    assert_eq!(module.assume_facts(id), Ok(None));
    let other = module.function(function(&module, "other")).unwrap().value;
    let assume = module.declare_assume_intrinsic().unwrap();
    let target = module.function(assume).unwrap().value;
    let slot = module
        .instruction(id)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, target),
        Err(IrError::InvalidAssumption)
    );
    assert_eq!(format!("{module:?}"), before);
    // Remove the existing assume symbol so a rename selects the exact name.
    module.erase_function_declaration(assume).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_name(other, Some("llvm.assume".into())),
        Err(IrError::InvalidAssumption)
    );
    assert_eq!(format!("{module:?}"), before);
    let properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let target = module.clear_operand(slot).unwrap().unwrap();
    module.set_call_properties(id, properties).unwrap();
    module.set_operand(slot, target).unwrap();
    stable(&module);
}

#[test]
fn dynamic_dereferenceability_and_all_builtin_string_facts_are_native_and_editable() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let args = module
        .function(function(&module, "f"))
        .unwrap()
        .arguments()
        .to_vec();
    let mut facts = vec![AssumeFact::Attribute {
        kind: AttributeKind::Dereferenceable,
        subject: Some(args[0]),
        argument: Some(args[2]),
    }];
    for &kind in AssumeStringAttribute::ALL {
        assert_eq!(AssumeStringAttribute::from_tag(kind.tag()), Some(kind));
        facts.push(AssumeFact::StringAttribute {
            kind,
            arguments: vec![args[0], args[2]],
        });
    }
    module.set_assume_facts(id, &facts).unwrap();
    assert_eq!(module.assume_facts(id).unwrap(), Some(facts));
    let subject = module.instruction(id).unwrap().bundle_inputs(0).unwrap()[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(subject, args[2]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}
