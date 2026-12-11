use llparse::llvm_ir::{
    FunctionSummary, FunctionTypeIdInfo, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags,
    GlobalValueIdentity, GlobalValueSummary, IrError, Module, SummaryAccess, SummaryAllocation,
    SummaryAllocationKind, SummaryCallsite, SummaryConstVirtualCall, SummaryDefinition, SummaryId,
    SummaryMemoryProfile, SummaryReference, SummaryTypeId, SummaryVirtualFunction,
};
use llparse::{llvm_parse, llvm_print};

fn global(origin: SummaryId, body: FunctionSummary) -> SummaryDefinition {
    SummaryDefinition::GlobalValue(GlobalValueSummary {
        identity: GlobalValueIdentity::Name(b"f".to_vec()),
        summaries: vec![GlobalSummary {
            module: origin,
            flags: GlobalSummaryFlags::default(),
            data: GlobalSummaryData::Function(body),
        }],
    })
}

fn function(module: &Module, id: SummaryId) -> &FunctionSummary {
    let Some(SummaryDefinition::GlobalValue(value)) = &module.summary_entry(id).unwrap().definition
    else {
        panic!()
    };
    let GlobalSummaryData::Function(body) = &value.summaries[0].data else {
        panic!()
    };
    body
}

fn source(extra: &str) -> String {
    format!(
        "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^1 = gv: (name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 0{extra})))\n^2 = typeid: (name: \"T\", summary: (typeTestRes: (kind: unsat, sizeM1BitWidth: 0)))\n^3 = typeidCompatibleVTable: (name: \"T\", summary: ((offset: 0, ^1)))\n"
    )
}

fn id(module: &mut Module, number: u64) -> SummaryId {
    module.summary_reference(number)
}

#[test]
fn native_type_and_memory_profile_data_need_no_source_field_trees() {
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
    let target = module.summary_reference(1);
    let vfunc = SummaryVirtualFunction {
        type_id: SummaryTypeId::Guid(u64::MAX),
        offset: u64::MAX,
    };
    let info = FunctionTypeIdInfo {
        type_tests: vec![SummaryTypeId::Guid(7)],
        type_test_assume_vcalls: vec![vfunc],
        type_checked_load_vcalls: vec![vfunc],
        type_test_assume_const_vcalls: vec![SummaryConstVirtualCall {
            function: vfunc,
            arguments: vec![0, u64::MAX],
        }],
        type_checked_load_const_vcalls: vec![SummaryConstVirtualCall {
            function: vfunc,
            arguments: vec![],
        }],
    };
    assert!(!info.is_empty());
    assert_eq!(info.type_ids().count(), 5);
    let allocation = SummaryAllocation {
        versions: vec![
            SummaryAllocationKind::None,
            SummaryAllocationKind::NotCold,
            SummaryAllocationKind::Cold,
            SummaryAllocationKind::Hot,
        ],
        contexts: vec![SummaryMemoryProfile {
            kind: SummaryAllocationKind::Hot,
            stack_ids: vec![0, u64::MAX, 0],
        }],
    };
    let body = FunctionSummary {
        type_id_info: Some(Box::new(info.clone())),
        allocations: vec![allocation.clone()],
        callsites: vec![
            SummaryCallsite {
                callee: Some(SummaryReference {
                    target,
                    access: SummaryAccess::ReadOnly,
                }),
                clones: vec![0, u32::MAX],
                stack_ids: vec![5, 6],
            },
            SummaryCallsite {
                callee: None,
                clones: vec![1],
                stack_ids: vec![u64::MAX],
            },
        ],
        ..Default::default()
    };
    module.define_summary(1, global(origin, body)).unwrap();
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("versions: (none, notcold, cold, hot)"));
    assert!(output.contains("callee: null, clones: (1)"));
    assert!(output.contains("callee: readonly ^1, clones: (0, 4294967295)"));
    assert!(!output.contains("args: ()"));
    let mut reparsed = llvm_parse::parse_module(&output).unwrap();
    let target = id(&mut reparsed, 1);
    assert_eq!(
        function(&reparsed, target).type_id_info.as_deref(),
        Some(&info)
    );
    assert_eq!(function(&reparsed, target).allocations, [allocation]);
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
}

#[test]
fn type_identity_references_keep_their_kinds_through_forward_resolution_and_edits() {
    let source = source(
        ", typeIdInfo: (typeTests: (^2, 18446744073709551616, ^3), typeTestAssumeVCalls: (vFuncId: (^2, offset: 1)), typeCheckedLoadVCalls: (vFuncId: (guid: 9, offset: 2)), typeTestAssumeConstVCalls: ((vFuncId: (^3, offset: 3), args: (4, 18446744073709551616))), typeCheckedLoadConstVCalls: ((vFuncId: (^2, offset: 4))))",
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let target = id(&mut module, 1);
    let ty = id(&mut module, 2);
    let compatible = id(&mut module, 3);
    let info = function(&module, target).type_id_info.as_deref().unwrap();
    assert_eq!(
        info.type_tests,
        [
            SummaryTypeId::Reference(ty),
            SummaryTypeId::Guid(u64::MAX),
            SummaryTypeId::Reference(compatible)
        ]
    );
    assert_eq!(
        info.type_test_assume_const_vcalls[0].arguments,
        [4, u64::MAX]
    );
    assert_eq!(info.type_ids().count(), 7);
    let output = llvm_print::print_module(&module).unwrap();
    let items = module.items().to_vec();
    assert_eq!(
        module.set_summary_definition(ty, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(
        module.set_summary_definition(compatible, SummaryDefinition::BlockCount(0)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(module.items(), items);
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    assert!(
        llvm_parse::parse_module(source.replace(
            "^2 = typeid: (name: \"T\", summary: (typeTestRes: (kind: unsat, sizeM1BitWidth: 0)))",
            "^2 = flags: 0"
        ))
        .is_err()
    );
}

#[cfg(debug_assertions)]
#[test]
fn every_type_identity_position_rejects_foreign_targets_before_publication() {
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
    let foreign = other.summary_reference(2);
    let vfunc = SummaryVirtualFunction {
        type_id: SummaryTypeId::Reference(foreign),
        offset: 0,
    };
    let call = SummaryConstVirtualCall {
        function: vfunc,
        arguments: vec![],
    };
    for info in [
        FunctionTypeIdInfo {
            type_tests: vec![SummaryTypeId::Reference(foreign)],
            ..Default::default()
        },
        FunctionTypeIdInfo {
            type_test_assume_vcalls: vec![vfunc],
            ..Default::default()
        },
        FunctionTypeIdInfo {
            type_checked_load_vcalls: vec![vfunc],
            ..Default::default()
        },
        FunctionTypeIdInfo {
            type_test_assume_const_vcalls: vec![call.clone()],
            ..Default::default()
        },
        FunctionTypeIdInfo {
            type_checked_load_const_vcalls: vec![call],
            ..Default::default()
        },
    ] {
        assert_eq!(
            module.define_summary(
                1,
                global(
                    origin,
                    FunctionSummary {
                        type_id_info: Some(Box::new(info)),
                        ..Default::default()
                    }
                )
            ),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(module.summary_entries().count(), 1);
        assert_eq!(module.items().len(), 1);
    }
    assert_eq!(
        module.define_summary(
            1,
            global(
                origin,
                FunctionSummary {
                    callsites: vec![SummaryCallsite {
                        callee: Some(SummaryReference::new(foreign)),
                        clones: vec![0],
                        stack_ids: vec![1]
                    }],
                    ..Default::default()
                }
            )
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.summary_entries().count(), 1);
}

#[test]
fn incomplete_native_profile_lists_are_rejected_without_changing_installed_data() {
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
    let target = module
        .define_summary(1, global(origin, FunctionSummary::default()))
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let valid_context = SummaryMemoryProfile {
        kind: SummaryAllocationKind::Cold,
        stack_ids: vec![1],
    };
    for allocation in [
        SummaryAllocation {
            versions: vec![],
            contexts: vec![valid_context.clone()],
        },
        SummaryAllocation {
            versions: vec![SummaryAllocationKind::None],
            contexts: vec![],
        },
        SummaryAllocation {
            versions: vec![SummaryAllocationKind::None],
            contexts: vec![SummaryMemoryProfile {
                kind: SummaryAllocationKind::Hot,
                stack_ids: vec![],
            }],
        },
    ] {
        assert_eq!(
            module.set_summary_definition(
                target,
                global(
                    origin,
                    FunctionSummary {
                        allocations: vec![allocation],
                        ..Default::default()
                    }
                )
            ),
            Err(IrError::InvalidSummary)
        );
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
    for callsite in [
        SummaryCallsite {
            callee: None,
            clones: vec![],
            stack_ids: vec![1],
        },
        SummaryCallsite {
            callee: None,
            clones: vec![0],
            stack_ids: vec![],
        },
    ] {
        assert_eq!(
            module.set_summary_definition(
                target,
                global(
                    origin,
                    FunctionSummary {
                        callsites: vec![callsite],
                        ..Default::default()
                    }
                )
            ),
            Err(IrError::InvalidSummary)
        );
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
}

#[test]
fn nested_source_schemas_reject_invalid_fields_shapes_and_value_kinds() {
    for extra in [
        ", typeIdInfo: ()",
        ", typeIdInfo: (unknown: (1))",
        ", typeIdInfo: (typeTests: ())",
        ", typeIdInfo: (typeTests: (guid: 1))",
        ", typeIdInfo: (typeTests: (readonly ^2))",
        ", typeIdInfo: (typeTests: (^1))",
        ", typeIdInfo: (typeTestAssumeVCalls: (bogus: (^2, offset: 0)))",
        ", typeIdInfo: (typeTestAssumeVCalls: (vFuncId: (^2, offset: -1)))",
        ", typeIdInfo: (typeTestAssumeVCalls: (vFuncId: (1, offset: 0)))",
        ", typeIdInfo: (typeTestAssumeConstVCalls: ((vFuncId: (^2, offset: 0), args: ())))",
        ", typeIdInfo: (typeCheckedLoadConstVCalls: ((vFuncId: (^2, offset: 0), args: (-1))))",
        ", allocs: ()",
        ", allocs: ((versions: (), memProf: ((type: cold, stackIds: (1)))))",
        ", allocs: ((versions: (unknown), memProf: ((type: cold, stackIds: (1)))))",
        ", allocs: ((versions: (none), memProf: ()))",
        ", allocs: ((versions: (none), memProf: ((type: cold, stackIds: ()))))",
        ", allocs: ((versions: (none), memProf: ((type: hot, stackIds: (-1)))))",
        ", allocs: ((versions: (none), memProf: ((type: hot, stackIds: (1), extra: 2))))",
        ", callsites: ()",
        ", callsites: ((callee: null, clones: (), stackIds: (1)))",
        ", callsites: ((callee: ^2, clones: (0), stackIds: (1)))",
        ", callsites: ((callee: null, clones: (4294967296), stackIds: (1)))",
        ", callsites: ((callee: null, clones: (-1), stackIds: (1)))",
        ", callsites: ((callee: null, clones: (0), stackIds: ()))",
        ", callsites: ((callee: null, clones: (0), stackIds: (1), extra: 0))",
    ] {
        let error = llvm_parse::parse_module(source(extra)).unwrap_err();
        // The callsite's forward target becomes known to be a type-ID at its
        // definition; local shape errors are reported on the function itself.
        let expected_line = if extra.contains("callee: ^2") { 3 } else { 2 };
        assert_eq!(error.line, expected_line, "{extra}: {error}");
    }
}

#[test]
fn callsite_forward_links_are_checked_when_published_and_when_edited() {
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
    let callee = module.summary_reference(2);
    module
        .define_summary(
            1,
            global(
                origin,
                FunctionSummary {
                    callsites: vec![SummaryCallsite {
                        callee: Some(SummaryReference::new(callee)),
                        clones: vec![0],
                        stack_ids: vec![1],
                    }],
                    ..Default::default()
                },
            ),
        )
        .unwrap();
    assert_eq!(
        module.define_summary(2, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(callee).unwrap().definition.is_none());
    module
        .define_summary(2, global(origin, FunctionSummary::default()))
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_summary_definition(callee, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.verify().unwrap();
}

#[test]
fn repeated_type_lists_and_unsigned_profile_values_normalize_semantically() {
    let mut module = llvm_parse::parse_module(source(", typeIdInfo: (typeTests: (1), typeTests: (2)), typeIdInfo: (typeTests: (^2)), allocs: ((versions: (cold), memProf: ((type: cold, stackIds: (18446744073709551616, 5)))))")).unwrap();
    let target = id(&mut module, 1);
    let ty = id(&mut module, 2);
    let body = function(&module, target);
    assert_eq!(
        body.type_id_info.as_deref().unwrap().type_tests,
        [
            SummaryTypeId::Guid(1),
            SummaryTypeId::Guid(2),
            SummaryTypeId::Reference(ty)
        ]
    );
    assert_eq!(body.allocations[0].contexts[0].stack_ids, [u64::MAX, 5]);
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(output.matches("typeIdInfo:").count(), 1);
    assert_eq!(output.matches("typeTests:").count(), 1);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}
