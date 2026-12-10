use llparse::llvm_ir::{
    DebugField as F, DebugNodeKind as K, FunctionId, InstructionId, IrError, MetadataAsValueData,
    MetadataId, MetadataNodeData as D, MetadataValue as V, Module, OperandId, OperandOwner, Type,
};
use llparse::{llvm_parse, llvm_print};

const LOCAL: &str = include_str!("../fixtures/metadata_edits.ll");
fn tuple(operands: Vec<V>) -> D {
    D::Tuple { operands }
}
fn typed(ty: Type, operand: OperandId) -> V {
    V::TypedValue { ty, operand }
}
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn first(module: &Module, name: &str) -> InstructionId {
    module
        .block(module.function(function(module, name)).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0]
}
fn attached(module: &Module, name: &str) -> MetadataId {
    module.instruction(first(module, name)).unwrap().metadata()[0].node
}
fn data(module: &Module, id: MetadataId) -> D {
    module.metadata_node(id).unwrap().data.clone().unwrap()
}
fn slots(module: &Module, id: MetadataId) -> Vec<OperandId> {
    module
        .owner_operands(OperandOwner::Metadata(id))
        .unwrap()
        .collect()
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
fn subrange(ty: Type, operand: OperandId) -> D {
    D::Specialized {
        kind: K::Subrange,
        fields: vec![(Some(F::Count), typed(ty, operand))],
    }
}

// Provisional local tuples deliberately exercise construction/scope contracts.
// They are not complete LLVM MDNodes and must fail final verification.
fn staged_roundtrip(module: &Module) -> String {
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    let text = llvm_print::print_module_unverified(module).unwrap();
    let parsed = llvm_parse::parse_module_unverified(&text).unwrap();
    parsed.verify_links().unwrap();
    assert_eq!(llvm_print::print_module_unverified(&parsed).unwrap(), text);
    text
}

#[test]
fn numbered_replacement_reorders_retires_and_adds_sparse_slots_without_changing_identity() {
    let mut module = llvm_parse::parse_module("!0 = !{i32 1, !\"old\", i64 2}\n").unwrap();
    let node = module.metadata_reference(0);
    let old = slots(&module, node);
    let removed_value = module.operand(old[0]).unwrap().value.unwrap();
    let retained_value = module.operand(old[1]).unwrap().value.unwrap();
    let retained_uses = module.value(retained_value).unwrap().uses().to_vec();
    let new_slot = module.add_metadata_value_operand(node, 999).unwrap();
    let nine = module.add_integer_constant(Type::Integer(64), 9).unwrap();
    let items = module.items().to_vec();
    module
        .rewrite_metadata_data(
            node,
            true,
            tuple(vec![
                V::String(b"new".to_vec()),
                typed(Type::Integer(64), old[1]),
                typed(Type::Integer(64), new_slot),
            ]),
            &[(new_slot, nine)],
        )
        .unwrap();
    assert_eq!(module.metadata_reference(0), node);
    assert_eq!(module.items(), items);
    assert!(module.metadata_node(node).unwrap().distinct);
    assert_eq!(module.operand(old[0]), Err(IrError::InvalidHandle));
    assert!(
        !module
            .value(removed_value)
            .unwrap()
            .uses()
            .contains(&old[0])
    );
    assert_eq!(module.operand(old[1]).unwrap().index, 1);
    assert_eq!(module.value(retained_value).unwrap().uses(), retained_uses);
    assert_eq!(module.operand(new_slot).unwrap().index, 2);
    assert_eq!(module.operand(new_slot).unwrap().value, Some(nine));
    assert_eq!(slots(&module, node), [old[1], new_slot]);
    assert_eq!(data(&module, node).values().count(), 3);
    assert_eq!(data(&module, node).values().rev().count(), 3);
    assert!(stable(&module).contains("distinct !{!\"new\", i64 2, i64 9}"));
    module.replace_all_uses(retained_value, nine).unwrap();
    assert_eq!(module.operand(old[1]).unwrap().value, Some(nine));
    module
        .set_metadata_data(node, false, tuple(vec![V::String(b"done".to_vec())]))
        .unwrap();
    assert_eq!(module.operand(old[1]), Err(IrError::InvalidHandle));
    assert_eq!(module.operand(new_slot), Err(IrError::InvalidHandle));
    assert!(module.value(nine).unwrap().uses().is_empty());
    stable(&module);
}

#[test]
fn specialized_types_and_value_links_can_change_together_and_keep_operand_ids() {
    let mut module = Module::new();
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    let old = module.add_integer_constant(Type::Integer(64), 7).unwrap();
    let new = module.add_integer_constant(Type::Integer(32), 8).unwrap();
    module
        .rewrite_metadata_data(
            node,
            false,
            subrange(Type::Integer(64), slot),
            &[(slot, old)],
        )
        .unwrap();
    module
        .add_named_metadata("test".into(), vec![node])
        .unwrap();
    let before = stable(&module);
    let old_data = data(&module, node);
    assert_eq!(
        module.set_metadata_data(node, false, subrange(Type::Integer(32), slot)),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(data(&module, node), old_data);
    assert_eq!(stable(&module), before);
    module
        .rewrite_metadata_data(
            node,
            false,
            subrange(Type::Integer(32), slot),
            &[(slot, new)],
        )
        .unwrap();
    assert_eq!(module.operand(slot).unwrap().value, Some(new));
    assert!(!module.value(old).unwrap().uses().contains(&slot));
    assert!(module.value(new).unwrap().uses().contains(&slot));
    assert!(stable(&module).contains("!DISubrange(count: i32 8)"));
}

#[test]
fn noops_and_failed_rewrites_preserve_payloads_use_order_sparse_indices_and_hints() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let node = module.metadata_reference(2);
    let original = data(&module, node);
    let old_slots = slots(&module, node);
    let values: Vec<_> = old_slots
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let uses: Vec<_> = values
        .iter()
        .map(|&value| module.value(value).unwrap().uses().to_vec())
        .collect();
    let hint = module
        .function(function(&module, "scale"))
        .unwrap()
        .use_list_orders()[0];
    let before = stable(&module);
    module
        .set_metadata_data(node, false, original.clone())
        .unwrap();
    module
        .rewrite_metadata_data(
            node,
            false,
            original.clone(),
            &[(old_slots[0], values[0]), (old_slots[0], values[0])],
        )
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    let wrong = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let moved = tuple(vec![
        typed(Type::Integer(32), old_slots[1]),
        V::String(b"moved".to_vec()),
        typed(Type::Integer(32), old_slots[0]),
    ]);
    assert_eq!(
        module.rewrite_metadata_data(node, true, moved, &[(old_slots[1], wrong)]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.rewrite_metadata_data(
            node,
            false,
            original.clone(),
            &[(old_slots[0], values[0]), (old_slots[0], values[1])]
        ),
        Err(IrError::ConflictingOperandAssignment)
    );
    for (index, &slot) in old_slots.iter().enumerate() {
        assert_eq!(module.operand(slot).unwrap().index, index * 2);
        assert_eq!(module.operand(slot).unwrap().value, Some(values[index]));
        assert_eq!(module.value(values[index]).unwrap().uses(), uses[index]);
    }
    assert_eq!(data(&module, node), original);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
    module
        .set_metadata_data(
            node,
            false,
            tuple(vec![
                typed(Type::Integer(32), old_slots[0]),
                V::String(b"changed".to_vec()),
                typed(Type::Integer(32), old_slots[1]),
            ]),
        )
        .unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}

#[test]
fn rejected_new_slots_restore_their_staged_state_and_can_be_retried() {
    let mut module = llvm_parse::parse_module("!0 = !{!\"old\"}\n").unwrap();
    let node = module.metadata_reference(0);
    let original = data(&module, node);
    let slot = module.add_metadata_value_operand(node, 123).unwrap();
    let wrong = module.add_integer_constant(Type::Integer(64), 9).unwrap();
    let right = module.add_integer_constant(Type::Integer(32), 9).unwrap();
    let wrong_uses = module.value(wrong).unwrap().uses().to_vec();
    let proposed = tuple(vec![typed(Type::Integer(32), slot)]);
    assert_eq!(
        module.rewrite_metadata_data(node, false, proposed.clone(), &[(slot, wrong)]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(data(&module, node), original);
    assert_eq!(module.operand(slot).unwrap().index, 123);
    assert_eq!(module.operand(slot).unwrap().value, None);
    assert_eq!(module.value(wrong).unwrap().uses(), wrong_uses);
    module
        .rewrite_metadata_data(node, false, proposed, &[(slot, right)])
        .unwrap();
    assert_eq!(module.operand(slot).unwrap().index, 0);
    stable(&module);
}

#[test]
fn graph_publication_checks_descendants_and_shared_ancestors_not_just_changed_inputs() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let f_node = attached(&module, "f");
    let g_node = attached(&module, "g");
    let f_slot = slots(&module, f_node)[0];
    let x = module.operand(f_slot).unwrap().value.unwrap();
    let uses = module.value(x).unwrap().uses().to_vec();
    let before = staged_roundtrip(&module);
    assert_eq!(
        module.set_metadata_data(f_node, false, tuple(vec![V::Node(g_node)])),
        Err(IrError::CrossFunction)
    );
    assert_eq!(module.value(x).unwrap().uses(), uses);
    assert_eq!(module.operand(f_slot).unwrap().value, Some(x));
    assert_eq!(staged_roundtrip(&module), before);
    let bridge = module.add_inline_metadata(false, tuple(vec![])).unwrap();
    for name in ["f", "g"] {
        let instruction = first(&module, name);
        module
            .set_instruction_metadata_attachment(instruction, "shared".into(), Some(bridge))
            .unwrap();
    }
    let before = staged_roundtrip(&module);
    assert_eq!(
        module.set_metadata_data(bridge, false, tuple(vec![V::Node(f_node)])),
        Err(IrError::CrossFunction)
    );
    assert_eq!(staged_roundtrip(&module), before);
    let instruction = first(&module, "g");
    module
        .set_instruction_metadata_attachment(instruction, "shared".into(), None)
        .unwrap();
    module
        .set_metadata_data(bridge, false, tuple(vec![V::Node(f_node)]))
        .unwrap();
    staged_roundtrip(&module);
}

#[test]
fn cyclic_module_roots_and_scoped_wrappers_cannot_publish_local_descendants() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let local = attached(&module, "f");
    let a = module.add_inline_metadata(true, tuple(vec![])).unwrap();
    let b = module
        .add_inline_metadata(true, tuple(vec![V::Node(a)]))
        .unwrap();
    module
        .set_metadata_data(a, true, tuple(vec![V::Node(b)]))
        .unwrap();
    module.add_named_metadata("cycle".into(), vec![a]).unwrap();
    let before = staged_roundtrip(&module);
    assert_eq!(
        module.set_metadata_data(b, true, tuple(vec![V::Node(a), V::Node(local)])),
        Err(IrError::CrossFunction)
    );
    assert_eq!(staged_roundtrip(&module), before);
    let root = module.metadata_reference(0);
    module.define_metadata(0, false, tuple(vec![])).unwrap();
    assert_eq!(
        module.set_metadata_data(root, false, tuple(vec![V::Node(local)])),
        Err(IrError::CrossFunction)
    );
    let wrapper_node = module.add_inline_metadata(false, tuple(vec![])).unwrap();
    let g = function(&module, "g");
    module
        .add_metadata_as_value(Some(g), MetadataAsValueData::Node(wrapper_node))
        .unwrap();
    assert_eq!(
        module.set_metadata_data(wrapper_node, false, tuple(vec![V::Node(local)])),
        Err(IrError::CrossFunction)
    );
    staged_roundtrip(&module);
}

#[test]
fn duplicate_foreign_and_unrelated_inputs_fail_before_link_changes() {
    let mut module = llvm_parse::parse_module("!0 = !{i32 1}\n!1 = !{i32 2}\n").unwrap();
    let node = module.metadata_reference(0);
    let other = module.metadata_reference(1);
    let slot = slots(&module, node)[0];
    let other_slot = slots(&module, other)[0];
    let value = module.operand(slot).unwrap().value.unwrap();
    let original = data(&module, node);
    let mut foreign = Module::new();
    let foreign_node = foreign.add_inline_metadata(false, tuple(vec![])).unwrap();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 2).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            tuple(vec![
                typed(Type::Integer(32), slot),
                typed(Type::Integer(32), slot)
            ])
        ),
        Err(IrError::ConflictingOperandAssignment)
    );
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            tuple(vec![typed(Type::Integer(32), other_slot)])
        ),
        Err(IrError::BrokenLink)
    );
    assert_eq!(
        module.set_metadata_data(node, false, tuple(vec![V::Node(foreign_node)])),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.rewrite_metadata_data(node, false, original.clone(), &[(slot, foreign_value)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.rewrite_metadata_data(node, false, original.clone(), &[(other_slot, value)]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(data(&module, node), original);
    assert_eq!(stable(&module), before);
}

#[test]
fn specialized_schema_distinctness_and_foreign_type_failures_preserve_installed_nodes() {
    let mut module =
        llvm_parse::parse_module("!0 = !DIFile(filename: \"old\", directory: \"\")\n").unwrap();
    let node = module.metadata_reference(0);
    let original = module.metadata_node(node).unwrap().clone();
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            D::Specialized {
                kind: K::File,
                fields: vec![]
            }
        ),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            D::Specialized {
                kind: K::AssignId,
                fields: vec![]
            }
        ),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(module.metadata_node(node).unwrap(), &original);
    let mut foreign = Module::new();
    let foreign_type = foreign.declare_struct("T").unwrap();
    let slot = module.add_metadata_value_operand(node, 42).unwrap();
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            tuple(vec![typed(Type::Identified(foreign_type), slot)])
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.metadata_node(node).unwrap(), &original);
    assert_eq!(module.operand(slot).unwrap().index, 42);
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module
        .rewrite_metadata_data(
            node,
            false,
            tuple(vec![typed(Type::Integer(32), slot)]),
            &[(slot, zero)],
        )
        .unwrap();
    stable(&module);
}

#[test]
fn forward_nodes_and_unfilled_inputs_remain_staged_but_numbered_shells_need_definition() {
    let mut module = Module::new();
    let shell = module.metadata_reference(4);
    assert_eq!(
        module.set_metadata_data(shell, false, tuple(vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert!(module.metadata_node(shell).unwrap().data.is_none());
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 9).unwrap();
    module
        .set_metadata_data(
            node,
            false,
            tuple(vec![V::Node(shell), typed(Type::Integer(32), slot)]),
        )
        .unwrap();
    assert_eq!(module.operand(slot).unwrap().index, 1);
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module
        .define_metadata(4, true, tuple(vec![V::Node(shell)]))
        .unwrap();
    let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    module.set_operand(slot, seven).unwrap();
    module
        .add_named_metadata("root".into(), vec![node])
        .unwrap();
    stable(&module);
}

#[test]
fn unrelated_forward_ifunc_metadata_does_not_block_local_payload_edits() {
    let source = format!(
        "{LOCAL}@indirect = ifunc void (), ptr @resolver\ndefine ptr @resolver() {{\nentry:\n ret ptr null\n}}\n"
    );
    let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
    let symbol = module.indirect_symbols().next().unwrap().0;
    let future = module.metadata_reference(99);
    module
        .attach_indirect_symbol_metadata(symbol, "future".into(), future)
        .unwrap();
    let node = attached(&module, "f");
    let slot = slots(&module, node)[0];
    module
        .set_metadata_data(
            node,
            false,
            tuple(vec![
                V::String(b"edited".to_vec()),
                typed(Type::Integer(32), slot),
            ]),
        )
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module.define_metadata(99, false, tuple(vec![])).unwrap();
    staged_roundtrip(&module);
}

#[test]
fn shared_anonymous_identity_is_numbered_without_mutating_module_handles_or_items() {
    let mut module = llvm_parse::parse_module("!0 = !{}\n").unwrap();
    let shared = module
        .add_inline_metadata(true, tuple(vec![V::String(b"shared".to_vec())]))
        .unwrap();
    module
        .add_named_metadata("shared".into(), vec![shared, shared])
        .unwrap();
    let items = module.items().to_vec();
    let count = module.metadata_nodes().count();
    let printed = stable(&module);
    assert!(printed.contains("!shared = !{!1, !1}"));
    assert!(printed.contains("!1 = distinct !{!\"shared\"}"));
    assert_eq!(module.metadata_node(shared).unwrap().number, None);
    assert_eq!(module.items(), items);
    assert_eq!(module.metadata_nodes().count(), count);
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    let roots = &reparsed
        .named_metadata(reparsed.named_metadata_id("shared").unwrap())
        .unwrap()
        .operands;
    assert_eq!(roots[0], roots[1]);
}

#[test]
fn local_cycles_have_a_print_scope_error_and_unpublished_cycles_are_not_emitted() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let local = attached(&module, "f");
    let slot = slots(&module, local)[0];
    let x = module.operand(slot).unwrap().value.unwrap();
    assert_eq!(
        module.value_function(x).unwrap(),
        Some(function(&module, "f"))
    );
    let unpublished = module.reserve_inline_metadata(false);
    let input = module.add_metadata_value_operand(unpublished, 0).unwrap();
    module
        .rewrite_metadata_data(
            unpublished,
            false,
            tuple(vec![
                typed(Type::Integer(32), input),
                V::Node(unpublished),
                V::String(b"unpublished".to_vec()),
            ]),
            &[(input, x)],
        )
        .unwrap();
    assert!(!staged_roundtrip(&module).contains("unpublished"));
    module
        .set_metadata_data(
            local,
            false,
            tuple(vec![typed(Type::Integer(32), slot), V::Node(local)]),
        )
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    assert_eq!(
        llvm_print::print_module_unverified(&module),
        Err(IrError::CrossFunction)
    );
}

#[test]
fn filling_a_reserved_node_checks_existing_wrapper_publication_and_rolls_back() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let local = attached(&module, "f");
    let reserved = module.reserve_inline_metadata(false);
    module
        .add_metadata_as_value(None, MetadataAsValueData::Node(reserved))
        .unwrap();
    assert_eq!(
        module.set_metadata_data(reserved, false, tuple(vec![V::Node(local)])),
        Err(IrError::CrossFunction)
    );
    assert!(module.metadata_node(reserved).unwrap().data.is_none());
    module
        .set_metadata_data(reserved, false, tuple(vec![]))
        .unwrap();
    staged_roundtrip(&module);
}

#[test]
fn named_debug_field_edits_use_the_kind_schema_and_preserve_identity() {
    let mut module =
        llvm_parse::parse_module("!0 = !DIFile(filename: \"old\", directory: \"dir\")\n").unwrap();
    let node = module.metadata_reference(0);
    module
        .set_debug_metadata_field(node, F::Filename, Some(V::FieldString(b"new\xff".to_vec())))
        .unwrap();
    assert_eq!(
        data(&module, node).debug_field(F::Filename),
        Some(&V::FieldString(b"new\xff".to_vec()))
    );
    module
        .set_debug_metadata_field(node, F::Source, Some(V::FieldString(b"source".to_vec())))
        .unwrap();
    module
        .set_debug_metadata_field(node, F::Source, None)
        .unwrap();
    assert_eq!(data(&module, node).debug_field(F::Source), None);
    let before = stable(&module);
    for (field, value) in [
        (F::Filename, None),
        (F::Filename, Some(V::Integer(1.into()))),
        (F::Count, None),
    ] {
        assert_eq!(
            module.set_debug_metadata_field(node, field, value),
            Err(IrError::InvalidMetadata)
        );
        assert_eq!(stable(&module), before);
    }
    let items = module.items().to_vec();
    module
        .set_debug_metadata_field(node, F::Source, None)
        .unwrap();
    assert_eq!(module.metadata_reference(0), node);
    assert_eq!(module.items(), items);
    assert_eq!(stable(&module), before);
}
