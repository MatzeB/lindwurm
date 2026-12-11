use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "declare void @llvm.experimental.noalias.scope.decl(metadata)\ndefine void @f() {\nentry:\n call void @llvm.experimental.noalias.scope.decl(metadata !0)\n ret void\n}\n!0 = !{!1}\n!1 = distinct !{!1, !2}\n!2 = distinct !{!2}\n";
fn call(module: &Module) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Call)
        .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn scope(module: &mut Module) -> MetadataId {
    let domain = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    module
        .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
        .unwrap()
}
fn wrapper(module: &mut Module, data: MetadataAsValueData) -> ValueId {
    let wrapper = module.add_metadata_as_value(None, data).unwrap();
    module.metadata_as_value(wrapper).unwrap().value
}

#[test]
fn native_calls_use_owned_scope_graphs_and_reuse_intrinsic_declarations() {
    let mut module = Module::new();
    let intrinsic = module.declare_noalias_scope_intrinsic().unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.declare_noalias_scope_intrinsic(), Ok(intrinsic));
    assert_eq!(format!("{module:?}"), before);
    let scope = scope(&mut module);
    let list = module.add_alias_scope_list(&[scope]).unwrap();
    let value = wrapper(&mut module, MetadataAsValueData::Node(list));
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let callee = module.function(intrinsic).unwrap().value;
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(
                TypeRef::VOID,
                vec![TypeRef::METADATA],
            ))),
            &[callee, value],
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let declaration = module.noalias_scope_declaration(id).unwrap().unwrap();
    assert_eq!(declaration.list, list);
    assert_eq!(declaration.scope, scope);
    assert_eq!(
        module
            .metadata_as_value(declaration.metadata)
            .unwrap()
            .value,
        value
    );
    stable(&module);
}

#[test]
fn scope_edits_keep_call_and_argument_slots_and_do_not_mutate_shared_wrappers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let ret = *module
        .block(module.instruction(id).unwrap().parent)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let copy = module.clone_instruction_before(id, ret, None, &[]).unwrap();
    let old = module.noalias_scope_declaration(id).unwrap().unwrap();
    assert_eq!(module.noalias_scope_declaration(copy), Ok(Some(old)));
    let before = format!("{module:?}");
    module.set_noalias_scope_declaration(id, old.scope).unwrap();
    assert_eq!(format!("{module:?}"), before);
    let fresh = scope(&mut module);
    let slots = module.instruction(id).unwrap().operands().to_vec();
    module.set_noalias_scope_declaration(id, fresh).unwrap();
    let new = module.noalias_scope_declaration(id).unwrap().unwrap();
    assert_eq!(new.scope, fresh);
    assert_ne!(new.metadata, old.metadata);
    assert_ne!(new.list, old.list);
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    assert_eq!(module.noalias_scope_declaration(copy), Ok(Some(old)));
    stable(&module);
}

#[test]
fn direct_argument_changes_and_callee_previews_use_the_proposed_call_graph() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let operands = module.instruction(id).unwrap().operands().to_vec();
    let good = module.operand(operands[1]).unwrap().value.unwrap();
    let intrinsic = module.operand(operands[0]).unwrap().value.unwrap();
    let bad = wrapper(
        &mut module,
        MetadataAsValueData::String(b"not a scope list".to_vec()),
    );
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(operands[1], bad),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{module:?}"), before);
    // Use a temporary graph-construction target while testing callee edits;
    // remove that test intrinsic declaration before checking final LLVM IR.
    let temporary = module
        .add_function_signature("llvm.test.temporary", Type::Void, false, true)
        .unwrap();
    module
        .add_argument(temporary, Type::Metadata, None)
        .unwrap();
    let value = module.function(temporary).unwrap().value;
    module
        .set_operands(&[(operands[0], value), (operands[1], bad)])
        .unwrap();
    module.verify_links().unwrap();
    assert_eq!(module.noalias_scope_declaration(id), Ok(None));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(operands[0], intrinsic),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_operands(&[(operands[0], intrinsic), (operands[1], good)])
        .unwrap();
    module.erase_function_declarations(&[temporary]).unwrap();
    stable(&module);
}

#[test]
fn shared_list_scope_domain_and_wrapper_reference_edits_recheck_declarations() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module);
    let declaration = module.noalias_scope_declaration(id).unwrap().unwrap();
    let domain = module.alias_scope(declaration.scope).unwrap().domain;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_data(
            declaration.list,
            false,
            MetadataNodeData::Tuple { operands: vec![] }
        ),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_data(domain, true, MetadataNodeData::Tuple { operands: vec![] }),
        Err(IrError::InvalidAliasScope)
    );
    assert_eq!(format!("{module:?}"), before);
    let empty = module.add_alias_scope_list(&[]).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.replace_all_metadata_uses(declaration.list, empty),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{module:?}"), before);
    let use_ = module
        .metadata_uses(domain)
        .unwrap()
        .into_iter()
        .find(|u| u.owner == MetadataUseOwner::Metadata(declaration.scope) && u.index == 1)
        .unwrap();
    assert_eq!(
        module.set_metadata_uses(&[(use_, empty)]),
        Err(IrError::InvalidAliasScope)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn malformed_calls_and_unused_prototypes_are_rejected_and_unverified_calls_can_be_repaired() {
    for source in [
        SOURCE.replace("!0 = !{!1}", "!0 = !{}"),
        SOURCE.replace("!0 = !{!1}", "!0 = !{!1, !1}"),
        SOURCE.replace("metadata !0", "metadata !\"bad\""),
        SOURCE.replace("metadata !0", "ptr null"),
        "declare void @llvm.experimental.noalias.scope.decl()\n".into(),
        "declare i32 @llvm.experimental.noalias.scope.decl(metadata)\n".into(),
        "declare void @llvm.experimental.noalias.scope.decl(metadata, ...)\n".into(),
    ] {
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        assert!(module.verify().is_err());
        llvm_print::print_module_unverified(&module).unwrap();
    }
    let mut module =
        llvm_parse::parse_module_unverified(SOURCE.replace("metadata !0", "metadata !\"bad\""))
            .unwrap();
    let id = call(&module);
    let scope = module.metadata_reference(1);
    module.set_noalias_scope_declaration(id, scope).unwrap();
    stable(&module);
}

#[test]
fn forward_scope_construction_is_allowed_but_complete_queries_require_definitions() {
    let mut module = Module::new();
    let intrinsic = module.declare_noalias_scope_intrinsic().unwrap();
    let scope = module.reserve_inline_metadata(true);
    let list = module.add_alias_scope_list(&[scope]).unwrap();
    let arg = wrapper(&mut module, MetadataAsValueData::Node(list));
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let callee = module.function(intrinsic).unwrap().value;
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(
                TypeRef::VOID,
                vec![TypeRef::METADATA],
            ))),
            &[callee, arg],
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert_eq!(
        module.noalias_scope_declaration(id),
        Err(IrError::BrokenLink)
    );
    let before = format!("{module:?}");
    module.set_noalias_scope_declaration(id, scope).unwrap();
    assert_eq!(format!("{module:?}"), before);
    let domain = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    module
        .set_metadata_data(
            scope,
            true,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(scope), MetadataValue::Node(domain)],
            },
        )
        .unwrap();
    assert_eq!(
        module.noalias_scope_declaration(id).unwrap().unwrap().scope,
        scope
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn conflicting_symbols_prototypes_and_foreign_scope_handles_fail_without_changes() {
    let mut module = llvm_parse::parse_module_unverified(
        "declare void @llvm.experimental.noalias.scope.decl()\n",
    )
    .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.declare_noalias_scope_intrinsic(),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let mut other = Module::new();
    let foreign = scope(&mut other);
    let id = call(&module);
    let before = format!("{module:?}");
    assert_eq!(
        module.set_noalias_scope_declaration(id, foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
}
