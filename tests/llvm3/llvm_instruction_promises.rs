use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/instruction_promises.ll");
fn instructions(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect()
}
fn kinds(module: &Module, id: InstructionId) -> Vec<Vec<u8>> {
    module
        .instruction(id)
        .unwrap()
        .metadata()
        .iter()
        .map(|a| module.metadata_kinds.name(a.kind).to_vec())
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
fn metadata_and_flags_are_distinct_poison_sources_and_keep_other_promises() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module);
    assert!(
        module
            .instruction(ids[0])
            .unwrap()
            .has_poison_generating_metadata()
    );
    assert!(
        !module
            .instruction(ids[0])
            .unwrap()
            .has_poison_generating_flags()
    );
    assert!(
        !module
            .instruction(ids[2])
            .unwrap()
            .has_poison_generating_metadata()
    );
    assert!(
        module
            .instruction(ids[2])
            .unwrap()
            .has_poison_generating_flags_or_metadata()
    );
    let data = module.instruction(ids[0]).unwrap().data().clone();
    let result = module.instruction(ids[0]).unwrap().result;
    let inputs = module.instruction(ids[0]).unwrap().operands().to_vec();
    let nodes: Vec<_> = module
        .metadata_nodes()
        .map(|(id, node)| (id, node.clone()))
        .collect();
    let uses: Vec<_> = module
        .values()
        .map(|(id, _)| (id, module.uses(id).unwrap().to_vec()))
        .collect();
    assert_eq!(module.drop_poison_generating_metadata(ids[0]), Ok(true));
    assert_eq!(
        kinds(&module, ids[0]),
        vec![
            b"noundef".to_vec(),
            b"annotation".to_vec(),
            b"custom".to_vec(),
            b"dbg".to_vec()
        ]
    );
    assert_eq!(module.instruction(ids[0]).unwrap().result, result);
    assert_eq!(module.instruction(ids[0]).unwrap().operands(), inputs);
    assert_eq!(module.instruction(ids[0]).unwrap().data(), data);
    module
        .drop_poison_generating_flags_and_metadata(ids[1])
        .unwrap();
    assert_eq!(
        kinds(&module, ids[1]),
        vec![
            b"dereferenceable".to_vec(),
            b"dereferenceable_or_null".to_vec(),
            b"noundef".to_vec()
        ]
    );
    module
        .drop_poison_generating_flags_and_metadata(ids[2])
        .unwrap();
    assert!(
        !module
            .instruction(ids[2])
            .unwrap()
            .has_poison_generating_flags_or_metadata()
    );
    assert_eq!(
        module
            .metadata_nodes()
            .map(|(id, node)| (id, node.clone()))
            .collect::<Vec<_>>(),
        nodes
    );
    assert_eq!(
        module
            .values()
            .map(|(id, _)| (id, module.uses(id).unwrap().to_vec()))
            .collect::<Vec<_>>(),
        uses
    );
    stable(&module);
}

#[test]
fn ub_weakening_keeps_poison_facts_debug_identity_flags_and_function_contracts() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module);
    let callee = format!(
        "{:?}",
        module.functions().find(|(_, f)| f.declaration).unwrap().1
    );
    let before = module
        .instruction(ids[3])
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let slots = module.instruction(ids[3]).unwrap().operands().to_vec();
    let debug = module.instruction(ids[4]).unwrap().metadata().to_vec();
    for &id in &ids {
        module.drop_ub_implying_attributes_and_metadata(id).unwrap();
    }
    assert_eq!(
        kinds(&module, ids[0]),
        vec![b"range".to_vec(), b"annotation".to_vec(), b"dbg".to_vec()]
    );
    assert_eq!(
        kinds(&module, ids[1]),
        vec![b"nonnull".to_vec(), b"align".to_vec()]
    );
    assert!(
        module
            .instruction(ids[2])
            .unwrap()
            .has_poison_generating_flags()
    );
    assert_eq!(module.instruction(ids[4]).unwrap().metadata(), debug);
    let after = module
        .instruction(ids[3])
        .unwrap()
        .call_properties()
        .unwrap();
    let removed = |a: &Attribute| {
        matches!(
            a.kind(),
            Some(
                AttributeKind::NoUndef
                    | AttributeKind::Dereferenceable
                    | AttributeKind::DereferenceableOrNull
            )
        )
    };
    assert_eq!(
        after.return_attributes,
        before
            .return_attributes
            .iter()
            .filter(|a| !removed(a))
            .cloned()
            .collect::<Vec<_>>()
    );
    assert_eq!(
        after.argument_attributes[0],
        before.argument_attributes[0]
            .iter()
            .filter(|a| !removed(a))
            .cloned()
            .collect::<Vec<_>>()
    );
    assert_eq!(after.attributes, before.attributes);
    assert_eq!(after.operand_bundles, before.operand_bundles);
    assert_eq!(module.instruction(ids[3]).unwrap().operands(), slots);
    assert_eq!(
        format!(
            "{:?}",
            module.functions().find(|(_, f)| f.declaration).unwrap().1
        ),
        callee
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn custom_retention_is_exact_and_noops_and_invalid_handles_preserve_hints() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) { %a = add i32 %x, %x, !custom !0, !annotation !0\n ret i32 %a\n uselistorder i32 %x, {1,0}\n}\n!0 = !{!\"fact\"}").unwrap();
    let f = module.functions().next().unwrap().0;
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let id = instructions(&module)[0];
    let mut foreign = llvm_parse::parse_module(SOURCE).unwrap();
    let other = instructions(&foreign)[0];
    let md_custom = module.metadata_kinds.register("custom");
    let before = format!("{module:?}");
    assert_eq!(
        module.drop_poison_generating_flags_and_metadata(id),
        Ok(false)
    );
    assert_eq!(
        module.drop_ub_implying_attributes_and_unknown_metadata(
            id,
            &[md_custom, llparse::llvm_ir::metadata_kinds::MD_ANNOTATION]
        ),
        Ok(false)
    );
    for result in [
        module.drop_poison_generating_metadata(other),
        module.drop_poison_generating_flags_and_metadata(other),
        module.drop_ub_implying_attributes_and_metadata(other),
        module.drop_ub_implying_attributes_and_unknown_metadata(other, &[]),
    ] {
        assert_eq!(result, Err(IrError::ForeignHandle));
    }
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module.drop_ub_implying_attributes_and_unknown_metadata(id, &[md_custom]),
        Ok(true)
    );
    assert_eq!(kinds(&module, id), vec![b"custom".to_vec()]);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    let before = format!("{module:?}");
    assert_eq!(
        module.drop_ub_implying_attributes_and_unknown_metadata(id, &[md_custom]),
        Ok(false)
    );
    assert_eq!(format!("{module:?}"), before);
    // An erased handle in its own module is distinct from a foreign handle.
    let removable = instructions(&foreign)[2];
    foreign
        .replace_all_uses(
            foreign.instruction(removable).unwrap().result.unwrap(),
            foreign
                .instruction(instructions(&foreign)[0])
                .unwrap()
                .result
                .unwrap(),
        )
        .unwrap();
    foreign.erase_instruction(removable).unwrap();
    let before = format!("{foreign:?}");
    assert_eq!(
        foreign.drop_poison_generating_flags_and_metadata(removable),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(
        foreign.drop_ub_implying_attributes_and_metadata(removable),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{foreign:?}"), before);
    stable(&module);
}

#[test]
fn native_construction_and_incomplete_calls_need_no_source_or_resolved_properties() {
    let mut module = Module::new();
    let ptr = TypeRef::PTR;
    let f = module.add_function_with_type("f", ptr).unwrap();
    let p = module.add_argument(f, ptr, None).unwrap();
    let block = module.append_block(f, None).unwrap();
    let load = module
        .append_instruction_with_operands(
            block,
            Opcode::Load,
            Some((ptr, None)),
            InstructionData::Memory(MemoryProperties {
                volatile: false,
                alignment: None,
                atomic: None,
            }),
            &[p],
        )
        .unwrap();
    let empty = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    module
        .attach_instruction_metadata(load, llparse::llvm_ir::metadata_kinds::MD_NONNULL, empty)
        .unwrap();
    module
        .append_instruction_with_operands(
            block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[module.instruction(load).unwrap().result.unwrap()],
        )
        .unwrap();
    assert_eq!(module.drop_poison_generating_metadata(load), Ok(true));
    assert_eq!(
        module.metadata_node(empty).unwrap().data,
        Some(MetadataNodeData::Tuple { operands: vec![] })
    );
    stable(&module);
    let pending = module
        .append_instruction(block, Opcode::Call, None, 1)
        .unwrap();
    assert_eq!(
        module.drop_ub_implying_attributes_and_metadata(pending),
        Ok(false)
    );
    assert_eq!(
        module.drop_poison_generating_flags_and_metadata(pending),
        Ok(false)
    );
}

#[test]
fn invoke_and_callbr_keep_cfg_and_operand_roles_when_callsite_promises_are_removed() {
    for source in [
        "declare ptr @callee(ptr)\ndeclare i32 @personality(...)\ndefine ptr @f(ptr %p) personality ptr @personality { entry: %r = invoke noundef ptr @callee(ptr noundef %p) to label %normal unwind label %exception\n normal: ret ptr %r\n exception: %lp = landingpad {ptr,i32} cleanup\n resume {ptr,i32} %lp }",
        "define void @f(ptr %p) { entry: callbr void asm sideeffect \"\", \"r,!i\"(ptr noundef %p) to label %normal [label %other]\n normal: ret void\n other: ret void }",
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let id = instructions(&module)[0];
        let operands = module.instruction(id).unwrap().operands().to_vec();
        let roles = module
            .instruction(id)
            .unwrap()
            .call_destinations()
            .unwrap()
            .to_vec();
        let result = module.instruction(id).unwrap().result;
        assert_eq!(
            module.drop_ub_implying_attributes_and_metadata(id),
            Ok(true)
        );
        let properties = module.instruction(id).unwrap().call_properties().unwrap();
        assert!(properties.return_attributes.is_empty());
        assert!(properties.argument_attributes.iter().all(Vec::is_empty));
        assert_eq!(module.instruction(id).unwrap().operands(), operands);
        assert_eq!(
            module.instruction(id).unwrap().call_destinations().unwrap(),
            roles
        );
        assert_eq!(module.instruction(id).unwrap().result, result);
        stable(&module);
    }
}
