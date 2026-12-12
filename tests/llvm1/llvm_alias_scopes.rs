use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "define i32 @f(ptr %p) {\nentry:\n %x = load i32, ptr %p, !alias.scope !0, !noalias !1, !annotation !5\n ret i32 %x\n}\n!0 = !{!2, !3, !2}\n!1 = !{!3}\n!2 = distinct !{!2, !4, !\"first\"}\n!3 = !{!\"named.scope\", !4}\n!4 = distinct !{!4, !\"domain\"}\n!5 = !{!\"keep\"}\n";
fn load(module: &Module) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Load)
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

#[test]
fn typed_views_preserve_scope_domain_identity_descriptions_order_and_duplicates() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let first = module.metadata_reference(2);
    let named = module.metadata_reference(3);
    let domain = module.metadata_reference(4);
    let before = format!("{module:?}");
    assert_eq!(
        module.alias_scope(first),
        Ok(AliasScope {
            node: first,
            identity: AliasScopeIdentity::SelfReference,
            domain,
            description: Some(b"first".to_vec())
        })
    );
    assert_eq!(
        module.alias_scope_domain(domain),
        Ok(AliasScopeDomain {
            node: domain,
            identity: AliasScopeIdentity::SelfReference,
            description: Some(b"domain".to_vec())
        })
    );
    assert_eq!(
        module.alias_scope(named).unwrap().identity,
        AliasScopeIdentity::Name(b"named.scope".to_vec())
    );
    assert_eq!(
        module.instruction_alias_scopes(load(&module)),
        Ok(AliasScopeAttachments {
            alias_scope: Some(vec![first, named, first]),
            noalias: Some(vec![named])
        })
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn native_construction_creates_fresh_self_ids_and_reuses_identical_named_nodes() {
    let mut module = Module::new();
    let domain = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    let other = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    assert_ne!(domain, other);
    let name = AliasScopeIdentity::Name(vec![0xff, 0, b'd']);
    let named = module
        .add_alias_scope_domain(name.clone(), Some(b"description".to_vec()))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.add_alias_scope_domain(name, Some(b"description".to_vec())),
        Ok(named)
    );
    assert_eq!(format!("{module:?}"), before);
    let scope = module
        .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
        .unwrap();
    let n = module
        .add_alias_scope(AliasScopeIdentity::Name(b"scope".to_vec()), named, None)
        .unwrap();
    assert_eq!(
        module.add_alias_scope(AliasScopeIdentity::Name(b"scope".to_vec()), named, None),
        Ok(n)
    );
    let f = module.add_function("f");
    let block = module.append_block(f, None).unwrap();
    let ret = module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let facts = AliasScopeAttachments {
        alias_scope: Some(vec![scope, n, scope]),
        noalias: Some(vec![]),
    };
    module
        .set_instruction_alias_scopes(ret, facts.clone())
        .unwrap();
    assert_eq!(module.instruction_alias_scopes(ret), Ok(facts.clone()));
    let before = format!("{module:?}");
    module.set_instruction_alias_scopes(ret, facts).unwrap();
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn attachment_edits_keep_other_and_unchanged_nodes_and_distinguish_empty_from_absent() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let original = module.instruction(id).unwrap().metadata().to_vec();
    let mut facts = module.instruction_alias_scopes(id).unwrap();
    let before = format!("{module:?}");
    module
        .set_instruction_alias_scopes(id, facts.clone())
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    facts.alias_scope = Some(vec![]);
    module
        .set_instruction_alias_scopes(id, facts.clone())
        .unwrap();
    let metadata = module.instruction(id).unwrap().metadata();
    assert_ne!(metadata[0].node, original[0].node);
    assert_eq!(metadata[1..], original[1..]);
    assert_eq!(module.alias_scope_list(original[0].node).unwrap().len(), 3);
    assert_eq!(module.instruction_alias_scopes(id), Ok(facts));
    module
        .set_instruction_alias_scopes(id, AliasScopeAttachments::default())
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().metadata(), &original[2..]);
    stable(&module);
}

#[test]
fn editing_shared_domains_scopes_and_lists_checks_transitive_instruction_consumers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let domain = module.metadata_reference(4);
    let scope = module.metadata_reference(2);
    let list = module.metadata_reference(0);
    let before = format!("{module:?}");
    for node in [domain, scope] {
        assert_eq!(
            module.set_metadata_data(node, true, MetadataNodeData::Tuple { operands: vec![] }),
            Err(IrError::InvalidAliasScope)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    assert_eq!(
        module.set_metadata_data(
            list,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::String(b"not a scope".to_vec().into())]
            }
        ),
        Err(IrError::InvalidAliasScope)
    );
    assert_eq!(format!("{module:?}"), before);
    let wrong = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    let before = format!("{module:?}");
    let use_ = module
        .metadata_uses(domain)
        .unwrap()
        .into_iter()
        .find(|u| u.owner == MetadataUseOwner::Metadata(scope) && u.index == 1)
        .unwrap();
    assert_eq!(
        module.set_metadata_uses(&[(use_, wrong)]),
        Err(IrError::InvalidAliasScope)
    );
    assert_eq!(format!("{module:?}"), before);
    let replacement = module
        .add_alias_scope_domain(AliasScopeIdentity::Name(b"replacement".to_vec()), None)
        .unwrap();
    module.set_metadata_uses(&[(use_, replacement)]).unwrap();
    assert_eq!(module.alias_scope(scope).unwrap().domain, replacement);
    stable(&module);
}

#[test]
fn source_and_native_forward_construction_support_partial_graphs_and_rejected_completion() {
    let mut module =
        llvm_parse::parse_module("define void @f() {\nentry:\n ret void\n}\n").unwrap();
    let ret = module
        .block(module.functions().next().unwrap().1.blocks()[0])
        .unwrap()
        .instructions()[0];
    let domain = module.reserve_inline_metadata(true);
    let scope = module
        .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
        .unwrap();
    let facts = AliasScopeAttachments {
        alias_scope: Some(vec![scope]),
        noalias: None,
    };
    module
        .set_instruction_alias_scopes(ret, facts.clone())
        .unwrap();
    assert_eq!(
        module.instruction_alias_scopes(ret),
        Err(IrError::BrokenLink)
    );
    let before = format!("{module:?}");
    module.set_instruction_alias_scopes(ret, facts).unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_data(domain, true, MetadataNodeData::Tuple { operands: vec![] }),
        Err(IrError::InvalidAliasScope)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_metadata_data(
            domain,
            true,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(domain)],
            },
        )
        .unwrap();
    assert_eq!(
        module.instruction_alias_scopes(ret).unwrap().alias_scope,
        Some(vec![scope])
    );
    stable(&module);
}

#[test]
fn malformed_graphs_fail_verification_but_remain_inspectable_unverified() {
    let invalid = [
        SOURCE.replace("!4, !\"domain\"", "!3, !\"domain\""),
        SOURCE.replace("!4, !\"domain\"", "!4, !4"),
        SOURCE.replace("!2, !4, !\"first\"", "!3, !4, !\"first\""),
        SOURCE.replace("!2, !4, !\"first\"", "!2, !4, !4"),
        SOURCE.replace("!0 = !{!2, !3, !2}", "!0 = !{!4}"),
        SOURCE.replace("!0 = !{!2, !3, !2}", "!0 = !{!\"scope\"}"),
    ];
    for source in invalid {
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidAliasScope));
        let text = llvm_print::print_module_unverified(&module).unwrap();
        llvm_parse::parse_module_unverified(&text).unwrap();
    }
    for empty in [
        "!{}",
        "!DIExpression(DW_OP_deref)",
        "distinct !DIAssignID()",
    ] {
        let module = llvm_parse::parse_module(
            SOURCE.replace("!0 = !{!2, !3, !2}", &format!("!0 = {empty}")),
        )
        .unwrap();
        assert_eq!(
            module
                .instruction_alias_scopes(load(&module))
                .unwrap()
                .alias_scope,
            Some(vec![])
        );
        stable(&module);
    }
}

#[cfg(debug_assertions)]
#[test]
fn foreign_and_invalid_scope_arguments_fail_before_allocations() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let mut foreign = Module::new();
    let domain = foreign
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    let scope = foreign
        .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_alias_scopes(
            id,
            AliasScopeAttachments {
                alias_scope: Some(vec![scope]),
                noalias: None
            }
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.add_alias_scope(AliasScopeIdentity::SelfReference, domain, None),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
}
