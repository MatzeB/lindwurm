use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    DebugField as F, DebugFieldType, DebugNodeForm, DebugNodeKind as K, DebugSymbol as S,
    DebugSymbolKind, IrError, MetadataNodeData as Data, MetadataValue as V, Module, OperandOwner,
    Type,
};
use llparse::{llvm_parse, llvm_print};

fn node(kind: K, fields: Vec<(F, V)>) -> Data {
    Data::Specialized {
        kind,
        fields: fields
            .into_iter()
            .map(|(field, value)| (Some(field), value))
            .collect(),
    }
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    text
}

#[test]
fn kind_field_and_symbol_inventories_are_bounded_and_domains_preserve_numeric_meaning() {
    for &kind in K::ALL {
        assert_eq!(K::from_keyword(kind.as_str()), Some(kind));
        let mut fields = llparse::hash::HashSet::default();
        for field in kind.fields() {
            assert!(fields.insert(field.field));
            assert_eq!(kind.field_schema(field.field), Some(field));
        }
    }
    for &field in F::ALL {
        assert_eq!(F::from_keyword(field.as_str()), Some(field));
    }
    for &symbol in S::ALL {
        assert_eq!(S::from_keyword(symbol.as_str().unwrap()), Some(symbol));
    }
    assert_eq!(S::DwTagStructureType.kind(), DebugSymbolKind::Tag);
    assert_eq!(S::DwTagStructureType.value(), 0x13);
    assert_eq!(S::DwOpLlvmFragment.value(), 0x1000);
    assert_eq!(S::SpFlagDefinition.value(), 1 << 3);
    assert_eq!(K::Location.form(), DebugNodeForm::Named);
    assert_eq!(K::Expression.form(), DebugNodeForm::Expression);
    assert_eq!(K::ArgumentList.form(), DebugNodeForm::ArgumentList);
    assert_eq!(
        K::File.field_schema(F::Filename).unwrap().value_type,
        DebugFieldType::String { allow_empty: true }
    );
    assert!(K::from_keyword("DIFutureNode").is_none());
    assert!(F::from_keyword("futureField").is_none());
    assert!(S::from_keyword("DW_OP_future_op").is_none());
    assert!(S::from_keyword("DIFlagZero").is_none());
    assert!(S::from_keyword("DISPFlagZero").is_none());
}

#[test]
fn native_debug_nodes_build_forward_links_and_query_fields_without_strings() {
    let mut module = Module::new();
    let scope = module.metadata_reference(1);
    let location = module
        .define_metadata(
            0,
            false,
            node(
                K::Location,
                vec![
                    (F::Line, V::Integer(23.into())),
                    (F::Column, V::Integer(7.into())),
                    (F::Scope, V::Node(scope)),
                ],
            ),
        )
        .unwrap();
    module
        .define_metadata(
            1,
            true,
            node(
                K::Subprogram,
                vec![(F::Name, V::FieldString(b"function".to_vec().into()))],
            ),
        )
        .unwrap();
    let data = module
        .metadata_node(location)
        .unwrap()
        .data
        .as_ref()
        .unwrap();
    assert_eq!(data.debug_kind(), Some(K::Location));
    assert_eq!(data.debug_field(F::Line), Some(&V::Integer(23.into())));
    assert_eq!(data.debug_field(F::Scope), Some(&V::Node(scope)));
    assert_eq!(data.debug_field(F::Filename), None);
    assert!(stable(&module).contains("!DILocation(line: 23, column: 7, scope: !1)"));
}

#[test]
fn specialized_node_contracts_reject_missing_duplicate_wrong_and_out_of_range_fields() {
    let mut module = Module::new();
    let scope = module.metadata_reference(0);
    module
        .define_metadata(0, true, node(K::Subprogram, vec![]))
        .unwrap();
    let invalid = [
        (K::Location, vec![]),
        (K::Location, vec![(F::Scope, V::Null)]),
        (
            K::Location,
            vec![
                (F::Scope, V::Node(scope)),
                (F::Filename, V::FieldString(vec![].into())),
            ],
        ),
        (
            K::Location,
            vec![
                (F::Scope, V::Node(scope)),
                (F::Line, V::Integer(1.into())),
                (F::Line, V::Integer(2.into())),
            ],
        ),
        (
            K::Location,
            vec![
                (F::Scope, V::Node(scope)),
                (F::Column, V::Integer(65536.into())),
            ],
        ),
        (
            K::Location,
            vec![
                (F::Scope, V::Node(scope)),
                (F::Line, V::Integer((-1).into())),
            ],
        ),
        (
            K::Location,
            vec![
                (F::Scope, V::Node(scope)),
                (F::IsImplicitCode, V::Integer(1.into())),
            ],
        ),
        (
            K::File,
            vec![
                (F::Filename, V::String(vec![].into())),
                (F::Directory, V::FieldString(vec![].into())),
            ],
        ),
        (
            K::BasicType,
            vec![(F::Encoding, V::Symbols(vec![S::DwTagBaseType].into()))],
        ),
        (
            K::BasicType,
            vec![(
                F::Encoding,
                V::Symbols(vec![S::DwAteSigned, S::DwAteUnsigned].into()),
            )],
        ),
        (
            K::Subprogram,
            vec![(
                F::ThisAdjustment,
                V::Integer(i64::from(i32::MAX).checked_add(1).unwrap().into()),
            )],
        ),
    ];
    // A checksum kind without a checksum is read as Python reads it; the debug writer refuses it
    // (`invalid checksum`).
    assert!(
        module
            .add_inline_metadata(
                false,
                node(
                    K::File,
                    vec![
                        (F::Filename, V::FieldString(vec![].into())),
                        (F::Directory, V::FieldString(vec![].into())),
                        (F::ChecksumKind, V::Symbols(vec![S::CskMd5].into())),
                    ],
                ),
            )
            .is_ok()
    );
    let before = stable(&module);
    for (kind, fields) in invalid {
        assert_eq!(
            module.add_inline_metadata(false, node(kind, fields)),
            Err(IrError::InvalidMetadata)
        );
        assert_eq!(stable(&module), before);
    }
    assert_eq!(
        module.add_inline_metadata(false, node(K::AssignId, vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.add_inline_metadata(false, node(K::CompileUnit, vec![])),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.add_inline_metadata(false, node(K::Subprogram, vec![])),
        Err(IrError::InvalidMetadata)
    );
    module
        .add_inline_metadata(
            false,
            node(K::Subprogram, vec![(F::IsDefinition, V::Boolean(false))]),
        )
        .unwrap();
    module
        .add_inline_metadata(
            false,
            node(
                K::Subprogram,
                vec![
                    (F::SpFlags, V::Integer(0.into())),
                    (F::IsDefinition, V::Boolean(true)),
                ],
            ),
        )
        .unwrap();
    assert_eq!(
        module.add_inline_metadata(
            false,
            node(
                K::Subprogram,
                vec![
                    (F::SpFlags, V::Symbols(vec![S::SpFlagDefinition].into())),
                    (F::IsDefinition, V::Boolean(false))
                ]
            )
        ),
        Err(IrError::InvalidMetadata)
    );
}

#[test]
fn typed_symbols_and_numeric_flag_terms_roundtrip_with_their_domains() {
    let source = "!0 = !DIBasicType(name: \"i\", size: 32, encoding: DW_ATE_signed, flags: DIFlagArtificial | 4)\n!1 = distinct !DISubprogram(spFlags: DISPFlagDefinition | DISPFlagOptimized)\n!2 = !DIExpression(DW_OP_LLVM_convert, 32, DW_ATE_signed)\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(stable(&module), source);
    let mut module = module;
    let id = module.metadata_reference(0);
    let data = module.metadata_node(id).unwrap().data.as_ref().unwrap();
    let V::Symbols(flags) = data.debug_field(F::Flags).unwrap() else {
        panic!("typed flags")
    };
    assert_eq!(**flags, [S::DiFlagArtificial, S::Integer(4)]);
    assert_eq!(
        flags.iter().map(|flag| flag.value()).fold(0, |a, b| a | b),
        (1 << 6) | 4
    );
}

#[test]
fn positional_expression_and_argument_forms_have_distinct_operand_contracts() {
    let mut module = Module::new();
    for data in [
        Data::Specialized {
            kind: K::Expression,
            fields: vec![(None, V::Integer((-1).into()))],
        },
        Data::Specialized {
            kind: K::Expression,
            fields: vec![(None, V::Symbols(vec![S::DwTagBaseType].into()))],
        },
        node(K::Expression, vec![(F::Line, V::Integer(1.into()))]),
        Data::Specialized {
            kind: K::ArgumentList,
            fields: vec![(None, V::Integer(1.into()))],
        },
        Data::Specialized {
            kind: K::AssignId,
            fields: vec![(None, V::Integer(1.into()))],
        },
    ] {
        assert_eq!(
            module.add_inline_metadata(data.debug_kind() == Some(K::AssignId), data),
            Err(IrError::InvalidMetadata)
        );
    }
    assert_eq!(
        module.add_inline_metadata(
            true,
            Data::Specialized {
                kind: K::ArgumentList,
                fields: vec![]
            }
        ),
        Err(IrError::InvalidMetadata)
    );
    let expression = module
        .add_inline_metadata(
            false,
            Data::Specialized {
                kind: K::Expression,
                fields: vec![
                    (None, V::Symbols(vec![S::DwOpPlusUconst].into())),
                    (None, V::Integer(8.into())),
                ],
            },
        )
        .unwrap();
    module
        .add_named_metadata("expression".into(), vec![expression])
        .unwrap();
    assert!(stable(&module).contains("!DIExpression(DW_OP_plus_uconst, 8)"));
}

#[test]
fn sparse_metadata_value_slots_keep_uses_and_reject_other_owners_before_installation() {
    let mut module = Module::new();
    let owner = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(owner, 1).unwrap();
    let seven = module.add_integer_constant(Type::Integer(64), 7).unwrap();
    let eight = module.add_integer_constant(Type::Integer(64), 8).unwrap();
    module
        .set_metadata_data(
            owner,
            false,
            node(
                K::Subrange,
                vec![
                    (F::LowerBound, V::Integer(0.into())),
                    (
                        F::Count,
                        V::TypedValue {
                            ty: TypeRef::I64,
                            operand: slot,
                        },
                    ),
                ],
            ),
        )
        .unwrap();
    module.set_operand(slot, seven).unwrap();
    assert_eq!(
        module.operand(slot).unwrap().owner,
        OperandOwner::Metadata(owner)
    );
    assert_eq!(module.value_operands(seven).unwrap().count(), 0);
    assert!(module.uses(seven).unwrap().contains(&slot));
    module.replace_all_uses(seven, eight).unwrap();
    assert!(module.uses(eight).unwrap().contains(&slot));
    let other = module.reserve_inline_metadata(false);
    assert_eq!(
        module.set_metadata_data(
            other,
            false,
            node(
                K::Subrange,
                vec![(
                    F::Count,
                    V::TypedValue {
                        ty: TypeRef::I64,
                        operand: slot
                    }
                )]
            )
        ),
        Err(IrError::BrokenLink)
    );
    assert!(module.metadata_node(other).unwrap().data.is_none());
    module
        .set_metadata_data(other, false, Data::Tuple { operands: vec![] })
        .unwrap();
    module
        .add_named_metadata("bounds".into(), vec![owner])
        .unwrap();
    assert!(stable(&module).contains("count: i64 8"));
}

#[cfg(debug_assertions)]
#[test]
fn native_metadata_references_reject_foreign_handles_without_installing_nodes() {
    let mut module = Module::new();
    let mut foreign = Module::new();
    let foreign = foreign.reserve_inline_metadata(false);
    let owner = module.reserve_inline_metadata(false);
    assert_eq!(
        module.set_metadata_data(
            owner,
            false,
            node(K::Location, vec![(F::Scope, V::Node(foreign))])
        ),
        Err(IrError::ForeignHandle)
    );
    assert!(module.metadata_node(owner).unwrap().data.is_none());
    assert_eq!(
        module.define_metadata(
            0,
            false,
            node(K::Location, vec![(F::Scope, V::Node(foreign))])
        ),
        Err(IrError::ForeignHandle)
    );
    assert!(module.items().is_empty());
}

#[test]
fn reader_rejects_unknown_kinds_fields_and_symbols_with_physical_line_diagnostics() {
    for source in [
        "!0 = !DIFutureNode()",
        "!0 = !DIFile(filename: \"x\", directory: \"\", future: 1)",
        "!0 = !DIBasicType(encoding: DW_ATE_future)",
        "!0 = !DILocation(line: 1)",
        "!0 = !DIFile(filename: \"x\", directory: \"\", filename: \"y\")",
    ] {
        type Reader = fn(&str) -> Result<llparse::llvm_ir::Module, llvm_parse::ParseError>;
        let readers: [Reader; 2] = [
            |text| llvm_parse::parse_module(text),
            |text| llvm_parse::parse_module_unverified(text),
        ];
        for parse in readers {
            let error = parse(&format!("; preceding\n{source}\n")).unwrap_err();

            assert_eq!(error.line, 2, "{source}");
        }
    }
}

#[test]
fn omission_contracts_cover_every_optional_field_and_preserve_presence_sensitive_defaults() {
    use llparse::llvm_ir::DebugFieldDefault as D;
    let mut total = 0;
    let mut optional = 0;
    for &kind in K::ALL {
        for schema in kind.fields() {
            total += 1;
            assert_eq!(schema.default.is_some(), !schema.required);
            optional += usize::from(schema.default.is_some());
        }
    }
    assert_eq!((total, optional), (204, 171));
    let default = |kind: K, field| kind.field_schema(field).unwrap().default;
    assert_eq!(
        default(K::BasicType, F::Tag),
        Some(D::Symbol(S::DwTagBaseType))
    );
    assert_eq!(
        default(K::StringType, F::Tag),
        Some(D::Symbol(S::DwTagStringType))
    );
    assert_eq!(
        default(K::MacroFile, F::Type),
        Some(D::Symbol(S::DwMacinfoStartFile))
    );
    assert_eq!(
        default(K::DerivedType, F::DwarfAddressSpace),
        Some(D::Integer(u32::MAX.into()))
    );
    assert_eq!(
        default(K::CompileUnit, F::SplitDebugInlining),
        Some(D::Boolean(true))
    );
    assert_eq!(
        default(K::Subprogram, F::IsDefinition),
        Some(D::Boolean(true))
    );
    assert_eq!(
        default(K::GlobalVariable, F::IsDefinition),
        Some(D::Boolean(true))
    );
    assert_eq!(default(K::Subrange, F::Count), Some(D::Unspecified));
    assert_eq!(default(K::Subrange, F::LowerBound), Some(D::Unspecified));
    assert_eq!(default(K::File, F::ChecksumKind), Some(D::Unspecified));
    assert_eq!(default(K::Generic, F::Operands), Some(D::EmptyList));
    assert_eq!(default(K::Location, F::InlinedAt), Some(D::Null));
    assert_eq!(default(K::File, F::Filename), None);
}

#[test]
fn field_queries_preserve_explicit_values_and_do_not_materialize_omitted_defaults() {
    use llparse::llvm_ir::{DebugFieldDefault as D, DebugFieldValue as Q};
    let mut module = Module::new();
    let id = module
        .define_metadata(
            0,
            false,
            node(
                K::File,
                vec![
                    (F::Filename, V::FieldString(b"native.rs".to_vec().into())),
                    (F::Directory, V::FieldString(vec![].into())),
                ],
            ),
        )
        .unwrap();
    let before = format!("{module:?}");
    let data = module.metadata_node(id).unwrap().data.as_ref().unwrap();
    assert_eq!(
        data.debug_field_or_default(F::Source),
        Some(Q::Default(D::EmptyString))
    );
    assert_eq!(
        data.debug_field_or_default(F::ChecksumKind),
        Some(Q::Default(D::Unspecified))
    );
    assert!(
        matches!(data.debug_field_or_default(F::Directory), Some(Q::Explicit(V::FieldString(bytes))) if bytes.is_empty())
    );
    assert_eq!(data.debug_field(F::Source), None);
    assert_eq!(data.debug_field_or_default(F::Size), None);
    assert_eq!(data.debug_subprogram_flags(), Ok(None));
    assert_eq!(format!("{module:?}"), before);
    let missing_required = node(K::File, vec![]);
    assert_eq!(missing_required.debug_field_or_default(F::Filename), None);
    let tuple = Data::Tuple { operands: vec![] };
    assert_eq!(tuple.debug_field_or_default(F::Line), None);
    stable(&module);
}

#[test]
fn effective_subprogram_flags_convert_legacy_fields_and_honor_explicit_precedence() {
    let mask = |symbol: S| symbol.value() as u32;
    assert_eq!(
        node(K::Subprogram, vec![]).debug_subprogram_flags(),
        Ok(Some(mask(S::SpFlagDefinition)))
    );
    for local in [false, true] {
        for definition in [false, true] {
            for optimized in [false, true] {
                for virtuality in 0..3 {
                    let fields = vec![
                        (F::IsLocal, V::Boolean(local)),
                        (F::IsDefinition, V::Boolean(definition)),
                        (F::IsOptimized, V::Boolean(optimized)),
                        (F::Virtuality, V::Integer(virtuality.into())),
                    ];
                    let expected = virtuality as u32
                        | if local { mask(S::SpFlagLocalToUnit) } else { 0 }
                        | if definition {
                            mask(S::SpFlagDefinition)
                        } else {
                            0
                        }
                        | if optimized {
                            mask(S::SpFlagOptimized)
                        } else {
                            0
                        };
                    let data = node(K::Subprogram, fields.clone());
                    assert_eq!(data.debug_subprogram_flags(), Ok(Some(expected)));
                    assert_eq!(
                        K::Subprogram
                            .validate(
                                false,
                                match &data {
                                    Data::Specialized { fields, .. } => fields,
                                    _ => unreachable!(),
                                }
                            )
                            .is_ok(),
                        !definition
                    );
                    for explicit in [
                        V::Integer(0.into()),
                        V::Symbols(vec![S::SpFlagPure, S::SpFlagOptimized].into()),
                    ] {
                        let mut fields = fields.clone();
                        fields.push((F::SpFlags, explicit.clone()));
                        let expected = if matches!(explicit, V::Integer(_)) {
                            0
                        } else {
                            mask(S::SpFlagPure) | mask(S::SpFlagOptimized)
                        };
                        assert_eq!(
                            node(K::Subprogram, fields).debug_subprogram_flags(),
                            Ok(Some(expected))
                        );
                    }
                }
            }
        }
    }
    for fields in [
        vec![(F::SpFlags, V::Integer((-1).into()))],
        vec![(F::SpFlags, V::Symbols(vec![S::DiFlagArtificial].into()))],
        vec![(F::IsLocal, V::Integer(1.into()))],
        vec![(F::Virtuality, V::Integer(3.into()))],
        vec![
            (F::SpFlags, V::Integer(0.into())),
            (F::SpFlags, V::Integer(0.into())),
        ],
    ] {
        assert_eq!(
            node(K::Subprogram, fields).debug_subprogram_flags(),
            Err(IrError::InvalidMetadata)
        );
    }
}

#[test]
fn effective_subprogram_flags_and_native_roundtrips_retain_unknown_bits() {
    let data = node(
        K::Subprogram,
        vec![(F::SpFlags, V::Integer(u32::MAX.into()))],
    );
    assert_eq!(data.debug_subprogram_flags(), Ok(Some(u32::MAX)));
    let module =
        llvm_parse::parse_module("!keep = !{!0}\n!0 = !DISubprogram(spFlags: 4100)\n").unwrap();
    let data = module
        .metadata_nodes()
        .find_map(|(_, node)| node.data.as_ref())
        .unwrap();
    assert_eq!(data.debug_subprogram_flags(), Ok(Some(4100)));
    assert!(stable(&module).contains("spFlags: 4100"));
}

#[test]
fn labels_take_the_fields_clang_20_and_later_write() {
    let source = "define void @f() !dbg !3 {\n  ret void\n}\n\
        !llvm.dbg.cu = !{!0}\n!llvm.module.flags = !{!5}\n\
        !0 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus, file: !1, emissionKind: FullDebug)\n\
        !1 = !DIFile(filename: \"a.cpp\", directory: \"/\")\n\
        !2 = !DISubroutineType(types: !{})\n\
        !3 = distinct !DISubprogram(name: \"f\", scope: !1, file: !1, line: 1, type: !2, unit: !0, spFlags: DISPFlagDefinition)\n\
        !4 = !DILabel(scope: !3, name: \"L\", file: !1, line: 2, column: 3, isArtificial: true, coroSuspendIdx: 1)\n\
        !5 = !{i32 2, !\"Debug Info Version\", i32 3}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert!(stable(&module).contains("column: 3"));
}
