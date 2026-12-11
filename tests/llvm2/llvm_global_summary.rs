use llparse::llvm_ir::{
    FunctionSummary, FunctionSummaryFlags, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags,
    GlobalValueIdentity, GlobalValueSummary, IrError, Linkage, Module, SummaryAccess, SummaryCall,
    SummaryCallFrequency, SummaryCallHotness, SummaryCallProfile, SummaryDefinition, SummaryId,
    SummaryReference, SummaryVTableFunction, VariableSummary, VariableSummaryFlags, Visibility,
};
use llparse::{llvm_parse, llvm_print};

fn global(module: SummaryId, data: GlobalSummaryData) -> SummaryDefinition {
    SummaryDefinition::GlobalValue(GlobalValueSummary {
        identity: GlobalValueIdentity::Guid(42),
        summaries: vec![GlobalSummary {
            module,
            flags: GlobalSummaryFlags::default(),
            data,
        }],
    })
}

fn definition(module: &Module, id: SummaryId) -> &SummaryDefinition {
    module
        .summary_entry(id)
        .unwrap()
        .definition
        .as_ref()
        .unwrap()
}

#[test]
fn native_global_summaries_link_forward_cycles_calls_aliases_and_vtables() {
    let mut module = Module::new();
    let origin = module.summary_reference(0);
    let function = module.summary_reference(1);
    let variable = module.summary_reference(2);
    let alias = module.summary_reference(3);
    let external = module.summary_reference(4);
    let function_data = GlobalSummaryData::Function(FunctionSummary {
        instruction_count: u32::MAX,
        flags: FunctionSummaryFlags {
            no_recurse: true,
            return_does_not_alias: true,
            no_unwind: true,
            ..Default::default()
        },
        calls: vec![
            SummaryCall {
                callee: SummaryReference::new(external),
                profile: SummaryCallProfile::Hotness(SummaryCallHotness::Critical),
                tail: true,
            },
            SummaryCall {
                callee: SummaryReference::new(function),
                profile: SummaryCallProfile::RelativeBlockFrequency(
                    SummaryCallFrequency::new(SummaryCallFrequency::MAX).unwrap(),
                ),
                tail: false,
            },
        ],
        references: vec![SummaryReference {
            target: variable,
            access: SummaryAccess::ReadOnly,
        }],
        ..Default::default()
    });
    let mut function_definition = global(origin, function_data);
    let SummaryDefinition::GlobalValue(value) = &mut function_definition else {
        panic!()
    };
    value.identity = GlobalValueIdentity::Name(b"f\xff\0".to_vec());
    value.summaries[0].flags = GlobalSummaryFlags {
        linkage: Linkage::WeakOdr,
        visibility: Visibility::Hidden,
        not_eligible_to_import: true,
        live: true,
        dso_local: true,
        can_auto_hide: true,
    };
    module
        .define_summary(1, function_definition.clone())
        .unwrap();
    module
        .define_summary(
            2,
            global(
                origin,
                GlobalSummaryData::Variable(VariableSummary {
                    flags: VariableSummaryFlags {
                        read_only: true,
                        write_only: true,
                        constant: true,
                        vcall_visibility: true,
                    },
                    references: vec![SummaryReference {
                        target: function,
                        access: SummaryAccess::WriteOnly,
                    }],
                    vtable_functions: vec![SummaryVTableFunction {
                        function: SummaryReference::new(function),
                        offset: u64::MAX,
                    }],
                }),
            ),
        )
        .unwrap();
    module
        .define_summary(
            3,
            global(
                origin,
                GlobalSummaryData::Alias {
                    aliasee: Some(SummaryReference::new(variable)),
                },
            ),
        )
        .unwrap();
    module
        .define_summary(
            4,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Guid(u64::MAX),
                summaries: vec![],
            }),
        )
        .unwrap();
    module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: b"a.bc".to_vec(),
                hash: [0; 5],
            },
        )
        .unwrap();
    assert_eq!(module.summary_reference(3), alias);
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("refs: (readonly ^2)"));
    assert!(output.contains("hotness: critical, tail: 1"));
    assert!(output.contains("relbf: 268435455"));
    assert!(output.contains("aliasee: ^2"));
    assert!(output.contains("vTableFuncs: ((virtFunc: ^1, offset: 18446744073709551615))"));
    assert_eq!(definition(&module, function), &function_definition);
    let reparsed = llvm_parse::parse_module(&output).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
    let SummaryDefinition::GlobalValue(parsed) = definition(
        &reparsed,
        reparsed
            .summary_entries()
            .find(|(_, e)| e.number == 1)
            .unwrap()
            .0,
    ) else {
        panic!()
    };
    let SummaryDefinition::GlobalValue(expected) = &function_definition else {
        panic!()
    };
    assert_eq!(parsed.identity, expected.identity);
    assert_eq!(parsed.summaries[0].flags, expected.summaries[0].flags);
}

#[test]
fn defining_wrong_forward_kinds_and_editing_incoming_references_are_atomic() {
    let mut module = Module::new();
    let origin = module.summary_reference(0);
    let target = module.summary_reference(2);
    let function = module
        .define_summary(
            1,
            global(
                origin,
                GlobalSummaryData::Function(FunctionSummary {
                    calls: vec![SummaryCall {
                        callee: SummaryReference::new(target),
                        profile: SummaryCallProfile::Hotness(SummaryCallHotness::Unknown),
                        tail: false,
                    }],
                    ..Default::default()
                }),
            ),
        )
        .unwrap();
    let items = module.items().to_vec();
    assert_eq!(
        module.define_summary(2, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(target).unwrap().definition.is_none());
    assert_eq!(module.items(), items);
    assert_eq!(
        module.define_summary(0, SummaryDefinition::BlockCount(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(origin).unwrap().definition.is_none());
    assert_eq!(module.items(), items);
    assert_eq!(module.verify(), Err(IrError::InvalidSummary));
    module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: vec![],
                hash: [0; 5],
            },
        )
        .unwrap();
    module
        .define_summary(
            2,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Name(b"external".to_vec()),
                summaries: vec![],
            }),
        )
        .unwrap();
    module.verify().unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let old_target = definition(&module, target).clone();
    assert_eq!(
        module.set_summary_definition(target, SummaryDefinition::Flags(1)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(
        module.set_summary_definition(origin, SummaryDefinition::Flags(1)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(definition(&module, target), &old_target);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    // A valid edit retains the function's handle and all existing target links.
    let mut edited = definition(&module, function).clone();
    let SummaryDefinition::GlobalValue(value) = &mut edited else {
        panic!()
    };
    let GlobalSummaryData::Function(body) = &mut value.summaries[0].data else {
        panic!()
    };
    body.instruction_count = 99;
    module.set_summary_definition(function, edited).unwrap();
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("insts: 99")
    );
}

#[test]
fn aliases_require_a_definition_in_the_same_module_after_edits() {
    let mut module = Module::new();
    let first = module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: b"a".to_vec(),
                hash: [0; 5],
            },
        )
        .unwrap();
    let second = module
        .define_summary(
            1,
            SummaryDefinition::Module {
                path: b"b".to_vec(),
                hash: [0; 5],
            },
        )
        .unwrap();
    let target = module
        .define_summary(
            2,
            global(
                first,
                GlobalSummaryData::Variable(VariableSummary::default()),
            ),
        )
        .unwrap();
    module
        .define_summary(
            3,
            global(
                first,
                GlobalSummaryData::Alias {
                    aliasee: Some(SummaryReference::new(target)),
                },
            ),
        )
        .unwrap();
    let moved = global(
        second,
        GlobalSummaryData::Function(FunctionSummary::default()),
    );
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_summary_definition(target, moved.clone()),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    // Different summary handles for the same path identify the same module.
    module
        .set_summary_definition(
            second,
            SummaryDefinition::Module {
                path: b"a".to_vec(),
                hash: [1; 5],
            },
        )
        .unwrap();
    module.set_summary_definition(target, moved).unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_summary_definition(
            second,
            SummaryDefinition::Module {
                path: b"b".to_vec(),
                hash: [0; 5]
            }
        ),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    assert_eq!(
        module.set_summary_definition(
            target,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Guid(42),
                summaries: vec![]
            })
        ),
        Err(IrError::InvalidSummary)
    );
    module.verify().unwrap();
}

#[cfg(debug_assertions)]
#[test]
fn native_global_edges_reject_foreign_handles_without_allocating_entries() {
    let mut module = Module::new();
    let origin = module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: vec![],
                hash: [0; 5],
            },
        )
        .unwrap();
    let mut other = Module::new();
    let foreign = other.summary_reference(0);
    let reference = SummaryReference::new(foreign);
    for data in [
        GlobalSummaryData::Function(FunctionSummary {
            references: vec![reference],
            ..Default::default()
        }),
        GlobalSummaryData::Function(FunctionSummary {
            calls: vec![SummaryCall {
                callee: reference,
                profile: SummaryCallProfile::Hotness(SummaryCallHotness::Cold),
                tail: false,
            }],
            ..Default::default()
        }),
        GlobalSummaryData::Variable(VariableSummary {
            references: vec![reference],
            ..Default::default()
        }),
        GlobalSummaryData::Variable(VariableSummary {
            vtable_functions: vec![SummaryVTableFunction {
                function: reference,
                offset: 0,
            }],
            ..Default::default()
        }),
        GlobalSummaryData::Alias {
            aliasee: Some(reference),
        },
    ] {
        assert_eq!(
            module.define_summary(7, global(origin, data)),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(module.summary_entries().count(), 1);
        assert_eq!(module.items().len(), 1);
    }
}

#[test]
fn global_source_schemas_reject_unknown_fields_wrong_shapes_and_edge_conflicts() {
    for body in [
        "(module: ^0)",
        "(name: \"f\", guid: 1)",
        "(guid: -1)",
        "(name: 1)",
        "(name: \"f\", summaries: ())",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external))))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: typo), insts: 1)))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (visibility: typo), insts: 1)))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: -1)))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 4294967296)))",
        "(name: \"f\", summaries: (variable: (module: ^0, flags: (linkage: external))))",
        "(name: \"f\", summaries: (variable: (module: ^0, flags: (linkage: external), varFlags: (typo: 1))))",
        "(name: \"f\", summaries: (alias: (module: ^0, flags: (linkage: external))))",
        "(name: \"f\", summaries: (alias: (module: ^0, flags: (linkage: external), aliasee: ^2)))",
        "(name: \"f\", summaries: (function: (module: ^2, flags: (linkage: external), insts: 1)))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, calls: ((callee: ^1, hotness: hot, relbf: 1)))))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, calls: ((callee: ^1, hotness: typo)))))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, calls: ((callee: ^2)))))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, refs: (^2))))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, refs: ())))",
        "(name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, typo: ())))",
    ] {
        let source = format!(
            "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^2 = flags: 0\n^1 = gv: {body}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
    }
}

#[test]
fn source_flags_and_profiles_are_normalized_without_losing_nonzero_values() {
    let source = "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^1 = gv: (guid: 18446744073709551616, summaries: (function: (module: ^0, flags: (live: 2, linkage: external, visibility: protected), insts: 1, funcFlags: (noInline: 2), calls: ((callee: ^1, hotness: hot, relbf: 0, tail: 3), (callee: ^1, hotness: unknown, relbf: 268435463)))))\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("guid: 18446744073709551615"));
    assert!(output.contains("visibility: protected, live: 1"));
    assert!(output.contains("noInline: 1"));
    assert!(output.contains("(callee: ^1, hotness: hot, tail: 1), (callee: ^1, relbf: 7)"));
    let reparsed = llvm_parse::parse_module(&output).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
}

#[test]
fn call_frequency_native_limits_and_source_storage_match_llvm() {
    assert_eq!(SummaryCallFrequency::SCALE_SHIFT, 8);
    assert!(SummaryCallFrequency::new(1 << 28).is_none());
    assert!(SummaryCallFrequency::new(u32::MAX).is_none());
    assert_eq!(SummaryCallFrequency::new(256).unwrap().scaled_value(), 256);
    let source = "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^1 = gv: (name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 1, calls: ((callee: ^1, relbf: 4294967295)))))\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("relbf: 268435455"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    assert!(llvm_parse::parse_module(source.replace("4294967295", "4294967296")).is_err());
}

#[test]
fn distributed_aliases_retain_explicit_absence_without_inventing_a_target() {
    let mut module = Module::new();
    let origin = module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: b"distributed.bc".to_vec(),
                hash: [0; 5],
            },
        )
        .unwrap();
    let alias = module
        .define_summary(
            1,
            global(origin, GlobalSummaryData::Alias { aliasee: None }),
        )
        .unwrap();
    module.verify().unwrap();
    assert_eq!(module.summary_entries().count(), 2);
    let Some(SummaryDefinition::GlobalValue(value)) =
        &module.summary_entry(alias).unwrap().definition
    else {
        panic!()
    };
    assert_eq!(
        value.summaries[0].data,
        GlobalSummaryData::Alias { aliasee: None }
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("alias: (module: ^0, flags: (linkage: external), aliasee: null)"));
    let reparsed = llvm_parse::parse_module(&output).unwrap();
    assert_eq!(reparsed.summary_entries().count(), 2);
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
}

#[cfg(debug_assertions)]
#[test]
fn alias_target_edits_distinguish_absent_from_unresolved_and_validate_present_targets() {
    let mut module = Module::new();
    let origin = module
        .define_summary(
            0,
            SummaryDefinition::Module {
                path: b"a".to_vec(),
                hash: [0; 5],
            },
        )
        .unwrap();
    let alias = module
        .define_summary(
            1,
            global(origin, GlobalSummaryData::Alias { aliasee: None }),
        )
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let mut other = Module::new();
    let foreign = other.summary_reference(0);
    for (target, error) in [
        (origin, IrError::InvalidSummary),
        (foreign, IrError::ForeignHandle),
    ] {
        assert_eq!(
            module.set_summary_definition(
                alias,
                global(
                    origin,
                    GlobalSummaryData::Alias {
                        aliasee: Some(SummaryReference::new(target))
                    }
                )
            ),
            Err(error)
        );
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
    let target = module.summary_reference(2);
    let present = global(
        origin,
        GlobalSummaryData::Alias {
            aliasee: Some(SummaryReference::new(target)),
        },
    );
    module
        .set_summary_definition(alias, present.clone())
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidSummary));
    assert_eq!(
        module.define_summary(2, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(target).unwrap().definition.is_none());
    module
        .define_summary(
            2,
            global(
                origin,
                GlobalSummaryData::Variable(VariableSummary::default()),
            ),
        )
        .unwrap();
    module.verify().unwrap();
    let items = module.items().to_vec();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("aliasee: ^2"));
    assert_eq!(
        module.set_summary_definition(target, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    module
        .set_summary_definition(
            alias,
            global(origin, GlobalSummaryData::Alias { aliasee: None }),
        )
        .unwrap();
    module
        .set_summary_definition(target, SummaryDefinition::Flags(0))
        .unwrap();
    let absent = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_summary_definition(alias, present),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), absent);
    assert_eq!(module.items(), items);
    module.verify().unwrap();
}

#[test]
fn null_alias_source_is_an_explicit_unqualified_omission_with_a_checked_module() {
    let source = "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^1 = gv: (name: \"a\", summaries: (alias: (module: ^0, flags: (linkage: external), aliasee: null)))\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.summary_entries().count(), 2);
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    for invalid in [
        "readonly null",
        "writeonly null",
        "null ^2",
        "null extra",
        "nil",
    ] {
        assert!(
            llvm_parse::parse_module(
                source.replace("aliasee: null", &format!("aliasee: {invalid}"))
            )
            .is_err(),
            "{invalid}"
        );
    }
    assert!(llvm_parse::parse_module(source.replace("module: ^0", "module: ^1")).is_err());
    assert!(
        llvm_parse::parse_module(source.replace(
            "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))",
            "^0 = flags: 0"
        ))
        .is_err()
    );
    assert!(llvm_parse::parse_module(source.replace(", aliasee: null", "")).is_err());
}
