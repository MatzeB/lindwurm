use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn native() -> (Module, FunctionId) {
    let mut module = Module::new();
    let f = module.add_function("native");
    let b = module.append_block(f, None).unwrap();
    module
        .append_instruction_with_operands(b, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    (module, f)
}

#[test]
fn native_profiles_preserve_explicit_data_and_effective_queries_follow_llvm() {
    let (mut module, f) = native();
    let max = module
        .add_integer_constant(Type::Integer(64), u64::MAX)
        .unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let profile = FunctionEntryProfile {
        count: max,
        synthetic: false,
        import_guids: vec![max, one, one],
    };
    let node = module.add_function_entry_profile(&profile).unwrap();
    assert_eq!(
        module.entry_count_profile(node).unwrap(),
        Some(profile.clone())
    );
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    assert_eq!(
        module.function_entry_profile(f).unwrap(),
        Some(profile.clone())
    );
    assert_eq!(module.function_entry_count(f, false).unwrap(), None);
    assert_eq!(module.function_entry_count(f, true).unwrap(), None);
    assert_eq!(module.function_import_guids(f).unwrap(), vec![1, u64::MAX]);
    let before = format!("{module:?}");
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    let synthetic = FunctionEntryProfile {
        synthetic: true,
        ..profile
    };
    module
        .set_function_entry_profile(f, Some(&synthetic))
        .unwrap();
    assert_eq!(module.function_entry_profile(f).unwrap(), Some(synthetic));
    assert_eq!(module.function_entry_count(f, false).unwrap(), None);
    assert_eq!(
        module.function_entry_count(f, true).unwrap(),
        Some(u64::MAX)
    );
    assert!(module.function_import_guids(f).unwrap().is_empty());
    stable(&module);
}

#[test]
fn shared_profiles_and_repeated_other_attachments_survive_selected_function_edits() {
    let mut module = llvm_parse::parse_module("define void @f(i32 %x) !type !1 !prof !0 !type !1 {\n %sum = add i32 %x, %x\n ret void\n uselistorder i32 %x, {1, 0}\n}\ndefine void @g() !prof !0 { ret void }\n!0 = !{!\"function_entry_count\", i64 100, i64 7, i64 3, i64 7}\n!1 = !{i64 0, !\"type\"}\n").unwrap();
    let f = function(&module, "f");
    let g = function(&module, "g");
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let old = module.function_entry_profile(f).unwrap().unwrap();
    let attachments = module.function(f).unwrap().metadata().to_vec();
    let node = attachments[1].node;
    let data = module.metadata_node(node).unwrap().clone();
    let before = format!("{module:?}");
    assert_eq!(module.function_entry_count(f, false).unwrap(), Some(100));
    assert_eq!(module.function_import_guids(f).unwrap(), vec![3, 7]);
    module.set_function_entry_profile(f, Some(&old)).unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let new = FunctionEntryProfile {
        count: zero,
        ..old.clone()
    };
    module.set_function_entry_profile(f, Some(&new)).unwrap();
    assert_eq!(module.function_entry_count(f, false).unwrap(), Some(0));
    assert_eq!(module.function_entry_profile(g).unwrap(), Some(old));
    assert_eq!(module.metadata_node(node).unwrap(), &data);
    let updated = module.function(f).unwrap().metadata();
    assert_eq!(updated.len(), 3);
    assert_eq!(updated[0], attachments[0]);
    assert_eq!(updated[2], attachments[2]);
    assert_ne!(updated[1].node, node);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    module.set_function_entry_profile(f, None).unwrap();
    assert_eq!(
        module.function(f).unwrap().metadata(),
        &[attachments[0].clone(), attachments[2].clone()]
    );
    stable(&module);
}

#[test]
fn effective_counts_and_guids_do_not_narrow_wider_native_integers() {
    let (mut module, f) = native();
    let small = module.add_integer_constant(Type::Integer(129), 7).unwrap();
    let high = num_bigint::BigInt::from(1u8) << 100u32;
    let wide = module
        .add_integer_constant(Type::Integer(129), IntegerValue::from_bigint(&high))
        .unwrap();
    let profile = FunctionEntryProfile {
        count: small,
        synthetic: false,
        import_guids: vec![wide],
    };
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    assert_eq!(module.function_entry_profile(f).unwrap(), Some(profile));
    assert_eq!(module.function_entry_count(f, false).unwrap(), Some(7));
    assert_eq!(
        module.function_import_guids(f),
        Err(IrError::InvalidFunctionProfile)
    );
    let mut profile = FunctionEntryProfile {
        count: wide,
        synthetic: false,
        import_guids: vec![],
    };
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    assert_eq!(
        module.function_entry_count(f, true),
        Err(IrError::InvalidFunctionProfile)
    );
    profile.synthetic = true;
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    assert_eq!(module.function_entry_count(f, false).unwrap(), None);
    assert_eq!(
        module.function_entry_count(f, true),
        Err(IrError::InvalidFunctionProfile)
    );
    assert_eq!(module.function_entry_profile(f).unwrap(), Some(profile));
    stable(&module);
}

#[test]
fn forward_nodes_and_inputs_can_be_completed_without_source_reconstruction() {
    let (mut module, f) = native();
    let node = module.reserve_inline_metadata(false);
    module
        .set_function_metadata(
            f,
            vec![MetadataAttachment {
                kind: llparse::llvm_ir::metadata_kinds::MD_PROF,
                node,
            }],
        )
        .unwrap();
    assert_eq!(module.function_entry_profile(f), Err(IrError::BrokenLink));
    let operand = module.add_metadata_value_operand(node, 1).unwrap();
    module
        .set_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![
                    MetadataValue::String(b"synthetic_function_entry_count".to_vec().into()),
                    MetadataValue::TypedValue {
                        ty: TypeRef::I64,
                        operand,
                    },
                ],
            },
        )
        .unwrap();
    assert_eq!(module.function_entry_profile(f), Err(IrError::BrokenLink));
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    module.set_operand(operand, zero).unwrap();
    assert_eq!(module.function_entry_count(f, false).unwrap(), None);
    assert_eq!(module.function_entry_count(f, true).unwrap(), Some(0));
    stable(&module);
}

#[test]
fn invalid_raw_profiles_are_readonly_errors_and_can_be_replaced_or_removed() {
    for fields in [
        "",
        "null, i64 1",
        "!\"function_entry_count\"",
        "!\"function_entry_count\", i64 undef",
        "!\"function_entry_count\", i64 poison",
        "!\"function_entry_count\", float 1.0",
        "!\"function_entry_count\", i64 1, null",
        "!\"function_entry_count\", i64 1, i64 poison",
    ] {
        let mut module = llvm_parse::parse_module_unverified(format!(
            "define void @f() !prof !0 {{ ret void }}\n!0 = !{{{fields}}}\n"
        ))
        .unwrap();
        let f = function(&module, "f");
        let before = format!("{module:?}");
        assert_eq!(
            module.function_entry_profile(f),
            Err(IrError::InvalidFunctionProfile)
        );
        assert_eq!(format!("{module:?}"), before);
        let count = module.add_integer_constant(Type::Integer(64), 42).unwrap();
        module
            .set_function_entry_profile(
                f,
                Some(&FunctionEntryProfile {
                    count,
                    synthetic: false,
                    import_guids: vec![],
                }),
            )
            .unwrap();
        assert_eq!(module.function_entry_count(f, false).unwrap(), Some(42));
        module.set_function_entry_profile(f, None).unwrap();
        stable(&module);
    }
}

#[test]
fn duplicate_profiles_and_declaration_profiles_can_be_repaired_atomically() {
    let mut module = llvm_parse::parse_module_unverified("declare !prof !0 void @decl()\ndefine void @f() !type !1 !prof !0 !type !1 !prof !0 { ret void }\n!0 = !{!\"function_entry_count\", i64 100}\n!1 = !{i64 0, !\"type\"}\n").unwrap();
    let f = function(&module, "f");
    let decl = function(&module, "decl");
    assert_eq!(
        module.function_entry_profile(f),
        Err(IrError::InvalidFunctionProfile)
    );
    assert_eq!(
        module.function_entry_profile(decl),
        Err(IrError::InvalidFunctionProfile)
    );
    let count = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let profile = FunctionEntryProfile {
        count,
        synthetic: false,
        import_guids: vec![],
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_entry_profile(decl, Some(&profile)),
        Err(IrError::InvalidFunctionProfile)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_function_entry_profile(decl, None).unwrap();
    module
        .set_function_entry_profile(f, Some(&profile))
        .unwrap();
    let attachments = module.function(f).unwrap().metadata();
    assert_eq!(attachments.len(), 3);
    assert_eq!(module.metadata_kinds.name(attachments[0].kind), b"type");
    assert_eq!(module.metadata_kinds.name(attachments[1].kind), b"prof");
    assert_eq!(module.metadata_kinds.name(attachments[2].kind), b"type");
    stable(&module);
}

#[test]
fn invalid_and_foreign_values_fail_without_allocations_or_hint_changes() {
    let (mut module, f) = native();
    let good = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let poison = module
        .add_constant_value(Type::Integer(64), Constant::Poison)
        .unwrap();
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(64), 1).unwrap();
    let before = format!("{module:?}");
    for profile in [
        FunctionEntryProfile {
            count: poison,
            synthetic: false,
            import_guids: vec![],
        },
        FunctionEntryProfile {
            count: good,
            synthetic: false,
            import_guids: vec![poison],
        },
        FunctionEntryProfile {
            count: good,
            synthetic: true,
            import_guids: vec![good, foreign],
        },
    ] {
        assert!(module.add_function_entry_profile(&profile).is_err());
        assert_eq!(format!("{module:?}"), before);
        assert!(
            module
                .set_function_entry_profile(f, Some(&profile))
                .is_err()
        );
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(module.function_entry_profile(f).unwrap(), None);
    module.set_function_entry_profile(f, None).unwrap();
    assert_eq!(format!("{module:?}"), before);
}
