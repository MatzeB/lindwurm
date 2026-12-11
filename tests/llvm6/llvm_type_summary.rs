use llparse::llvm_ir::{
    ArgumentResolution, ArgumentResolutionKind, CompatibleVTable, CompatibleVTableSummary,
    DevirtualizationKind, DevirtualizationResolution, FunctionSummary, FunctionTypeIdInfo,
    GlobalSummary, GlobalSummaryData, GlobalSummaryFlags, GlobalValueIdentity, GlobalValueSummary,
    IrError, Module, SummaryAccess, SummaryDefinition, SummaryId, SummaryReference, SummaryTypeId,
    TypeIdSummary, TypeTestKind, TypeTestResolution,
};
use llparse::{llvm_parse, llvm_print};
use std::collections::BTreeMap;

fn type_id_source(resolution: &str) -> String {
    format!("; type summary\n^0 = typeid: (name: \"T\", summary: ({resolution}))\n")
}

#[test]
fn native_type_resolutions_cover_every_kind_and_preserve_all_payload_fields() {
    let mut module = Module::new();
    let mut expected = Vec::new();
    for (number, kind) in [
        TypeTestKind::Unknown,
        TypeTestKind::Unsatisfiable,
        TypeTestKind::ByteArray,
        TypeTestKind::Inline,
        TypeTestKind::Single,
        TypeTestKind::AllOnes,
    ]
    .into_iter()
    .enumerate()
    {
        let mut devirtualizations = BTreeMap::new();
        for (offset, kind) in [
            (24, DevirtualizationKind::Indirect),
            (8, DevirtualizationKind::SingleImplementation),
            (16, DevirtualizationKind::BranchFunnel),
        ] {
            let mut by_arguments = BTreeMap::new();
            for (index, kind) in [
                ArgumentResolutionKind::Indirect,
                ArgumentResolutionKind::UniformReturnValue,
                ArgumentResolutionKind::UniqueReturnValue,
                ArgumentResolutionKind::VirtualConstantPropagation,
            ]
            .into_iter()
            .enumerate()
            {
                by_arguments.insert(
                    vec![index as u64, u64::MAX],
                    ArgumentResolution {
                        kind,
                        info: u64::MAX,
                        byte: u32::MAX,
                        bit: u32::MAX,
                    },
                );
            }
            by_arguments.insert(vec![], ArgumentResolution::default());
            devirtualizations.insert(
                offset,
                DevirtualizationResolution {
                    kind,
                    single_implementation: b"impl\"\\\xff\0".to_vec(),
                    by_arguments,
                },
            );
        }
        let value = TypeIdSummary {
            name: vec![b'T', number as u8, 0xff, 0],
            type_test: TypeTestResolution {
                kind,
                size_minus_one_bit_width: u32::MAX,
                alignment_log2: u64::MAX,
                size_minus_one: u64::MAX,
                bit_mask: u8::MAX,
                inline_bits: u64::MAX,
            },
            devirtualizations,
        };
        module
            .define_summary(number as u64, SummaryDefinition::TypeId(value.clone()))
            .unwrap();
        expected.push(value);
    }
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("bitMask: 255"));
    assert!(output.contains("args: ()"));
    assert!(output.contains("sizeM1BitWidth: 4294967295"));
    let reparsed = llvm_parse::parse_module(&output).unwrap();
    let actual: Vec<_> = reparsed
        .summary_entries()
        .map(|(_, entry)| {
            let Some(SummaryDefinition::TypeId(value)) = &entry.definition else {
                panic!()
            };
            value.clone()
        })
        .collect();
    assert_eq!(actual, expected);
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
}

#[test]
fn resolution_maps_normalize_duplicate_keys_and_sort_by_semantic_key() {
    let source = type_id_source(
        "typeTestRes: (kind: inline, sizeM1BitWidth: 0, bitMask: 1, bitMask: 2), wpdResolutions: ((offset: 16, wpdRes: (kind: singleImpl, singleImplName: \"old\")), (offset: 0, wpdRes: (kind: indir, resByArg: (args: (9), byArg: (kind: uniformRetVal, info: 1), args: (1), byArg: (kind: uniqueRetVal, info: 1), args: (9), byArg: (kind: virtualConstProp, info: 2)))), (offset: 16, wpdRes: (kind: branchFunnel)))",
    );
    let module = llvm_parse::parse_module(&source).unwrap();
    let Some(SummaryDefinition::TypeId(value)) =
        &module.summary_entries().next().unwrap().1.definition
    else {
        panic!()
    };
    assert_eq!(value.type_test.bit_mask, 2);
    assert_eq!(
        value.devirtualizations.keys().copied().collect::<Vec<_>>(),
        [0, 16]
    );
    assert_eq!(
        value.devirtualizations[&16].kind,
        DevirtualizationKind::BranchFunnel
    );
    assert!(
        value.devirtualizations[&16]
            .single_implementation
            .is_empty()
    );
    let arguments = &value.devirtualizations[&0].by_arguments;
    assert_eq!(
        arguments.keys().cloned().collect::<Vec<_>>(),
        [vec![1], vec![9]]
    );
    assert_eq!(
        arguments[&vec![9]].kind,
        ArgumentResolutionKind::VirtualConstantPropagation
    );
    assert_eq!(arguments[&vec![9]].info, 2);
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(output.matches("offset: 16").count(), 1);
    assert!(!output.contains("old"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn type_source_schemas_reject_unknown_fields_bad_widths_and_malformed_argument_pairs() {
    for resolution in [
        "",
        "typeTestRes: ()",
        "typeTestRes: (kind: invalid, sizeM1BitWidth: 0)",
        "typeTestRes: (kind: unknown)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: -1)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 4294967296)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0, bitMask: 256)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0, alignLog2: -1)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0, typo: 0)",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ()",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), extra: ()",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: -1, wpdRes: (kind: indir)))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: invalid)))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, singleImplName: 1)))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, typo: 1)))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, resByArg: (args: (1)))))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, resByArg: (args: (-1), byArg: (kind: indir)))))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, resByArg: (args: (1), byArg: (kind: invalid)))))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, resByArg: (args: (1), byArg: (kind: indir, byte: 4294967296)))))",
        "typeTestRes: (kind: unknown, sizeM1BitWidth: 0), wpdResolutions: ((offset: 0, wpdRes: (kind: indir, resByArg: (args: (1), byArg: (kind: indir, bit: -1)))))",
    ] {
        let error = llvm_parse::parse_module(type_id_source(resolution)).unwrap_err();
        assert_eq!(error.line, 2, "{resolution}: {error}");
    }
    for invalid in [
        "()",
        "(summary: (), name: \"T\")",
        "(name: 0, summary: ())",
        "(name: \"T\")",
    ] {
        assert!(llvm_parse::parse_module(format!("^0 = typeid: {invalid}\n")).is_err());
    }
}

fn function(origin: SummaryId, type_id: SummaryId) -> SummaryDefinition {
    SummaryDefinition::GlobalValue(GlobalValueSummary {
        identity: GlobalValueIdentity::Guid(1),
        summaries: vec![GlobalSummary {
            module: origin,
            flags: GlobalSummaryFlags::default(),
            data: GlobalSummaryData::Function(FunctionSummary {
                type_id_info: Some(Box::new(FunctionTypeIdInfo {
                    type_tests: vec![SummaryTypeId::Reference(type_id)],
                    ..Default::default()
                })),
                ..Default::default()
            }),
        }],
    })
}

#[test]
fn compatible_vtables_link_cycles_and_forward_targets_and_guard_native_edits() {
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
    let compatible = module.summary_reference(2);
    let target = module.summary_reference(3);
    let caller = module
        .define_summary(1, function(origin, compatible))
        .unwrap();
    let value = CompatibleVTableSummary {
        name: b"T\0\xff".to_vec(),
        vtables: vec![
            CompatibleVTable {
                address_point_offset: u64::MAX,
                vtable: SummaryReference {
                    target: caller,
                    access: SummaryAccess::ReadOnly,
                },
            },
            CompatibleVTable {
                address_point_offset: 0,
                vtable: SummaryReference {
                    target,
                    access: SummaryAccess::WriteOnly,
                },
            },
            CompatibleVTable {
                address_point_offset: 0,
                vtable: SummaryReference::new(target),
            },
        ],
    };
    module
        .define_summary(2, SummaryDefinition::CompatibleVTable(value))
        .unwrap();
    let items = module.items().to_vec();
    assert_eq!(
        module.define_summary(3, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(target).unwrap().definition.is_none());
    assert_eq!(module.items(), items);
    module
        .define_summary(
            3,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Guid(3),
                summaries: vec![],
            }),
        )
        .unwrap();
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("offset: 18446744073709551615, readonly ^1"));
    assert!(output.contains("(offset: 0, writeonly ^3), (offset: 0, ^3)"));
    assert_eq!(
        module.set_summary_definition(target, SummaryDefinition::TypeId(TypeIdSummary::default())),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(
        module.set_summary_definition(compatible, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    // Detaching vtables retains the type identity referenced by the function.
    module
        .set_summary_definition(
            compatible,
            SummaryDefinition::CompatibleVTable(CompatibleVTableSummary::default()),
        )
        .unwrap();
    module
        .set_summary_definition(target, SummaryDefinition::Flags(0))
        .unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[cfg(debug_assertions)]
#[test]
fn compatible_vtables_reject_foreign_references_before_allocating_entries() {
    let mut module = Module::new();
    let mut other = Module::new();
    let foreign = other.summary_reference(0);
    assert_eq!(
        module.define_summary(
            0,
            SummaryDefinition::CompatibleVTable(CompatibleVTableSummary {
                name: vec![],
                vtables: vec![CompatibleVTable {
                    address_point_offset: 0,
                    vtable: SummaryReference::new(foreign)
                }]
            })
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.summary_entries().count(), 0);
    assert!(module.items().is_empty());
}

#[test]
fn compatible_source_checks_shape_numeric_fields_and_reference_classes() {
    for body in [
        "()",
        "(name: 0, summary: ())",
        "(name: \"T\")",
        "(name: \"T\", summary: ((^1, offset: 0)))",
        "(name: \"T\", summary: ((offset: -1, ^1)))",
        "(name: \"T\", summary: ((offset: 0, null)))",
        "(name: \"T\", summary: ((offset: 0, ^0)))",
        "(name: \"T\", summary: ((offset: 0, ^9)))",
        "(name: \"T\", summary: ((offset: 0, readonly writeonly ^1)))",
        "(name: \"T\", summary: ((offset: 0, ^1, extra: 1)))",
    ] {
        let source =
            format!("^0 = flags: 0\n^1 = gv: (name: \"v\")\n^2 = typeidCompatibleVTable: {body}\n");
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
    }
}

#[test]
fn native_resolution_edits_keep_summary_identity_and_roundtrip_defaults() {
    let mut module = Module::new();
    let handle = module
        .define_summary(9, SummaryDefinition::TypeId(TypeIdSummary::default()))
        .unwrap();
    let items = module.items().to_vec();
    let mut value = TypeIdSummary {
        name: b"renamed".to_vec(),
        ..Default::default()
    };
    value.devirtualizations.insert(
        0,
        DevirtualizationResolution {
            kind: DevirtualizationKind::SingleImplementation,
            single_implementation: b"impl".to_vec(),
            by_arguments: BTreeMap::from([(
                vec![],
                ArgumentResolution {
                    kind: ArgumentResolutionKind::UniformReturnValue,
                    info: 0,
                    ..Default::default()
                },
            )]),
        },
    );
    module
        .set_summary_definition(handle, SummaryDefinition::TypeId(value.clone()))
        .unwrap();
    assert_eq!(module.summary_reference(9), handle);
    assert_eq!(module.items(), items);
    let output = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&output).unwrap();
    assert_eq!(
        reparsed.summary_entries().next().unwrap().1.definition,
        Some(SummaryDefinition::TypeId(value))
    );
}

#[test]
fn unsigned_source_widths_are_native_and_saturate_only_u64_fields() {
    let input = type_id_source(
        "typeTestRes: (kind: unknown, sizeM1BitWidth: u0xFFFFFFFF, alignLog2: 18446744073709551616, bitMask: u0xFF), wpdResolutions: ((offset: 18446744073709551616, wpdRes: (kind: indir, resByArg: (args: (18446744073709551616), byArg: (kind: uniformRetVal, info: 18446744073709551616, byte: u0xFFFFFFFF, bit: u0xFFFFFFFF)))))",
    );
    let module = llvm_parse::parse_module(&input).unwrap();
    let Some(SummaryDefinition::TypeId(value)) =
        &module.summary_entries().next().unwrap().1.definition
    else {
        panic!()
    };
    assert_eq!(value.type_test.size_minus_one_bit_width, u32::MAX);
    assert_eq!(value.type_test.alignment_log2, u64::MAX);
    assert_eq!(value.type_test.bit_mask, u8::MAX);
    let resolution = value.devirtualizations[&u64::MAX].by_arguments[&vec![u64::MAX]];
    assert_eq!(resolution.info, u64::MAX);
    assert_eq!(resolution.byte, u32::MAX);
    assert_eq!(resolution.bit, u32::MAX);
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}
