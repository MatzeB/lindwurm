// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{IrError, Module, SummaryDefinition, SummaryKind};
use llparse::{llvm_parse, llvm_print};

#[test]
fn native_module_and_scalar_summaries_preserve_bytes_and_integer_limits() {
    let mut module = Module::new();
    let definitions = [
        SummaryDefinition::Module {
            path: b"dir/\xff\0\"\\.bc".to_vec(),
            hash: [0, 1, u32::MAX, 0x8000_0000, 17],
        },
        SummaryDefinition::Flags(u64::MAX),
        SummaryDefinition::BlockCount(u64::MAX),
        SummaryDefinition::Flags(0),
        SummaryDefinition::BlockCount(0),
    ];
    for (number, definition) in definitions.iter().enumerate() {
        module
            .define_summary(number as u64, definition.clone())
            .unwrap();
    }
    module.verify().unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("hash: (0, 1, 4294967295, 2147483648, 17)"));
    assert!(printed.contains("^1 = flags: 18446744073709551615"));
    assert!(printed.contains("^2 = blockcount: 18446744073709551615"));
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    let actual: Vec<_> = reparsed
        .summary_entries()
        .map(|(_, entry)| entry.definition.clone().unwrap())
        .collect();
    assert_eq!(actual, definitions);
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
}

#[test]
fn source_module_summaries_require_the_llvm_schema() {
    for body in [
        "()",
        "(path: \"a\")",
        "(hash: (0, 0, 0, 0, 0))",
        "(hash: (0, 0, 0, 0, 0), path: \"a\")",
        "(path: 1, hash: (0, 0, 0, 0, 0))",
        "(path: \"a\", hash: (0, 0, 0, 0))",
        "(path: \"a\", hash: (0, 0, 0, 0, 0, 0))",
        "(path: \"a\", hash: (0, 0, 0, 0, -1))",
        "(path: \"a\", hash: (0, 0, 0, 0, 4294967296))",
        "(path: \"a\", hash: (0, 0, 0, 0, 18446744073709551616))",
        "(path: \"a\", hash: (0, 0, 0, 0, null))",
        "(path: \"a\", hash: (0, 0, 0, 0, ^9))",
        "(path: \"a\", hash: (0, 0, 0, 0, flags))",
        "(path: \"a\", hash: (0, 0, 0, 0, 0), extra: 1)",
        "(path: \"a\", path: \"b\")",
        "(path: \"a\", hash: 0)",
        "0",
    ] {
        let source = format!("\n; leading comment\n^0 = module: {body}\n");
        let error = llvm_parse::parse_module(&source).unwrap_err();
        assert_eq!(error.line, 3, "{body}: {error}");
    }
}

#[test]
fn source_scalar_summaries_are_unsigned_64_bit_values() {
    for kind in ["flags", "blockcount"] {
        for invalid in ["-1", "+1", "()", "null", "true", "\"1\"", "^1", "1 extra"] {
            let source = format!("^0 = {kind}: {invalid}\n");
            assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
        }
    }
    let source = "^0 = flags: 0001\n^1 = blockcount: 0002\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        "^0 = flags: 1\n^1 = blockcount: 2\n"
    );
    for kind in ["flags", "blockcount"] {
        for oversized in [
            "18446744073709551616",
            "340282366920938463463374607431768211455",
        ] {
            let module = llvm_parse::parse_module(format!("^0 = {kind}: {oversized}\n")).unwrap();
            assert_eq!(
                llvm_print::print_module(&module).unwrap(),
                format!("^0 = {kind}: {}\n", u64::MAX)
            );
        }
    }
}

#[cfg(debug_assertions)]
#[test]
fn native_summary_edits_preserve_identity_and_duplicate_definitions_are_atomic() {
    let mut module = Module::new();
    let reserved = module.summary_reference(9);
    let definition = SummaryDefinition::Module {
        path: b"old.bc".to_vec(),
        hash: [0; 5],
    };
    assert_eq!(
        module.define_summary(9, definition.clone()).unwrap(),
        reserved
    );
    let items = module.items().to_vec();
    assert_eq!(
        module.define_summary(9, SummaryDefinition::Flags(1)),
        Err(IrError::InvalidSummary)
    );
    assert_eq!(module.items(), items);
    assert_eq!(
        module.summary_entry(reserved).unwrap().definition,
        Some(definition)
    );
    module
        .set_summary_definition(
            reserved,
            SummaryDefinition::Module {
                path: b"new.bc".to_vec(),
                hash: [1, 2, 3, 4, 5],
            },
        )
        .unwrap();
    assert_eq!(module.summary_reference(9), reserved);
    assert_eq!(module.items(), items);
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        "^9 = module: (path: \"new.bc\", hash: (1, 2, 3, 4, 5))\n"
    );
    module
        .set_summary_definition(reserved, SummaryDefinition::BlockCount(42))
        .unwrap();
    let installed = module
        .summary_entry(reserved)
        .unwrap()
        .definition
        .as_ref()
        .unwrap();
    assert_eq!(installed.kind(), SummaryKind::BlockCount);
    assert_eq!(module.items(), items);
    let mut foreign_module = Module::new();
    let foreign = foreign_module.summary_reference(9);
    assert_eq!(
        module.set_summary_definition(foreign, SummaryDefinition::Flags(7)),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.summary_entry(reserved).unwrap().definition,
        Some(SummaryDefinition::BlockCount(42))
    );
    module.verify().unwrap();
}

#[test]
fn multiline_module_hashes_keep_source_error_locations() {
    let valid =
        "\n^0 = module: (path: \"x:(),.bc\",\n  hash: (0, 1, 2,\n; inside tuple\n  3, 4))\n";
    let module = llvm_parse::parse_module(valid).unwrap();
    assert_eq!(
        module.summary_entries().next().unwrap().1.definition,
        Some(SummaryDefinition::Module {
            path: b"x:(),.bc".to_vec(),
            hash: [0, 1, 2, 3, 4],
        })
    );
    let error = llvm_parse::parse_module(valid.replace("3, 4", "3, 4294967296")).unwrap_err();
    assert_eq!(error.line, 2);
    assert!(error.message.contains("exceeds u32"));
}
