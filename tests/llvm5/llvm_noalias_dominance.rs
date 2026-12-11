use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const DECL: &str = "declare void @llvm.experimental.noalias.scope.decl(metadata)\n";
const META: &str = "!0 = !{!1}\n!1 = distinct !{!1, !2}\n!2 = distinct !{!2}\n";
const CALL: &str = "call void @llvm.experimental.noalias.scope.decl(metadata !0)\n";
fn parse(body: &str) -> (Module, FunctionId) {
    parse_with_metadata(body, META)
}
fn parse_with_metadata(body: &str, metadata: &str) -> (Module, FunctionId) {
    let source = format!("{DECL}define void @f(i1 %c) {{\n{body}\n}}\n{metadata}");
    let module = llvm_parse::parse_module(&source).unwrap();
    let f = module
        .functions()
        .find(|(_, f)| !f.blocks().is_empty())
        .unwrap()
        .0;
    (module, f)
}
fn calls(module: &Module, f: FunctionId) -> Vec<InstructionId> {
    module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .filter(|&id| module.noalias_scope_declaration(id).unwrap().is_some())
        .collect()
}
fn checked(module: &Module, f: FunctionId) -> Option<NoAliasScopeConflict> {
    let before = format!("{module:?}");
    let conflict = module.noalias_scope_declaration_conflict(f).unwrap();
    assert_eq!(
        module.noalias_scope_declaration_conflict(f).unwrap(),
        conflict
    );
    assert_eq!(
        module.verify_noalias_scope_declaration_dominance(f),
        if conflict.is_some() {
            Err(IrError::InvalidNoAliasScopeDomination)
        } else {
            Ok(())
        }
    );
    assert_eq!(format!("{module:?}"), before);
    // The default verifier intentionally keeps the optional invariant separate.
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    conflict
}

#[test]
fn same_block_and_ancestor_declarations_report_stable_ordered_witnesses() {
    for body in [
        format!("entry:\n{CALL}{CALL}ret void"),
        format!("entry:\n{CALL}br label %next\nnext:\n{CALL}ret void"),
    ] {
        let (module, f) = parse(&body);
        let ids = calls(&module, f);
        let scope = module
            .noalias_scope_declaration(ids[0])
            .unwrap()
            .unwrap()
            .scope;
        assert_eq!(
            checked(&module, f),
            Some(NoAliasScopeConflict {
                scope,
                dominator: ids[0],
                dominated: ids[1]
            })
        );
    }
}

#[test]
fn siblings_and_join_are_not_individually_dominated_by_a_sibling_declaration() {
    let (module, f) = parse(&format!(
        "entry:\n br i1 %c, label %left, label %right\nleft:\n{CALL}br label %join\nright:\n{CALL}br label %join\njoin:\n{CALL}ret void"
    ));
    assert_eq!(checked(&module, f), None);
    let (module, f) = parse(&format!(
        "entry:\n br label %header\nheader:\n{CALL}br i1 %c, label %header, label %exit\nexit:\n ret void"
    ));
    assert_eq!(checked(&module, f), None); // one static declaration in a loop
    let (module, f) = parse(&format!(
        "entry:\n br label %header\nheader:\n{CALL}br label %latch\nlatch:\n{CALL}br i1 %c, label %header, label %exit\nexit:\n ret void"
    ));
    assert!(checked(&module, f).is_some());
}

#[test]
fn unreachable_uses_follow_llvm_vacuous_dominance_in_both_directions() {
    for body in [
        format!("entry:\n{CALL}ret void\ndead:\n{CALL}ret void"),
        format!("entry:\n ret void\ndead:\n{CALL}{CALL}ret void"),
        format!("entry:\n ret void\ndead1:\n{CALL}ret void\ndead2:\n{CALL}ret void"),
    ] {
        let (module, f) = parse(&body);
        let conflict = checked(&module, f).unwrap();
        assert_ne!(conflict.dominator, conflict.dominated);
        let cfg = module.control_flow_graph(f).unwrap();
        let tree = cfg.dominator_tree().unwrap();
        assert!(!tree.is_reachable(module.instruction(conflict.dominated).unwrap().parent));
    }
    let (module, f) = parse(&format!("entry:\n ret void\ndead:\n{CALL}ret void"));
    assert_eq!(checked(&module, f), None);
}

#[test]
fn named_tuple_equivalence_respects_descriptions_distinctness_and_domains() {
    let body = format!("entry:\n{CALL}{}ret void", CALL.replace("!0", "!3"));
    let named = "!0 = !{!1}\n!1 = !{!\"scope\", !2, !\"description\"}\n!2 = !{!\"domain\"}\n!3 = !{!4}\n!4 = !{!\"scope\", !5, !\"description\"}\n!5 = !{!\"domain\"}\n";
    let (module, f) = parse_with_metadata(&body, named);
    let ids = calls(&module, f);
    assert_ne!(
        module
            .noalias_scope_declaration(ids[0])
            .unwrap()
            .unwrap()
            .scope,
        module
            .noalias_scope_declaration(ids[1])
            .unwrap()
            .unwrap()
            .scope
    );
    assert!(checked(&module, f).is_some());
    for metadata in [
        named.replace("!4 = !{", "!4 = distinct !{"),
        named.replace("!5 = !{", "!5 = distinct !{"),
        named.replace(
            "!4 = !{!\"scope\", !5, !\"description\"}",
            "!4 = !{!\"scope\", !5, !\"other\"}",
        ),
        named.replace(
            "!5 = !{!\"domain\"}",
            "!5 = !{!\"domain\", !\"description\"}",
        ),
    ] {
        let (module, f) = parse_with_metadata(&body, &metadata);
        assert_eq!(checked(&module, f), None);
    }
    // Distinct lists are immaterial when their sole scope is the same.
    let (module, f) = parse_with_metadata(&body, &format!("{META}!3 = distinct !{{!1}}\n"));
    assert!(checked(&module, f).is_some());
}

#[test]
fn groups_above_llvm_verifier_cutoff_are_checked_and_fresh_scopes_repair_clones() {
    let (mut module, f) = parse(&format!("entry:\n{}ret void", CALL.repeat(64)));
    assert!(checked(&module, f).is_some());
    let ids = calls(&module, f);
    let domain = module
        .add_alias_scope_domain(AliasScopeIdentity::SelfReference, None)
        .unwrap();
    for &id in ids.iter().skip(1) {
        let scope = module
            .add_alias_scope(AliasScopeIdentity::SelfReference, domain, None)
            .unwrap();
        module.set_noalias_scope_declaration(id, scope).unwrap();
    }
    assert_eq!(checked(&module, f), None);
}

#[cfg(debug_assertions)]
#[test]
fn handle_and_incomplete_schema_errors_are_readonly() {
    let (mut module, f) = parse(&format!("entry:\n{CALL}ret void"));
    let (foreign, other) = parse("entry:\n ret void");
    let before = format!("{module:?}");
    assert_eq!(
        module.noalias_scope_declaration_conflict(other),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    drop(foreign);
    let unused = module
        .add_function_signature("unused", Type::Void, false, true)
        .unwrap();
    assert_eq!(module.noalias_scope_declaration_conflict(unused), Ok(None));
    module.erase_function_declarations(&[unused]).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.noalias_scope_declaration_conflict(unused),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(module.noalias_scope_declaration_conflict(f), Ok(None));
    let source = format!("{DECL}define void @bad() {{\nentry:\n{CALL}ret void\n}}\n!0 = !{{}}\n");
    let bad = llvm_parse::parse_module_unverified(&source).unwrap();
    let f = bad
        .functions()
        .find(|(_, f)| !f.blocks().is_empty())
        .unwrap()
        .0;
    let before = format!("{bad:?}");
    assert_eq!(
        bad.noalias_scope_declaration_conflict(f),
        Err(IrError::InvalidNoAliasScopeDeclaration)
    );
    assert_eq!(format!("{bad:?}"), before);
}

#[test]
fn pinned_llvm_optional_verifier_cases_keep_their_expected_results() {
    let module = llvm_parse::parse_module(include_str!(
        "../fixtures/noalias_declaration_domination.ll"
    ))
    .unwrap();
    let mut results = vec![];
    for (id, function) in module.functions().filter(|(_, f)| !f.blocks().is_empty()) {
        results.push((
            module
                .name_str(function.value)
                .unwrap()
                .unwrap()
                .to_string(),
            checked(&module, id).is_some(),
        ));
    }
    assert_eq!(
        results,
        [
            ("test_single_scope01".into(), false),
            ("test_dom01".into(), false),
            ("test_dom02".into(), true),
            ("test_dom03".into(), true)
        ]
    );
}

fn reachable(edges: &[[usize; 2]; 3], removed: Option<usize>) -> [bool; 4] {
    let mut seen = [false; 4];
    let mut pending = vec![0];
    while let Some(block) = pending.pop() {
        if Some(block) == removed || seen[block] {
            continue;
        }
        seen[block] = true;
        if block < 3 {
            pending.extend(edges[block]);
        }
    }
    seen
}

#[test]
fn exhaustive_four_block_cfgs_match_an_independent_path_removal_oracle() {
    let mut cases = 0;
    for mut encoding in 0..729usize {
        let mut edges = [[0; 2]; 3];
        for pair in &mut edges {
            for target in pair {
                *target = 1 + encoding % 3;
                encoding /= 3;
            }
        }
        let live = reachable(&edges, None);
        for mask in 0..16usize {
            let mut module = Module::new();
            let intrinsic = module.declare_noalias_scope_intrinsic().unwrap();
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
            let callee = module.function(intrinsic).unwrap().value;
            let f = module.add_function("f");
            let condition = module.add_argument(f, Type::Integer(1), None).unwrap();
            let blocks: Vec<_> = (0..4)
                .map(|_| module.append_block(f, None).unwrap())
                .collect();
            let mut sites = vec![];
            for (index, &block) in blocks.iter().enumerate() {
                if mask & (1 << index) != 0 {
                    let id = module
                        .append_instruction_with_operands(
                            block,
                            Opcode::Call,
                            None,
                            InstructionData::Call(Some(CallProperties::new(
                                TypeRef::VOID,
                                vec![TypeRef::METADATA],
                            ))),
                            &[callee, argument],
                        )
                        .unwrap();
                    sites.push((index, id));
                }
                if index == 3 {
                    module
                        .append_instruction_with_operands(
                            block,
                            Opcode::Ret,
                            None,
                            InstructionData::Plain,
                            &[],
                        )
                        .unwrap();
                } else {
                    let a = module.block(blocks[edges[index][0]]).unwrap().value;
                    let b = module.block(blocks[edges[index][1]]).unwrap().value;
                    module
                        .append_instruction_with_operands(
                            block,
                            Opcode::Br,
                            None,
                            InstructionData::Plain,
                            &[condition, a, b],
                        )
                        .unwrap();
                }
            }
            module.verify().unwrap();
            let dominates =
                |a: usize, b: usize| !live[b] || live[a] && !reachable(&edges, Some(a))[b];
            let expected = sites
                .iter()
                .any(|&(a, _)| sites.iter().any(|&(b, _)| a != b && dominates(a, b)));
            let actual = module.noalias_scope_declaration_conflict(f).unwrap();
            assert_eq!(actual.is_some(), expected, "edges={edges:?}, mask={mask}");
            if let Some(conflict) = actual {
                let a = sites
                    .iter()
                    .find(|(_, id)| *id == conflict.dominator)
                    .unwrap()
                    .0;
                let b = sites
                    .iter()
                    .find(|(_, id)| *id == conflict.dominated)
                    .unwrap()
                    .0;
                assert_ne!(a, b);
                assert!(dominates(a, b));
                assert_eq!(conflict.scope, scope);
            }
            cases += 1;
        }
    }
    assert_eq!(cases, 11664);
}
