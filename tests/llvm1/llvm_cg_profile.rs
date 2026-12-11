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

fn setup() -> (Module, FunctionId, ValueId, ValueId) {
    let mut module = Module::new();
    let f = module
        .add_function_signature("f", Type::Void, false, true)
        .unwrap();
    let g = module
        .add_function_signature("g", Type::Void, false, true)
        .unwrap();
    let value = module.function(g).unwrap().value;
    let count = module.add_integer_constant(Type::Integer(128), -1).unwrap();
    (module, f, value, count)
}

#[test]
fn native_edges_retain_wide_counts_duplicates_and_reciprocal_uses() {
    let (mut module, f, g, count) = setup();
    let f = module.function(f).unwrap().value;
    assert_eq!(module.call_graph_profile(), Ok(vec![]));
    let first = module
        .add_call_graph_profile_entry(Some(f), Some(g), count)
        .unwrap();
    let flag = module.module_flag(b"CG Profile").unwrap().unwrap();
    assert_eq!(flag.behavior, ModuleFlagBehavior::AppendUnique);
    let second = module
        .add_call_graph_profile_entry(Some(f), Some(g), count)
        .unwrap();
    let third = module
        .add_call_graph_profile_entry(None, None, count)
        .unwrap();
    let entries = module.call_graph_profile().unwrap();
    assert_eq!(
        entries,
        vec![
            CallGraphProfileEntry {
                node: first,
                from: Some(f),
                to: Some(g),
                count
            },
            CallGraphProfileEntry {
                node: second,
                from: Some(f),
                to: Some(g),
                count
            },
            CallGraphProfileEntry {
                node: third,
                from: None,
                to: None,
                count
            },
        ]
    );
    assert_eq!(module.module_flag(b"CG Profile").unwrap().unwrap(), flag);
    assert_eq!(module.value(f).unwrap().uses().len(), 2);
    assert_eq!(module.value(count).unwrap().uses().len(), 3);
    let before = format!("{module:?}");
    assert_eq!(module.call_graph_profile().unwrap(), entries);
    assert_eq!(format!("{module:?}"), before);
    assert!(stable(&module).contains("i128 -1"));
}

#[test]
fn rewrites_keep_identity_and_slots_and_retire_null_endpoint_slots() {
    let (mut module, f, g, count) = setup();
    let f = module.function(f).unwrap().value;
    let entry = module
        .add_call_graph_profile_entry(Some(f), Some(g), count)
        .unwrap();
    let slots: Vec<_> = module
        .owner_operands(OperandOwner::Metadata(entry))
        .unwrap()
        .collect();
    let before = format!("{module:?}");
    module
        .rewrite_call_graph_profile_entry(entry, Some(f), Some(g), count)
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    let small = module.add_integer_constant(Type::Integer(1), 1).unwrap();
    module
        .rewrite_call_graph_profile_entry(entry, Some(g), Some(f), small)
        .unwrap();
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(entry))
            .unwrap()
            .collect::<Vec<_>>(),
        slots
    );
    assert_eq!(module.operand(slots[2]).unwrap().value, Some(small));
    module
        .rewrite_call_graph_profile_entry(entry, None, Some(f), small)
        .unwrap();
    assert!(module.operand(slots[0]).is_err());
    module
        .rewrite_call_graph_profile_entry(entry, Some(g), Some(f), small)
        .unwrap();
    let new_slots: Vec<_> = module
        .owner_operands(OperandOwner::Metadata(entry))
        .unwrap()
        .collect();
    assert_ne!(new_slots[0], slots[0]);
    assert_eq!(&new_slots[1..], &slots[1..]);
    assert!(module.value(count).unwrap().uses().is_empty());
    stable(&module);
}

#[test]
fn source_cast_endpoints_shared_rows_and_existing_flag_behavior_survive_edits() {
    let mut module = llvm_parse::parse_module("declare void @f()\ndeclare void @g()\n!llvm.module.flags = !{!0}\n!0 = !{i32 5, !\"CG Profile\", !1}\n!1 = !{!2, !2}\n!2 = !{ptr addrspace(1) addrspacecast (ptr @f to ptr addrspace(1)), ptr @g, i32 undef}\n").unwrap();
    let entries = module.call_graph_profile().unwrap();
    assert_eq!(entries.len(), 2);
    assert_eq!(entries[0], entries[1]);
    let source = entries[0].from.unwrap();
    assert!(matches!(
        module.value(source).unwrap().kind,
        ValueKind::Constant
    ));
    assert!(matches!(
        module
            .value(module.strip_pointer_casts(source).unwrap())
            .unwrap()
            .kind,
        ValueKind::Function(_)
    ));
    module
        .rewrite_call_graph_profile_entry(entries[0].node, None, entries[0].to, entries[0].count)
        .unwrap();
    assert!(
        module
            .call_graph_profile()
            .unwrap()
            .iter()
            .all(|e| e.from.is_none())
    );
    module
        .add_call_graph_profile_entry(None, None, entries[0].count)
        .unwrap();
    assert_eq!(module.call_graph_profile().unwrap().len(), 3);
    assert_eq!(
        module.module_flag(b"CG Profile").unwrap().unwrap().behavior,
        ModuleFlagBehavior::Append
    );
    stable(&module);
}

#[test]
fn malformed_source_schema_and_generic_edits_are_rejected() {
    for payload in ["!{!\"bad\"}", "!{!2}", "!{!2, !2}"] {
        for row in [
            "!{}",
            "!{ptr @f, ptr @f}",
            "!{ptr @f, ptr @f, null}",
            "!{!\"bad\", ptr @f, i64 1}",
            "!{ptr null, ptr @f, i64 1}",
            "!{ptr @f, ptr @f, float 1.0}",
            "!{ptr @global, ptr @f, i64 1}",
        ] {
            let source = format!(
                "@global = global i32 0\ndeclare void @f()\n!llvm.module.flags = !{{!0}}\n!0 = !{{i32 5, !\"CG Profile\", !1}}\n!1 = {payload}\n!2 = {row}\n"
            );
            assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
        }
    }
    let (mut module, f, g, count) = setup();
    let value = module.function(f).unwrap().value;
    let entry = module
        .add_call_graph_profile_entry(Some(value), Some(g), count)
        .unwrap();
    module
        .set_metadata_data(entry, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    assert_eq!(module.call_graph_profile(), Err(IrError::InvalidModuleFlag));
    assert_eq!(module.verify(), Err(IrError::InvalidModuleFlag));
    let before = format!("{module:?}");
    assert_eq!(
        module.add_call_graph_profile_entry(None, None, count),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[cfg(debug_assertions)]
#[test]
fn construction_and_edits_reject_wrong_roles_and_foreign_values_atomically() {
    let (mut module, f, g, count) = setup();
    let from = module.function(f).unwrap().value;
    let entry = module
        .add_call_graph_profile_entry(Some(from), Some(g), count)
        .unwrap();
    let global = module
        .add_global_declaration("data", Type::Integer(32), false)
        .unwrap();
    let global = module.global(global).unwrap().value;
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 1).unwrap();
    for (from, to, count) in [
        (Some(global), Some(g), count),
        (None, Some(global), count),
        (Some(from), None, g),
        (Some(from), None, foreign),
        (Some(foreign), None, count),
    ] {
        let before = format!("{module:?}");
        assert!(
            module
                .add_call_graph_profile_entry(from, to, count)
                .is_err()
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(
            module
                .rewrite_call_graph_profile_entry(entry, from, to, count)
                .is_err()
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let before = format!("{module:?}");
    let unpublished = module.reserve_inline_metadata(false);
    let staged_before = format!("{module:?}");
    assert_eq!(
        module.rewrite_call_graph_profile_entry(unpublished, None, None, count),
        Err(IrError::InvalidModuleFlag)
    );
    assert_eq!(format!("{module:?}"), staged_before);
    assert_ne!(format!("{module:?}"), before);
    module
        .set_metadata_data(
            unpublished,
            false,
            MetadataNodeData::Tuple { operands: vec![] },
        )
        .unwrap();
    stable(&module);
}

#[test]
fn forward_profile_shells_and_repair_before_function_deletion_remain_supported() {
    let (mut module, f, g, count) = setup();
    let list = module.reserve_inline_metadata(false);
    module
        .add_module_flag(
            ModuleFlagBehavior::Append,
            b"CG Profile".to_vec(),
            ModuleFlagValue::Node(list),
        )
        .unwrap();
    assert_eq!(module.call_graph_profile(), Err(IrError::BrokenLink));
    module
        .set_metadata_data(list, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let from = module.function(f).unwrap().value;
    let entry = module
        .add_call_graph_profile_entry(Some(from), Some(g), count)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.erase_function_declaration(f), Err(IrError::LiveUses));
    assert_eq!(format!("{module:?}"), before);
    module
        .rewrite_call_graph_profile_entry(entry, None, Some(g), count)
        .unwrap();
    module.erase_function_declaration(f).unwrap();
    assert_eq!(
        module.call_graph_profile().unwrap(),
        vec![CallGraphProfileEntry {
            node: entry,
            from: None,
            to: Some(g),
            count
        }]
    );
    stable(&module);
}
