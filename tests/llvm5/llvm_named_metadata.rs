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

fn node(module: &mut Module, bytes: &[u8]) -> MetadataId {
    module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::String(bytes.to_vec().into())],
            },
        )
        .unwrap()
}

#[test]
fn named_roots_have_stable_owned_handles_across_rename_replace_erase_and_name_reuse() {
    let mut module = Module::new();
    let one = node(&mut module, b"one");
    let two = node(&mut module, b"two");
    let a = module.add_named_metadata("a".into(), vec![one]).unwrap();
    let b = module
        .add_named_metadata("b".into(), vec![one, one])
        .unwrap();
    let c = module.add_named_metadata("c".into(), vec![two]).unwrap();
    let original_items = module.items().to_vec();
    let count = module.metadata_nodes().count();
    let bytes: MetadataName = vec![0xff, b'.', b'b'].into();
    module.rename_named_metadata(b, bytes.clone()).unwrap();
    assert_eq!(module.named_metadata_id("b"), None);
    assert_eq!(module.named_metadata_id(bytes.clone()), Some(b));
    assert_eq!(module.named_metadata(b).unwrap().operands, [one, one]);
    module
        .set_named_metadata_operands(c, vec![two, one, two])
        .unwrap();
    assert_eq!(module.named_metadata(c).unwrap().operands, [two, one, two]);
    assert_eq!(module.items(), original_items);
    stable(&module);
    module.erase_named_metadata(b).unwrap();
    assert_eq!(module.named_metadata(b), Err(IrError::InvalidHandle));
    assert_eq!(module.named_metadata_id(bytes.clone()), None);
    assert_eq!(
        module
            .named_metadata_entries()
            .map(|(id, _)| id)
            .collect::<Vec<_>>(),
        [a, c]
    );
    let expected: Vec<_> = original_items
        .into_iter()
        .filter(|item| *item != ModuleItem::NamedMetadata(b))
        .collect();
    assert_eq!(module.items(), expected);
    assert_eq!(module.metadata_nodes().count(), count);
    assert!(module.metadata_node(one).is_ok());
    let fresh = module.add_named_metadata(bytes, vec![one]).unwrap();
    assert_ne!(fresh, b);
    assert_eq!(
        module
            .named_metadata_entries()
            .map(|(id, _)| id)
            .collect::<Vec<_>>(),
        [a, c, fresh]
    );
    assert_eq!(module.erase_named_metadata(b), Err(IrError::InvalidHandle));
    module.set_named_metadata_operands(c, vec![]).unwrap();
    assert!(stable(&module).contains("!c = !{}"));
}

#[cfg(debug_assertions)]
#[test]
fn rejected_edits_and_noops_preserve_nodes_items_and_active_hints() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, %x\n ret i32 %sum\n uselistorder i32 %x, { 1, 0 }\n}\n!root = !{!0}\n!other = !{!1}\n!0 = !{!\"root\"}\n!1 = !{!\"other\"}\n").unwrap();
    let root = module.named_metadata_id("root").unwrap();
    let operands = module.named_metadata(root).unwrap().operands.clone();
    let mut other = Module::new();
    let foreign_node = node(&mut other, b"foreign");
    let foreign = other
        .add_named_metadata("root".into(), vec![foreign_node])
        .unwrap();
    let before = format!("{module:?}");
    let text = stable(&module);
    assert!(text.contains("uselistorder"));
    module.rename_named_metadata(root, "root".into()).unwrap();
    module
        .set_named_metadata_operands(root, operands.clone())
        .unwrap();
    assert_eq!(
        module.rename_named_metadata(root, "other".into()),
        Err(IrError::DuplicateName)
    );
    assert_eq!(
        module.rename_named_metadata(root, "".into()),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_named_metadata_operands(root, vec![operands[0], foreign_node]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.add_named_metadata("root".into(), vec![]),
        Err(IrError::DuplicateName)
    );
    assert_eq!(module.named_metadata(foreign), Err(IrError::ForeignHandle));
    assert_eq!(
        module.erase_named_metadata(foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.rename_named_metadata(foreign, "renamed".into()),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_named_metadata_operands(foreign, vec![]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(stable(&module), text);
    module
        .rename_named_metadata(root, "renamed".into())
        .unwrap();
    assert!(!stable(&module).contains("uselistorder"));
}

#[test]
fn publication_scope_tracks_all_live_roots_after_erasure_and_operand_replacement() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let x = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let node = node(&mut module, b"initial");
    module
        .add_metadata_as_value(Some(f), MetadataAsValueData::Node(node))
        .unwrap();
    let a = module.add_named_metadata("a".into(), vec![node]).unwrap();
    let b = module.add_named_metadata("b".into(), vec![node]).unwrap();
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    let data = MetadataNodeData::Tuple {
        operands: vec![MetadataValue::TypedValue {
            ty: TypeRef::I32,
            operand: slot,
        }],
    };
    let before = format!("{module:?}");
    assert_eq!(
        module.rewrite_metadata_data(node, false, data.clone(), &[(slot, x)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    module.erase_named_metadata(a).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.rewrite_metadata_data(node, false, data.clone(), &[(slot, x)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_named_metadata_operands(b, vec![]).unwrap();
    module
        .rewrite_metadata_data(node, false, data, &[(slot, x)])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_named_metadata_operands(b, vec![node]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.add_named_metadata("a".into(), vec![node]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module
        .set_metadata_data(node, false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let fresh = module.add_named_metadata("a".into(), vec![node]).unwrap();
    assert_ne!(fresh, a);
    assert!(module.metadata_node(node).is_ok());
    stable(&module);
}

#[test]
fn forward_and_cyclic_metadata_keep_native_identity_and_only_live_roots_are_printed() {
    let mut module = Module::new();
    let forward = module.metadata_reference(7);
    let named = module
        .add_named_metadata("forward".into(), vec![forward])
        .unwrap();
    module.verify_links().unwrap();
    assert!(module.verify().is_err());
    module
        .define_metadata(
            7,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(forward)],
            },
        )
        .unwrap();
    let a = module.reserve_inline_metadata(false);
    let b = module.reserve_inline_metadata(false);
    module
        .set_metadata_data(
            a,
            false,
            MetadataNodeData::Tuple {
                operands: vec![
                    MetadataValue::Node(b),
                    MetadataValue::String(b"anonymous-cycle".to_vec().into()),
                ],
            },
        )
        .unwrap();
    module
        .set_metadata_data(
            b,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(a)],
            },
        )
        .unwrap();
    let cycle = module
        .add_named_metadata("cycle".into(), vec![a, b])
        .unwrap();
    assert!(stable(&module).contains("anonymous-cycle"));
    let count = module.metadata_nodes().count();
    module.erase_named_metadata(cycle).unwrap();
    assert_eq!(module.metadata_nodes().count(), count);
    assert_eq!(module.named_metadata(named).unwrap().operands, [forward]);
    let text = stable(&module);
    assert!(text.contains("!forward = !{!7}"));
    assert!(!text.contains("anonymous-cycle"));
    module
        .set_named_metadata_operands(named, vec![forward, forward])
        .unwrap();
    stable(&module);
}

#[test]
fn repeated_named_metadata_definitions_append_to_one_root_at_its_first_position() {
    let module = llvm_parse::parse_module("!named = !{!0}\n!other = !{!1}\n!\\6Eamed = !{!1, !0}\n!named = !{}\n!0 = !{!\"first\"}\n!1 = !{!\"second\"}\n").unwrap();
    let named = module.named_metadata_id("named").unwrap();
    let other = module.named_metadata_id("other").unwrap();
    assert_eq!(
        module
            .named_metadata_entries()
            .map(|(id, _)| id)
            .collect::<Vec<_>>(),
        [named, other]
    );
    let operands = &module.named_metadata(named).unwrap().operands;
    assert_eq!(operands.len(), 3);
    assert_eq!(operands[0], operands[2]);
    assert_eq!(
        module.named_metadata(other).unwrap().operands,
        [operands[1]]
    );
    let output = stable(&module);
    assert_eq!(output.matches("!named =").count(), 1);
    assert!(output.starts_with("!named = !{!0, !1, !0}\n!other = !{!1}\n"));
}
