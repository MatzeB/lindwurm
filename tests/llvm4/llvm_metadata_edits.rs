use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    FunctionId, InstructionData, InstructionId, IrError, MetadataAttachment, MetadataNodeData,
    MetadataValue, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

const LOCAL: &str = include_str!("../fixtures/metadata_edits.ll");
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn first(module: &Module, name: &str) -> InstructionId {
    let function = module.function(function(module, name)).unwrap();
    module.block(function.blocks()[0]).unwrap().instructions()[0]
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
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
fn replacement_removal_and_noops_preserve_order_nodes_and_instruction_identity() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let id = first(&module, "scale");
    let f = function(&module, "scale");
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let original = module.instruction(id).unwrap().metadata().to_vec();
    let result = module.instruction(id).unwrap().result;
    let data = module.instruction(id).unwrap().data().clone();
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let old_node = module.metadata_node(original[0].node).unwrap().clone();
    let before = stable(&module);
    module
        .set_instruction_metadata(id, original.clone())
        .unwrap();
    let md_missing = module.metadata_kinds.register("missing");
    module
        .set_instruction_metadata_attachment(id, md_missing, None)
        .unwrap();
    module
        .set_instruction_metadata_attachment(id, original[2].kind, Some(original[2].node))
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
    module
        .set_instruction_metadata_attachment(id, original[2].kind, Some(original[1].node))
        .unwrap();
    assert_eq!(
        module.instruction(id).unwrap().metadata()[2].node,
        original[1].node
    );
    assert_eq!(
        module
            .instruction(id)
            .unwrap()
            .metadata()
            .iter()
            .map(|entry| &entry.kind)
            .collect::<Vec<_>>(),
        original.iter().map(|entry| &entry.kind).collect::<Vec<_>>()
    );
    module
        .set_instruction_metadata_attachment(id, original[0].kind, None)
        .unwrap();
    assert_eq!(module.metadata_node(original[0].node).unwrap(), &old_node);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    module.set_instruction_metadata(id, vec![]).unwrap();
    assert!(module.instruction(id).unwrap().metadata().is_empty());
    let md_new = module.metadata_kinds.register("new");
    module
        .attach_instruction_metadata(id, md_new, original[1].node)
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().result, result);
    assert_eq!(module.instruction(id).unwrap().data(), data);
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn failed_lists_leave_all_attachments_hints_and_links_unchanged() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let id = first(&module, "scale");
    let hint = module
        .function(function(&module, "scale"))
        .unwrap()
        .use_list_orders()[0];
    let original = module.instruction(id).unwrap().metadata().to_vec();
    let before = stable(&module);
    assert_eq!(
        module.set_instruction_metadata(id, vec![original[0].clone(), original[0].clone()]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_instruction_metadata_attachment(id, u32::MAX, None),
        Err(IrError::InvalidMetadata)
    );
    let other =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let foreign_id = first(&other, "scale");
    let foreign = other.instruction(foreign_id).unwrap().metadata()[0].node;
    let md_foreign = module.metadata_kinds.register("foreign");
    assert_eq!(
        module.set_instruction_metadata(
            id,
            vec![
                original[0].clone(),
                MetadataAttachment {
                    kind: md_foreign,
                    node: foreign
                }
            ]
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_instruction_metadata(foreign_id, vec![]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.attach_instruction_metadata(id, original[0].kind, original[0].node),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(module.instruction(id).unwrap().metadata(), original);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
}

#[test]
fn detached_provisional_local_nodes_keep_scope_and_fail_final_verification() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let id = first(&module, "f");
    let other = first(&module, "g");
    let node = module.instruction(id).unwrap().metadata()[0].node;
    let x = module.function(function(&module, "f")).unwrap().arguments()[0];
    let uses = module.value_uses(x).unwrap();
    module.set_instruction_metadata(id, vec![]).unwrap();
    assert_eq!(module.value_uses(x).unwrap(), uses); // stored node operands persist
    assert!(module.metadata_node(node).unwrap().data.is_some());
    staged_roundtrip(&module);
    let md_bad = module.metadata_kinds.register("bad");
    assert_eq!(
        module.set_instruction_metadata(other, vec![MetadataAttachment { kind: md_bad, node }]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.add_named_metadata("bad".into(), vec![node]),
        Err(IrError::CrossFunction)
    );
    let md_custom = module.metadata_kinds.register("custom");
    module
        .set_instruction_metadata_attachment(id, md_custom, Some(node))
        .unwrap();
    staged_roundtrip(&module);
}

#[test]
fn numbered_metadata_definitions_cannot_publish_local_values_even_with_a_local_attachment() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let id = first(&module, "f");
    let x = module.function(function(&module, "f")).unwrap().arguments()[0];
    let node = module.metadata_reference(8);
    let operand = module.add_metadata_value_operand(node, 0).unwrap();
    module
        .define_metadata(
            8,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue {
                    ty: TypeRef::I32,
                    operand,
                }],
            },
        )
        .unwrap();
    let md_numbered = module.metadata_kinds.register("numbered");
    module
        .set_instruction_metadata(
            id,
            vec![MetadataAttachment {
                kind: md_numbered,
                node,
            }],
        )
        .unwrap();
    assert_eq!(module.set_operand(operand, x), Err(IrError::CrossFunction));
    assert_eq!(module.operand(operand).unwrap().value, None);
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_operand(operand, zero).unwrap();
    staged_roundtrip(&module);
}

#[test]
fn explicit_clone_attachments_support_remapped_or_omitted_cross_function_metadata() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let source = first(&module, "f");
    let anchor = first(&module, "g");
    let f = function(&module, "f");
    let g = function(&module, "g");
    let x = module.function(f).unwrap().arguments()[0];
    let y = module.function(g).unwrap().arguments()[0];
    let original = module.instruction(source).unwrap().metadata().to_vec();
    let remapped = module.instruction(anchor).unwrap().metadata().to_vec();
    let before = staged_roundtrip(&module);
    assert_eq!(
        module.clone_instruction_before(source, anchor, None, &[(x, y)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.clone_instruction_before_with_metadata(
            source,
            anchor,
            None,
            &[(x, y)],
            vec![remapped[0].clone(), remapped[0].clone()]
        ),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(staged_roundtrip(&module), before);
    let copy = module
        .clone_instruction_before_with_metadata(
            source,
            anchor,
            Some("copy".into()),
            &[(x, y)],
            remapped.clone(),
        )
        .unwrap();
    assert_eq!(module.instruction(copy).unwrap().metadata(), remapped);
    let plain = module
        .clone_instruction_before_with_metadata(source, anchor, None, &[(x, y)], vec![])
        .unwrap();
    assert!(module.instruction(plain).unwrap().metadata().is_empty());
    let block = module.append_block(g, Some("dead".into())).unwrap();
    let tail = module
        .clone_instruction_to_end_with_metadata(source, block, None, &[(x, y)], remapped)
        .unwrap();
    let value = module.instruction(tail).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(
            block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[value],
        )
        .unwrap();
    assert_eq!(module.instruction(source).unwrap().metadata(), original);
    staged_roundtrip(&module);
}

#[test]
fn forward_attachment_nodes_can_be_defined_after_the_list_is_installed() {
    let mut module = llvm_parse::parse_module_unverified(LOCAL).unwrap();
    let id = first(&module, "f");
    let node = module.metadata_reference(500);
    let md_future = module.metadata_kinds.register("future");
    module
        .set_instruction_metadata_attachment(id, md_future, Some(node))
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module
        .define_metadata(500, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    staged_roundtrip(&module);
}
