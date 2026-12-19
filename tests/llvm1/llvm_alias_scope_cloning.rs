use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "declare void @llvm.experimental.noalias.scope.decl(metadata)
define i32 @f(ptr %p) {
entry:
 call void @llvm.experimental.noalias.scope.decl(metadata !0)
 %x = load i32, ptr %p, !alias.scope !3, !noalias !4, !annotation !5
 ret i32 %x
}
!0 = !{!1}
!1 = distinct !{!1, !2, !\"first\"}
!2 = distinct !{!2, !\"domain\"}
!3 = !{!1, !1, !6}
!4 = !{!6, !1}
!5 = !{!\"kept\"}
!6 = distinct !{!6, !2, !\"second\"}
";

fn setup() -> (Module, FunctionId, Vec<InstructionId>) {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let (f, function) = module.functions().find(|(_, f)| !f.declaration).unwrap();
    let instructions = module
        .block(function.blocks()[0])
        .unwrap()
        .instructions()
        .to_vec();
    (module, f, instructions)
}

fn checked(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
}

#[test]
fn cloned_region_gets_consistent_fresh_scopes_without_editing_shared_sources() {
    let (mut module, f, ids) = setup();
    let declaration = module.noalias_scope_declaration(ids[0]).unwrap().unwrap();
    let source_lists = module.instruction_alias_scopes(ids[1]).unwrap();
    let source_attachments = module.instruction(ids[1]).unwrap().metadata().to_vec();
    let source_wrapper = format!(
        "{:?}",
        module.metadata_as_value(declaration.metadata).unwrap()
    );
    let cloned_decl = module
        .clone_instruction_before(ids[0], ids[2], None, &[])
        .unwrap();
    let cloned_load = module
        .clone_instruction_before(ids[1], ids[2], None, &[])
        .unwrap();
    assert!(
        module
            .noalias_scope_declaration_conflict(f)
            .unwrap()
            .is_some()
    );
    let selected = [cloned_decl, cloned_load, cloned_decl];
    let scopes = module.declared_alias_scopes(&selected).unwrap();
    assert_eq!(scopes, vec![declaration.scope]);
    let mapping = module.clone_alias_scopes(&scopes).unwrap();
    let fresh = mapping[0].1;
    let old = module.alias_scope(declaration.scope).unwrap();
    let new = module.alias_scope(fresh).unwrap();
    assert_eq!(new.identity, AliasScopeIdentity::SelfReference);
    assert_eq!(new.domain, old.domain);
    assert_eq!(new.description, old.description);
    assert!(module.metadata_node(fresh).unwrap().distinct);
    let slots = module.instruction(cloned_decl).unwrap().operands().to_vec();
    assert_eq!(module.remap_alias_scopes(&selected, &mapping).unwrap(), 2);
    assert_eq!(module.instruction(cloned_decl).unwrap().operands(), slots);
    let cloned = module
        .noalias_scope_declaration(cloned_decl)
        .unwrap()
        .unwrap();
    assert_eq!(cloned.scope, fresh);
    assert_ne!(cloned.metadata, declaration.metadata);
    let mut expected = source_lists.clone();
    for scope in expected
        .alias_scope
        .iter_mut()
        .chain(expected.noalias.iter_mut())
        .flatten()
    {
        if *scope == declaration.scope {
            *scope = fresh;
        }
    }
    assert_eq!(
        module.instruction_alias_scopes(cloned_load).unwrap(),
        expected
    );
    assert_eq!(
        module.instruction_alias_scopes(ids[1]).unwrap(),
        source_lists
    );
    assert_eq!(
        module.instruction(ids[1]).unwrap().metadata(),
        source_attachments
    );
    assert_eq!(
        format!(
            "{:?}",
            module.metadata_as_value(declaration.metadata).unwrap()
        ),
        source_wrapper
    );
    assert_eq!(
        module.noalias_scope_declaration(ids[0]).unwrap().unwrap(),
        declaration
    );
    let annotation = module
        .instruction(cloned_load)
        .unwrap()
        .metadata()
        .last()
        .unwrap();
    assert_eq!(annotation, source_attachments.last().unwrap());
    assert_eq!(module.noalias_scope_declaration_conflict(f).unwrap(), None);
    checked(&module);
}

#[test]
fn fresh_generations_deduplicate_inputs_and_equivalent_named_scopes() {
    let mut module = llvm_parse::parse_module("!0 = !{!\"same\", !2, !\"description\"}\n!1 = !{!\"same\", !3, !\"description\"}\n!2 = !{!\"domain\"}\n!3 = !{!\"domain\"}\n!4 = distinct !{!\"same\", !2, !\"description\"}\n").unwrap();
    let nodes: Vec<_> = (0..5)
        .map(|number| {
            module
                .metadata_nodes()
                .find(|(_, node)| node.number == Some(number))
                .unwrap()
                .0
        })
        .collect();
    let a = nodes[0];
    let b = nodes[1];
    let distinct = nodes[4];
    let old_a = module.alias_scope(a).unwrap();
    let old_b = module.alias_scope(b).unwrap();
    let first = module.clone_alias_scopes(&[a, b, a, distinct]).unwrap();
    assert_eq!(first.len(), 3);
    assert_eq!(first[0].0, a);
    assert_eq!(first[1].0, b);
    assert_eq!(first[0].1, first[1].1);
    assert_ne!(first[0].1, first[2].1);
    assert_eq!(module.alias_scope(a).unwrap(), old_a);
    assert_eq!(module.alias_scope(b).unwrap(), old_b);
    let second = module.clone_alias_scopes(&[a]).unwrap();
    assert_ne!(first[0].1, second[0].1);
    checked(&module);
}

#[test]
fn equivalent_named_attachment_and_declaration_ids_remap_as_one_llvm_scope() {
    let mut module = llvm_parse::parse_module("declare void @llvm.experimental.noalias.scope.decl(metadata)\ndefine void @f() {\n call void @llvm.experimental.noalias.scope.decl(metadata !0), !alias.scope !3\n ret void\n}\n!0 = !{!1}\n!1 = !{!\"scope\", !2}\n!2 = !{!\"domain\"}\n!3 = !{!4}\n!4 = !{!\"scope\", !5}\n!5 = !{!\"domain\"}\n").unwrap();
    let call = module
        .functions()
        .find(|(_, f)| !f.declaration)
        .unwrap()
        .1
        .blocks()[0];
    let call = module.block(call).unwrap().instructions()[0];
    let declaration = module
        .noalias_scope_declaration(call)
        .unwrap()
        .unwrap()
        .scope;
    let attachment = module
        .instruction_alias_scopes(call)
        .unwrap()
        .alias_scope
        .unwrap()[0];
    assert_ne!(declaration, attachment);
    let before = format!("{module:?}");
    assert_eq!(
        module
            .remap_alias_scopes(&[call], &[(declaration, declaration)])
            .unwrap(),
        0
    );
    assert_eq!(format!("{module:?}"), before);
    let fresh = module.clone_alias_scopes(&[declaration]).unwrap()[0].1;
    let other = module.clone_alias_scopes(&[attachment]).unwrap()[0].1;
    let before = format!("{module:?}");
    assert_eq!(
        module.remap_alias_scopes(&[call], &[(declaration, fresh), (attachment, other)]),
        Err(IrError::ConflictingMetadataAssignment)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module
            .remap_alias_scopes(&[call], &[(declaration, fresh)])
            .unwrap(),
        1
    );
    assert_eq!(
        module
            .noalias_scope_declaration(call)
            .unwrap()
            .unwrap()
            .scope,
        fresh
    );
    assert_eq!(
        module.instruction_alias_scopes(call).unwrap().alias_scope,
        Some(vec![fresh])
    );
    checked(&module);
}

#[test]
fn maps_apply_once_and_shared_lists_are_reused_only_among_selected_consumers() {
    let (mut module, _, ids) = setup();
    let old = module.instruction_alias_scopes(ids[1]).unwrap();
    let a = old.alias_scope.as_ref().unwrap()[0];
    let b = old.noalias.as_ref().unwrap()[0];
    let clone = module
        .clone_instruction_before(ids[1], ids[2], None, &[])
        .unwrap();
    let untouched = module
        .clone_instruction_before(ids[1], ids[2], None, &[])
        .unwrap();
    let old_nodes = module.instruction(untouched).unwrap().metadata().to_vec();
    assert_eq!(
        module
            .remap_alias_scopes(&[ids[0], ids[1], clone], &[(a, b), (b, a), (a, b)])
            .unwrap(),
        3
    );
    assert_eq!(
        module.instruction_alias_scopes(ids[1]).unwrap(),
        AliasScopeAttachments {
            alias_scope: Some(vec![b, b, a]),
            noalias: Some(vec![a, b]),
        }
    );
    assert_eq!(
        module
            .noalias_scope_declaration(ids[0])
            .unwrap()
            .unwrap()
            .scope,
        b
    );
    assert_eq!(
        module.instruction(ids[1]).unwrap().metadata(),
        module.instruction(clone).unwrap().metadata()
    );
    assert_eq!(module.instruction(untouched).unwrap().metadata(), old_nodes);
    checked(&module);
}

#[cfg(debug_assertions)]
#[test]
fn noop_and_rejected_edits_preserve_exact_state_including_unused_mapping_checks() {
    let (mut module, _, ids) = setup();
    let a = module.declared_alias_scopes(&ids).unwrap()[0];
    let b = module
        .instruction_alias_scopes(ids[1])
        .unwrap()
        .noalias
        .unwrap()[0];
    let before = format!("{module:?}");
    assert_eq!(module.remap_alias_scopes(&ids, &[]).unwrap(), 0);
    assert_eq!(module.remap_alias_scopes(&ids, &[(a, a)]).unwrap(), 0);
    assert!(module.clone_alias_scopes(&[]).unwrap().is_empty());
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.remap_alias_scopes(&ids, &[(a, b), (a, a)]),
        Err(IrError::ConflictingMetadataAssignment)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut foreign = Module::new();
    let foreign_node = foreign.reserve_inline_metadata(false);
    let foreign_f = foreign.add_function("foreign");
    let block = foreign.append_block(foreign_f, None).unwrap();
    let foreign_inst = foreign
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert!(
        module
            .remap_alias_scopes(&[ids[0], foreign_inst], &[(a, b)])
            .is_err()
    );
    assert!(
        module
            .remap_alias_scopes(&[], &[(foreign_node, b)])
            .is_err()
    );
    assert!(module.clone_alias_scopes(&[a, foreign_node]).is_err());
    assert!(
        module
            .declared_alias_scopes(&[ids[0], foreign_inst])
            .is_err()
    );
    assert_eq!(format!("{module:?}"), before);
    let pending = module.reserve_inline_metadata(false);
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_alias_scopes(&[a, pending]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(
        module.remap_alias_scopes(&ids, &[(a, pending)]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn shared_declaration_wrappers_are_replaced_for_selected_uses_only() {
    let (mut module, _, ids) = setup();
    let clone1 = module
        .clone_instruction_before(ids[0], ids[2], None, &[])
        .unwrap();
    let clone2 = module
        .clone_instruction_before(ids[0], ids[2], None, &[])
        .unwrap();
    let old = module.noalias_scope_declaration(ids[0]).unwrap().unwrap();
    let map = module.clone_alias_scopes(&[old.scope]).unwrap();
    assert_eq!(
        module.remap_alias_scopes(&[clone1, clone2], &map).unwrap(),
        2
    );
    let new1 = module.noalias_scope_declaration(clone1).unwrap().unwrap();
    let new2 = module.noalias_scope_declaration(clone2).unwrap().unwrap();
    assert_eq!(new1, new2);
    assert_ne!(new1.metadata, old.metadata);
    let new_value = module.metadata_as_value(new1.metadata).unwrap().value;
    let old_value = module.metadata_as_value(old.metadata).unwrap().value;
    assert_eq!(module.uses(new_value).unwrap().len(), 2);
    assert_eq!(module.uses(old_value).unwrap().len(), 1);
    checked(&module);
}

#[test]
fn native_cross_function_clone_updates_declaration_and_attachments_together() {
    let mut module = Module::new();
    let intrinsic = module.declare_noalias_scope_intrinsic().unwrap();
    let callee = module.function(intrinsic).unwrap().value;
    let domain = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    let scope = module
        .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
        .unwrap();
    let list = module.add_alias_scope_list(&[scope]).unwrap();
    let wrapper = module
        .add_metadata_as_value(None, MetadataAsValueData::Node(list))
        .unwrap();
    let argument = module.metadata_as_value(wrapper).unwrap().value;
    let f = module.add_function("f");
    let first = module.append_block(f, None).unwrap();
    let original = module
        .append_instruction_with_operands(
            first,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(
                TypeRef::VOID,
                vec![TypeRef::METADATA],
            ))),
            &[callee, argument],
        )
        .unwrap();
    module
        .set_instruction_alias_scopes(
            original,
            AliasScopeAttachments {
                alias_scope: Some(vec![scope]),
                noalias: Some(vec![]),
            },
        )
        .unwrap();
    // Share exactly the declaration's list with the attachment, exercising the
    // cache across the argument and attachment consumer categories.
    module
        .set_instruction_metadata_attachment(
            original,
            llparse::llvm_ir::metadata_kinds::MD_ALIAS_SCOPE,
            Some(list),
        )
        .unwrap();
    module
        .append_instruction_with_operands(first, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let g = module.add_function("g");
    let second = module.append_block(g, None).unwrap();
    let cloned = module
        .clone_instruction_to_end(original, second, None, &[])
        .unwrap();
    module
        .append_instruction_with_operands(second, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let mapping = module
        .clone_alias_scopes(&module.declared_alias_scopes(&[cloned]).unwrap())
        .unwrap();
    let empty_list = module.instruction(cloned).unwrap().metadata()[1].node;
    assert_eq!(module.remap_alias_scopes(&[cloned], &mapping).unwrap(), 1);
    assert_eq!(
        module
            .noalias_scope_declaration(cloned)
            .unwrap()
            .unwrap()
            .scope,
        mapping[0].1
    );
    assert_eq!(
        module
            .noalias_scope_declaration(cloned)
            .unwrap()
            .unwrap()
            .list,
        module.instruction(cloned).unwrap().metadata()[0].node
    );
    assert_eq!(
        module.instruction_alias_scopes(cloned).unwrap(),
        AliasScopeAttachments {
            alias_scope: Some(vec![mapping[0].1]),
            noalias: Some(vec![]),
        }
    );
    assert_eq!(
        module.instruction(cloned).unwrap().metadata()[1].node,
        empty_list
    );
    assert_eq!(
        module
            .noalias_scope_declaration(original)
            .unwrap()
            .unwrap()
            .scope,
        scope
    );
    checked(&module);
}
