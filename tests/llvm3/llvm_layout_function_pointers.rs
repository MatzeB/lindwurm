use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    DataLayout, FunctionPointerAlignment, FunctionPointerAlignmentKind as Kind, ManglingMode, Type,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/layout_function_pointers.ll");

#[test]
fn function_pointer_rules_retain_kind_and_do_not_change_pointer_storage() {
    let default = DataLayout::default();
    assert_eq!(
        default.function_pointer_alignment(),
        FunctionPointerAlignment::default()
    );
    assert_eq!(default.function_pointer_alignment().kind, Kind::Independent);
    for (specification, alignment, kind) in [
        ("Fi32", Some(4), Kind::Independent),
        ("Fn64", Some(8), Kind::MultipleOfFunctionAlignment),
        ("Fi8", Some(1), Kind::Independent),
        ("Fi0", None, Kind::Independent),
        ("Fn0", None, Kind::MultipleOfFunctionAlignment),
        ("Fn64-Fi16", Some(2), Kind::Independent),
        ("Fi16-Fn0", None, Kind::MultipleOfFunctionAlignment),
    ] {
        let layout = llvm_parse::parse_data_layout(specification).unwrap();
        assert_eq!(
            layout.function_pointer_alignment(),
            FunctionPointerAlignment { alignment, kind },
            "{specification}"
        );
        assert_eq!(layout.pointer_abi_alignment(0).unwrap(), 8);
        assert_eq!(layout.pointer_preferred_alignment(0).unwrap(), 8);
        assert_eq!(
            layout
                .alloc_size(TypeTable::fixed(), &Type::Pointer { address_space: 0 })
                .unwrap(),
            8
        );
    }
}

#[test]
fn optional_alignments_use_u64_bit_counts_and_zero_clears_prior_settings() {
    for (bits, bytes) in [
        ("8", 1),
        ("128", 16),
        ("16777216", 1 << 21),
        ("9223372036854775808", 1 << 60),
    ] {
        let layout = llvm_parse::parse_data_layout(&format!("S{bits}-Fn{bits}")).unwrap();
        assert_eq!(layout.stack_alignment(), Some(bytes));
        assert_eq!(layout.function_pointer_alignment().alignment, Some(bytes));
    }
    let cleared = llvm_parse::parse_data_layout("S128-S0-Fi32-Fi0").unwrap();
    assert_eq!(cleared.stack_alignment(), None);
    assert_eq!(cleared.function_pointer_alignment().alignment, None);
    for value in [
        "",
        "1",
        "4",
        "7",
        "12",
        "24",
        "18446744073709551616",
        "+8",
        "8:",
    ] {
        for prefix in ["S", "Fi", "Fn"] {
            let specification = format!("{prefix}{value}");
            assert!(
                llvm_parse::parse_data_layout(&specification).is_err(),
                "{specification}"
            );
        }
    }
    for specification in ["F", "Fz8", "F32", "Fé8"] {
        assert!(
            llvm_parse::parse_data_layout(specification).is_err(),
            "{specification}"
        );
    }
}

#[test]
fn every_mangling_mode_is_typed_and_last_directive_wins() {
    assert_eq!(DataLayout::default().mangling_mode(), None);
    for (spelling, expected) in [
        ("e", ManglingMode::Elf),
        ("o", ManglingMode::MachO),
        ("w", ManglingMode::WindowsCoff),
        ("x", ManglingMode::WindowsCoffX86),
        ("l", ManglingMode::Goff),
        ("m", ManglingMode::Mips),
        ("a", ManglingMode::XCoff),
    ] {
        let layout = llvm_parse::parse_data_layout(&format!("m:e-m:{spelling}")).unwrap();
        assert_eq!(layout.mangling_mode(), Some(expected));
        assert_eq!(expected.as_str(), spelling);
    }
    for specification in ["m", "m:", "m:z", "m:oo", "m:o:e", "mo", "m:é"] {
        assert!(
            llvm_parse::parse_data_layout(specification).is_err(),
            "{specification}"
        );
    }
}

#[test]
fn module_roundtrip_preserves_function_alignment_and_layout_snapshots() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    module.verify().unwrap();
    let snapshot = DataLayout::for_module(&module);
    assert_eq!(
        snapshot.function_pointer_alignment(),
        FunctionPointerAlignment {
            alignment: Some(4),
            kind: Kind::MultipleOfFunctionAlignment
        }
    );
    assert_eq!(snapshot.mangling_mode(), Some(ManglingMode::MachO));
    assert_eq!(snapshot.stack_alignment(), Some(16));
    assert_eq!(
        module.functions().next().unwrap().1.properties().alignment,
        Some(64)
    );
    let printed = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
    assert_eq!(reparsed.target_data_layout(), module.target_data_layout());
    module.set_target_data_layout(llvm_parse::parse_data_layout("m:e-Fi0-S0").unwrap());
    let replacement = DataLayout::for_module(&module);
    assert_eq!(replacement.mangling_mode(), Some(ManglingMode::Elf));
    assert_eq!(
        replacement.function_pointer_alignment(),
        FunctionPointerAlignment::default()
    );
    assert_eq!(replacement.stack_alignment(), None);
    assert_eq!(snapshot.mangling_mode(), Some(ManglingMode::MachO));
    assert_eq!(snapshot.function_pointer_alignment().alignment, Some(4));
    assert_eq!(snapshot.stack_alignment(), Some(16));
    module.verify().unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    let zero_module = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&zero_module).unwrap(), printed);
    let zero_layout = DataLayout::for_module(&zero_module);
    assert_eq!(zero_layout.stack_alignment(), None);
    assert_eq!(
        zero_layout.function_pointer_alignment(),
        FunctionPointerAlignment::default()
    );
}
