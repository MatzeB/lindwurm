use llparse::llvm_ir::{
    FunctionSummary, GlobalSummary, GlobalSummaryData, GlobalSummaryFlags, GlobalValueIdentity,
    GlobalValueSummary, IrError, Module, SummaryAccess, SummaryDefinition, SummaryId,
    SummaryOffsetRange, SummaryParameterAccess, SummaryParameterCall, SummaryReference,
};
use llparse::{llvm_parse, llvm_print};

fn global(origin: SummaryId, parameters: Vec<SummaryParameterAccess>) -> SummaryDefinition {
    SummaryDefinition::GlobalValue(GlobalValueSummary {
        identity: GlobalValueIdentity::Name(b"f".to_vec()),
        summaries: vec![GlobalSummary {
            module: origin,
            flags: GlobalSummaryFlags::default(),
            data: GlobalSummaryData::Function(FunctionSummary {
                parameters,
                ..Default::default()
            }),
        }],
    })
}

fn parameters(module: &Module, id: SummaryId) -> &[SummaryParameterAccess] {
    let Some(SummaryDefinition::GlobalValue(value)) = &module.summary_entry(id).unwrap().definition
    else {
        panic!()
    };
    let GlobalSummaryData::Function(function) = &value.summaries[0].data else {
        panic!()
    };
    &function.parameters
}

fn source(parameters: &str) -> String {
    format!(
        "^0 = module: (path: \"a\", hash: (0, 0, 0, 0, 0))\n^1 = gv: (name: \"f\", summaries: (function: (module: ^0, flags: (linkage: external), insts: 0, params: {parameters})))\n^2 = gv: (name: \"g\")\n"
    )
}

#[test]
fn offset_ranges_have_explicit_empty_full_and_checked_signed_construction() {
    let empty = SummaryOffsetRange::EMPTY;
    let full = SummaryOffsetRange::FULL;
    assert_eq!(SummaryOffsetRange::default(), full);
    assert!(empty.is_empty());
    assert!(!empty.is_full());
    assert!(full.is_full());
    assert!(!full.is_empty());
    assert_eq!(empty.cardinality(), 0);
    assert_eq!(full.cardinality(), 1_u128 << 64);
    assert_eq!(empty.signed_bounds(), None);
    assert_eq!(full.signed_bounds(), Some((i64::MIN, i64::MAX)));
    assert_eq!(empty.half_open_bounds(), None);
    assert_eq!(full.half_open_bounds(), None);
    for value in [i64::MIN, -1, 0, 1, i64::MAX] {
        assert!(!empty.contains(value));
        assert!(full.contains(value));
        assert_eq!(SummaryOffsetRange::from_half_open(value, value), None);
    }
    assert_eq!(
        SummaryOffsetRange::from_signed_inclusive(i64::MIN, i64::MAX),
        Some(full)
    );
    assert_eq!(SummaryOffsetRange::from_signed_inclusive(3, 2), None);
    let small = SummaryOffsetRange::from_signed_inclusive(-4, 4).unwrap();
    assert_eq!(small.half_open_bounds(), Some((-4, 5)));
    assert_eq!(small.signed_bounds(), Some((-4, 4)));
    assert_eq!(small.cardinality(), 9);
    for value in -8..9 {
        assert_eq!(small.contains(value), (-4..=4).contains(&value));
    }
}

#[test]
fn modular_offset_queries_preserve_holes_and_signed_boundary_endpoints() {
    let wrapped = SummaryOffsetRange::from_half_open(10, -10).unwrap();
    assert_eq!(wrapped.cardinality(), (1_u128 << 64) - 20);
    assert_eq!(wrapped.signed_bounds(), Some((i64::MIN, i64::MAX)));
    for value in [10, i64::MAX, i64::MIN, -11] {
        assert!(wrapped.contains(value));
    }
    for value in [-10, -1, 0, 9] {
        assert!(!wrapped.contains(value));
    }
    let pair = SummaryOffsetRange::from_half_open(i64::MAX, i64::MIN + 1).unwrap();
    assert_eq!(pair.cardinality(), 2);
    assert!(pair.contains(i64::MAX));
    assert!(pair.contains(i64::MIN));
    assert!(!pair.contains(0));
    for (lower, upper, expected) in [
        (0, i64::MIN, (0, i64::MAX)),
        (i64::MIN, 0, (i64::MIN, -1)),
        (i64::MIN + 5, i64::MIN, (i64::MIN + 5, i64::MAX)),
        (i64::MIN, i64::MIN + 5, (i64::MIN, i64::MIN + 4)),
        (-1, 0, (-1, -1)),
    ] {
        assert_eq!(
            SummaryOffsetRange::from_half_open(lower, upper)
                .unwrap()
                .signed_bounds(),
            Some(expected)
        );
    }
}

#[test]
fn native_parameter_accesses_roundtrip_exact_modular_sets_and_linked_calls() {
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
    let ranges = [
        SummaryOffsetRange::EMPTY,
        SummaryOffsetRange::FULL,
        SummaryOffsetRange::from_signed_inclusive(-8, 8).unwrap(),
        SummaryOffsetRange::from_half_open(10, -10).unwrap(),
        SummaryOffsetRange::from_half_open(i64::MAX, i64::MIN + 1).unwrap(),
    ];
    let entries: Vec<_> = ranges
        .iter()
        .enumerate()
        .map(|(index, &offsets)| SummaryParameterAccess {
            parameter: index as u64,
            offsets,
            calls: vec![SummaryParameterCall {
                callee: SummaryReference {
                    target: callee,
                    access: SummaryAccess::ReadOnly,
                },
                parameter: u64::MAX,
                offsets,
            }],
        })
        .collect();
    let caller = module
        .define_summary(1, global(origin, entries.clone()))
        .unwrap();
    assert_eq!(
        module.define_summary(2, SummaryDefinition::Flags(0)),
        Err(IrError::InvalidSummary)
    );
    assert!(module.summary_entry(callee).unwrap().definition.is_none());
    module
        .define_summary(
            2,
            SummaryDefinition::GlobalValue(GlobalValueSummary {
                identity: GlobalValueIdentity::Guid(7),
                summaries: vec![],
            }),
        )
        .unwrap();
    module.verify().unwrap();
    assert_eq!(parameters(&module, caller), entries);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("offset: [0, -1]"));
    assert!(output.contains("offset: [-1, -2]"));
    assert!(output.contains("offset: [10, -11]"));
    assert!(output.contains("callee: readonly ^2, param: 18446744073709551615"));
    let mut reparsed = llvm_parse::parse_module(&output).unwrap();
    let caller = reparsed.summary_reference(1);
    assert_eq!(
        parameters(&reparsed, caller)
            .iter()
            .map(|entry| entry.offsets)
            .collect::<Vec<_>>(),
        ranges
    );
    for (entry, range) in parameters(&reparsed, caller).iter().zip(ranges) {
        assert_eq!(entry.calls[0].offsets, range);
        assert_eq!(entry.calls[0].parameter, u64::MAX);
    }
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), output);
}

#[test]
fn parameter_source_integers_distinguish_wrapping_offsets_from_unsigned_indices() {
    let input = "((param: 18446744073709551616, offset: [18446744073709551617, 18446744073709551618]), (param: u0x2, offset: [s0x080, s0x7f], calls: ((callee: ^2, param: u0xFFFFFFFFFFFFFFFF, offset: [u0xFFFFFFFFFFFFFFFE, u0x3]))))";
    let mut module = llvm_parse::parse_module(source(input)).unwrap();
    let caller = module.summary_reference(1);
    let parameters = parameters(&module, caller);
    assert_eq!(parameters[0].parameter, u64::MAX);
    assert_eq!(
        parameters[0].offsets,
        SummaryOffsetRange::from_signed_inclusive(1, 2).unwrap()
    );
    assert_eq!(parameters[1].parameter, 2);
    assert_eq!(
        parameters[1].offsets,
        SummaryOffsetRange::from_signed_inclusive(-128, -1).unwrap()
    );
    assert_eq!(parameters[1].calls[0].parameter, u64::MAX);
    assert_eq!(
        parameters[1].calls[0].offsets,
        SummaryOffsetRange::from_signed_inclusive(-2, 3).unwrap()
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn full_range_input_from_llvm_writer_preserves_full_semantics() {
    let mut module = llvm_parse::parse_module(source(
        "((param: 0, offset: [-9223372036854775808, 9223372036854775807]))",
    ))
    .unwrap();
    let caller = module.summary_reference(1);
    assert_eq!(
        parameters(&module, caller)[0].offsets,
        SummaryOffsetRange::FULL
    );
    // Emit the spelling which survives the pinned LLVM reader's sentinel rule.
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("offset: [-1, -2]"));
    let mut module = llvm_parse::parse_module(&output).unwrap();
    let caller = module.summary_reference(1);
    assert_eq!(
        parameters(&module, caller)[0].offsets,
        SummaryOffsetRange::FULL
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
    for empty in ["[0, -1]", "[5, 4]"] {
        let mut module =
            llvm_parse::parse_module(source(&format!("((param: 0, offset: {empty}))"))).unwrap();
        let caller = module.summary_reference(1);
        assert!(parameters(&module, caller)[0].offsets.is_empty());
    }
}

#[cfg(debug_assertions)]
#[test]
fn parameter_calls_reject_foreign_handles_wrong_kinds_and_invalidating_edits() {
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
    let callee = module.define_summary(2, global(origin, vec![])).unwrap();
    let mut other = Module::new();
    let foreign = other.summary_reference(2);
    let entry = |target| SummaryParameterAccess {
        parameter: 0,
        offsets: SummaryOffsetRange::FULL,
        calls: vec![SummaryParameterCall {
            callee: SummaryReference::new(target),
            parameter: 0,
            offsets: SummaryOffsetRange::EMPTY,
        }],
    };
    assert_eq!(
        module.define_summary(1, global(origin, vec![entry(foreign)])),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.define_summary(1, global(origin, vec![entry(origin)])),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(module.summary_entries().count(), 2);
    let caller = module
        .define_summary(1, global(origin, vec![entry(callee)]))
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let items = module.items().to_vec();
    assert_eq!(
        module.set_summary_definition(callee, SummaryDefinition::Flags(1)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(
        module.set_summary_definition(caller, global(origin, vec![entry(foreign)])),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.items(), items);
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module
        .set_summary_definition(
            caller,
            global(
                origin,
                vec![SummaryParameterAccess {
                    parameter: 9,
                    offsets: SummaryOffsetRange::EMPTY,
                    calls: vec![],
                }],
            ),
        )
        .unwrap();
    module
        .set_summary_definition(callee, SummaryDefinition::Flags(1))
        .unwrap();
    module.verify().unwrap();
}

#[test]
fn parameter_source_schemas_reject_bad_fields_shapes_and_signed_indices() {
    for invalid in [
        "()",
        "((param: 0))",
        "((param: -1, offset: [0, 1]))",
        "((param: s0x0, offset: [0, 1]))",
        "((param: 0, offset: (0, 1)))",
        "((param: 0, offset: [0]))",
        "((param: 0, offset: [0, 1, 2]))",
        "((param: 0, offset: [null, 1]))",
        "((param: 0, offset: [0x1, 1]))",
        "((param: 0, offset: [+1, 2]))",
        "((offset: [0, 1], param: 0))",
        "((param: 0, offset: [0, 1], extra: 1))",
        "((param: 0, offset: [0, 1], calls: ()))",
        "((param: 0, offset: [0, 1], calls: ((callee: null, param: 0, offset: [0, 1]))))",
        "((param: 0, offset: [0, 1], calls: ((callee: ^0, param: 0, offset: [0, 1]))))",
        "((param: 0, offset: [0, 1], calls: ((callee: ^2, param: -1, offset: [0, 1]))))",
        "((param: 0, offset: [0, 1], calls: ((callee: ^2, param: 0, offset: [0, 1], extra: 1))))",
    ] {
        assert!(
            llvm_parse::parse_module(source(invalid)).is_err(),
            "{invalid}"
        );
    }
}

#[test]
fn unsigned_summary_hex_tokens_share_llvm_integer_grammar() {
    let source = "^0 = module: (path: \"a\", hash: (u0x1, 0, 0, 0, 0))\n^1 = flags: u0xFFFFFFFFFFFFFFFFF\n^2 = blockcount: u0x2\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("hash: (1, 0, 0, 0, 0)"));
    assert!(output.contains("flags: 18446744073709551615"));
    assert!(output.contains("blockcount: 2"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}
