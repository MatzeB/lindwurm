use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn typed_views_cover_all_behaviors_and_metadata_value_categories() {
    let module = llvm_parse::parse_module("!llvm.module.flags = !{!0, !1, !2, !3, !4, !5, !6, !7}\n!0 = !{i32 1, !\"error\", null}\n!1 = !{i32 2, !\"warning\", !\"\\FF\\00\"}\n!2 = !{i32 3, !\"require\", !8}\n!3 = !{i32 4, !\"override\", i32 -7}\n!4 = !{i32 5, !\"append\", !9}\n!5 = !{i32 6, !\"append.unique\", !9}\n!6 = !{i32 7, !\"max\", i128 -1}\n!7 = !{i32 8, !\"min\", i32 0}\n!8 = !{!\"override\", i32 -7}\n!9 = !{!\"entry\"}\n").unwrap();
    let before = format!("{module:?}");
    let flags = module.module_flags().unwrap();
    assert_eq!(
        flags.iter().map(|flag| flag.behavior).collect::<Vec<_>>(),
        ModuleFlagBehavior::ALL
    );
    assert_eq!(flags[0].value, ModuleFlagValue::Null);
    assert_eq!(flags[1].value, ModuleFlagValue::String(vec![0xff, 0]));
    assert_eq!(flags[4].value, flags[5].value);
    for behavior in ModuleFlagBehavior::ALL {
        assert_eq!(
            ModuleFlagBehavior::from_code(u64::from(behavior.code())),
            Some(*behavior)
        );
    }
    for code in [0, 9, u64::MAX] {
        assert_eq!(ModuleFlagBehavior::from_code(code), None);
    }
    assert_eq!(module.module_flag(b"missing"), Ok(None));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn native_construction_and_rewrites_preserve_flag_node_and_retained_slots() {
    let mut module = Module::new();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(64), 2).unwrap();
    let flag = module
        .add_module_flag(
            ModuleFlagBehavior::Error,
            b"SemanticInterposition".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let root = module.named_metadata_id("llvm.module.flags").unwrap();
    let slots = module
        .owner_operands(OperandOwner::Metadata(flag))
        .unwrap()
        .collect::<Vec<_>>();
    assert_eq!(slots.len(), 2);
    assert_eq!(module.semantic_interposition(), Ok(true));
    let items = module.items().to_vec();
    module
        .rewrite_module_flag(
            flag,
            ModuleFlagBehavior::Warning,
            b"SemanticInterposition".to_vec(),
            ModuleFlagValue::Value(two),
        )
        .unwrap();
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(flag))
            .unwrap()
            .collect::<Vec<_>>(),
        slots
    );
    assert_eq!(module.named_metadata(root).unwrap().operands, [flag]);
    assert_eq!(module.items(), items);
    assert_eq!(module.semantic_interposition(), Ok(true));
    stable(&module);
    module
        .rewrite_module_flag(
            flag,
            ModuleFlagBehavior::Override,
            vec![0xff, 0],
            ModuleFlagValue::String(b"bytes".to_vec()),
        )
        .unwrap();
    assert!(module.operand(slots[1]).is_err());
    assert_eq!(module.semantic_interposition(), Ok(false));
    assert_eq!(module.module_flag(&[0xff, 0]).unwrap().unwrap().node, flag);
    stable(&module);
    module
        .rewrite_module_flag(
            flag,
            ModuleFlagBehavior::Max,
            b"integer".to_vec(),
            ModuleFlagValue::Value(two),
        )
        .unwrap();
    let new_slots = module
        .owner_operands(OperandOwner::Metadata(flag))
        .unwrap()
        .collect::<Vec<_>>();
    assert_eq!(new_slots[0], slots[0]);
    assert_ne!(new_slots[1], slots[1]);
    assert_eq!(module.value(two).unwrap().uses(), [new_slots[1]]);
    stable(&module);
}

#[test]
fn native_values_and_forward_requirement_nodes_need_no_source_fragments() {
    let mut module = Module::new();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let target = module
        .add_module_flag(
            ModuleFlagBehavior::Error,
            b"target".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let pair = module.reserve_inline_metadata(false);
    let requirement = module
        .add_module_flag(
            ModuleFlagBehavior::Require,
            b"require".to_vec(),
            ModuleFlagValue::Node(pair),
        )
        .unwrap();
    assert_eq!(module.module_flags().unwrap().len(), 2);
    assert_eq!(
        module.module_flag_requirement(requirement),
        Err(IrError::BrokenLink)
    );
    assert!(module.verify().is_err());
    let slot = module.add_metadata_value_operand(pair, 1).unwrap();
    module
        .rewrite_metadata_data(
            pair,
            false,
            MetadataNodeData::Tuple {
                operands: vec![
                    MetadataValue::String(b"target".to_vec()),
                    MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand: slot,
                    },
                ],
            },
            &[(slot, one)],
        )
        .unwrap();
    module
        .add_module_flag(
            ModuleFlagBehavior::Require,
            b"require".to_vec(),
            ModuleFlagValue::Node(pair),
        )
        .unwrap();
    assert_eq!(module.module_flag(b"target").unwrap().unwrap().node, target);
    assert_eq!(
        module.module_flag(b"require").unwrap().unwrap().node,
        requirement
    );
    assert_eq!(
        module
            .module_flag_requirement(requirement)
            .unwrap()
            .unwrap(),
        ModuleFlagRequirement {
            node: pair,
            key: b"target".to_vec(),
            value: ModuleFlagValue::Value(one)
        }
    );
    assert_eq!(module.module_flag_requirement(target), Ok(None));
    stable(&module);
}

#[test]
fn requirement_helpers_construct_and_edit_pairs_without_tuple_position_logic() {
    let mut module = Module::new();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let req = module
        .add_module_flag_requirement(
            b"require".to_vec(),
            b"target".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let target = module
        .add_module_flag(
            ModuleFlagBehavior::Override,
            b"target".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let pair = module.module_flag_requirement(req).unwrap().unwrap();
    let slots = module
        .owner_operands(OperandOwner::Metadata(pair.node))
        .unwrap()
        .collect::<Vec<_>>();
    stable(&module);
    let before = format!("{module:?}");
    module
        .rewrite_module_flag_requirement(req, b"target".to_vec(), ModuleFlagValue::Value(one))
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    module
        .rewrite_module_flag_requirement(req, b"target".to_vec(), ModuleFlagValue::Value(two))
        .unwrap();
    module
        .rewrite_module_flag(
            target,
            ModuleFlagBehavior::Override,
            b"target".to_vec(),
            ModuleFlagValue::Value(two),
        )
        .unwrap();
    assert_eq!(
        module.module_flag_requirement(req).unwrap().unwrap().node,
        pair.node
    );
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(pair.node))
            .unwrap()
            .collect::<Vec<_>>(),
        slots
    );
    assert_eq!(
        module.module_flag_requirement(req).unwrap().unwrap().value,
        ModuleFlagValue::Value(two)
    );
    stable(&module);
    let before = format!("{module:?}");
    assert_eq!(
        module.rewrite_module_flag_requirement(target, b"target".to_vec(), ModuleFlagValue::Null),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn generic_metadata_edits_are_rechecked_and_repeated_requirement_nodes_cannot_become_duplicate_definitions()
 {
    let mut module = Module::new();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let target = module
        .add_module_flag(
            ModuleFlagBehavior::Error,
            b"target".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let req = module
        .add_module_flag_requirement(
            b"require".to_vec(),
            b"target".to_vec(),
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    let root = module.named_metadata_id("llvm.module.flags").unwrap();
    module
        .set_named_metadata_operands(root, vec![target, req, req])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.rewrite_module_flag(
            req,
            ModuleFlagBehavior::Error,
            b"duplicate".to_vec(),
            ModuleFlagValue::Null
        ),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(format!("{module:?}"), before);
    let behavior = module
        .owner_operands(OperandOwner::Metadata(target))
        .unwrap()
        .next()
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_operand(behavior, zero).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidModuleFlag));
    module.set_operand(behavior, one).unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_shapes_domains_and_foreign_inputs_fail_before_allocating_or_discarding_hints() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, %x\n ret i32 %sum\n uselistorder i32 %x, { 1, 0 }\n}\n!llvm.module.flags = !{!0}\n!0 = !{i32 1, !\"existing\", i32 1}\n").unwrap();
    let flag = module.module_flags().unwrap()[0].clone();
    let ModuleFlagValue::Value(one) = flag.value else {
        panic!()
    };
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 2).unwrap();
    let local = module
        .function(module.functions().next().unwrap().0)
        .unwrap()
        .arguments()[0];
    let before = format!("{module:?}");
    assert!(stable(&module).contains("uselistorder"));
    for (behavior, key, value, error) in [
        (
            ModuleFlagBehavior::Error,
            b"existing".to_vec(),
            ModuleFlagValue::Value(one),
            IrError::InvalidModuleFlag,
        ),
        (
            ModuleFlagBehavior::Append,
            b"append".to_vec(),
            ModuleFlagValue::Value(one),
            IrError::InvalidModuleFlag,
        ),
        (
            ModuleFlagBehavior::Require,
            b"require".to_vec(),
            ModuleFlagValue::String(vec![]),
            IrError::InvalidModuleFlag,
        ),
        (
            ModuleFlagBehavior::Error,
            b"foreign".to_vec(),
            ModuleFlagValue::Value(foreign),
            IrError::ForeignHandle,
        ),
        (
            ModuleFlagBehavior::Error,
            b"local".to_vec(),
            ModuleFlagValue::Value(local),
            IrError::CrossFunction,
        ),
    ] {
        assert_eq!(module.add_module_flag(behavior, key, value), Err(error));
        assert_eq!(format!("{module:?}"), before);
    }
    module
        .rewrite_module_flag(
            flag.node,
            flag.behavior,
            flag.key,
            ModuleFlagValue::Value(one),
        )
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.rewrite_module_flag(
            flag.node,
            ModuleFlagBehavior::Min,
            b"negative".to_vec(),
            ModuleFlagValue::String(vec![])
        ),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(stable(&module).contains("uselistorder"));
}

#[test]
fn behavior_codes_use_unsigned_widths_and_minimum_values_use_signed_nonnegativity() {
    for (behavior, code) in [
        ("i1 true", ModuleFlagBehavior::Error),
        ("i4 -8", ModuleFlagBehavior::Min),
        ("i128 7", ModuleFlagBehavior::Max),
    ] {
        let module = llvm_parse::parse_module(format!(
            "!llvm.module.flags = !{{!0}}\n!0 = !{{{behavior}, !\"key\", i32 0}}\n"
        ))
        .unwrap();
        assert_eq!(module.module_flags().unwrap()[0].behavior, code);
        stable(&module);
    }
    for payload in ["i32 -1", "i1 true"] {
        let source =
            format!("!llvm.module.flags = !{{!0}}\n!0 = !{{i32 8, !\"min\", {payload}}}\n");
        assert_eq!(
            llvm_parse::parse_module_unverified(&source)
                .unwrap()
                .verify(),
            Err(IrError::InvalidModuleFlag)
        );
    }
    for source in [
        "!llvm.module.flags = !{!0}\n!0 = !{i32 0, !\"key\", i32 1}\n",
        "!llvm.module.flags = !{!0}\n!0 = !{i32 9, !\"key\", i32 1}\n",
        "!llvm.module.flags = !{!0}\n!0 = !{i32 1, !\"key\"}\n",
        "!llvm.module.flags = !{!0, !1}\n!0 = !{i32 1, !\"key\", i32 1}\n!1 = !{i32 2, !\"key\", i32 2}\n",
        "!llvm.module.flags = !{!0}\n!0 = !{i32 7, !\"max\", !\"string\"}\n",
        "!llvm.module.flags = !{!0}\n!0 = !{i32 1, !\"SemanticInterposition\", !\"string\"}\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
}
