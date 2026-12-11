// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{
    Alignment, DataLayout, FunctionPointerAlignment, FunctionPointerAlignmentKind, LayoutError,
    ManglingMode, Module, ModuleItem, PointerLayout, Type,
};
use llparse::llvm_transform::x86_default_data_layout;
use llparse::{llvm_parse, llvm_print};

fn pointer(bits: u64, index_bits: u64) -> PointerLayout {
    PointerLayout {
        bits,
        alignment: Alignment::new(bits.next_power_of_two() / 8, bits.next_power_of_two() / 8),
        index_bits,
    }
}

#[test]
fn native_target_properties_print_and_reparse_without_losing_any_fields() {
    let mut layout = DataLayout::default();
    layout.set_little_endian(false);
    layout.set_mangling_mode(Some(ManglingMode::MachO));
    layout.set_pointer_layout(0, pointer(32, 16)).unwrap();
    layout
        .set_pointer_layout(
            3,
            PointerLayout {
                bits: 128,
                alignment: Alignment::new(8, 32),
                index_bits: 64,
            },
        )
        .unwrap();
    layout
        .set_integer_alignment(3, Alignment::new(2, 16))
        .unwrap();
    layout
        .set_float_alignment(80, Alignment::new(16, 32))
        .unwrap();
    layout
        .set_vector_alignment(24, Alignment::new(4, 16))
        .unwrap();
    layout
        .set_aggregate_alignment(Alignment::new(2, 16))
        .unwrap();
    layout.set_native_integer_widths(&[64, 8, 32, 64]).unwrap();
    layout
        .set_non_integral_address_spaces(&[3, u32::MAX, 3])
        .unwrap();
    layout.set_program_address_space(5).unwrap();
    layout.set_globals_address_space(6).unwrap();
    layout.set_alloca_address_space(7).unwrap();
    layout.set_stack_alignment(Some(1 << 60)).unwrap();
    layout
        .set_function_pointer_alignment(FunctionPointerAlignment {
            alignment: None,
            kind: FunctionPointerAlignmentKind::MultipleOfFunctionAlignment,
        })
        .unwrap();
    layout.set_vectors_element_aligned(true);
    let printed = llvm_print::format_data_layout(&layout);
    let decoded = llvm_parse::parse_data_layout(&printed).unwrap();
    assert_eq!(decoded, layout);
    assert_eq!(llvm_print::format_data_layout(&decoded), printed);
    assert_eq!(decoded.pointer_size_bits(2).unwrap(), 32);
    assert_eq!(decoded.index_size_bits(2).unwrap(), 16);
    assert_eq!(decoded.pointer_preferred_alignment(3).unwrap(), 32);
    assert_eq!(
        decoded
            .abi_alignment(TypeTable::fixed(), &Type::Integer(3))
            .unwrap(),
        2
    );
    assert!(printed.contains("Fn0"));
    let mut module = Module::new();
    module.set_target_data_layout(layout.clone());
    assert_eq!(module.target_data_layout(), Some(&layout));
    let text = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(reparsed.target_data_layout(), Some(&layout));
}

#[test]
fn absence_and_explicit_defaults_have_distinct_fallback_and_directive_behavior() {
    let fallback = x86_default_data_layout();
    let mut module = Module::new();
    module.set_source_filename(b"test".to_vec());
    module.set_target_triple(b"x86_64-test".to_vec());
    let original_items = module.items().to_vec();
    assert!(module.target_data_layout().is_none());
    assert_eq!(module.data_layout(), &DataLayout::default());
    assert_eq!(
        DataLayout::for_module_with_default(&module, fallback)
            .abi_alignment(TypeTable::fixed(), &Type::Integer(64))
            .unwrap(),
        8
    );
    for spelling in ["", "e", "e-p:64:64-i64:32:64"] {
        module.set_target_data_layout(llvm_parse::parse_data_layout(spelling).unwrap());
        assert_eq!(
            module
                .items()
                .iter()
                .filter(|item| matches!(item, ModuleItem::TargetDataLayout))
                .count(),
            1
        );
        let layout = DataLayout::for_module_with_default(&module, fallback);
        assert_eq!(
            layout
                .abi_alignment(TypeTable::fixed(), &Type::Integer(64))
                .unwrap(),
            4
        );
        let text = llvm_print::print_module(&module).unwrap();
        assert!(text.contains("target datalayout = \"\""));
        let parsed = llvm_parse::parse_module(&text).unwrap();
        assert_eq!(parsed.target_data_layout(), Some(&DataLayout::default()));
        assert_eq!(
            DataLayout::for_module_with_default(&parsed, fallback)
                .abi_alignment(TypeTable::fixed(), &Type::Integer(64))
                .unwrap(),
            4
        );
    }
    assert_eq!(
        module.clear_target_data_layout(),
        Some(DataLayout::default())
    );
    assert_eq!(module.items(), original_items);
    assert!(module.clear_target_data_layout().is_none());
    assert!(
        !llvm_print::print_module(&module)
            .unwrap()
            .contains("target datalayout")
    );
    assert_eq!(
        DataLayout::for_module_with_default(&module, fallback)
            .abi_alignment(TypeTable::fixed(), &Type::Integer(64))
            .unwrap(),
        8
    );
}

#[test]
fn invalid_native_target_edits_are_rejected_without_changing_properties() {
    type Edit = fn(&mut DataLayout) -> Result<(), LayoutError>;
    let edits: &[Edit] = &[
        |d| d.set_program_address_space(1 << 24),
        |d| d.set_alloca_address_space(u32::MAX),
        |d| d.set_globals_address_space(1 << 24),
        |d| d.set_integer_alignment(0, Alignment::new(1, 1)),
        |d| d.set_integer_alignment(8, Alignment::new(2, 2)),
        |d| d.set_float_alignment(64, Alignment::new(3, 4)),
        |d| d.set_vector_alignment(128, Alignment::new(16, 8)),
        |d| d.set_aggregate_alignment(Alignment::new(0, 8)),
        |d| d.set_aggregate_alignment(Alignment::new(1, 1 << 21)),
        |d| d.set_pointer_layout(1 << 24, pointer(64, 64)),
        |d| d.set_pointer_layout(0, pointer(32, 64)),
        |d| {
            d.set_pointer_layout(
                0,
                PointerLayout {
                    bits: 0,
                    alignment: Alignment::new(1, 1),
                    index_bits: 0,
                },
            )
        },
        |d| d.set_stack_alignment(Some(0)),
        |d| d.set_stack_alignment(Some(3)),
        |d| d.set_stack_alignment(Some(1 << 61)),
        |d| {
            d.set_function_pointer_alignment(FunctionPointerAlignment {
                alignment: Some(u64::MAX),
                kind: FunctionPointerAlignmentKind::Independent,
            })
        },
        |d| d.set_native_integer_widths(&[8, 0, 64]),
        |d| d.set_non_integral_address_spaces(&[1, 0, 3]),
    ];
    let mut layout = x86_default_data_layout().clone();
    let original = layout.clone();
    for edit in edits {
        assert!(edit(&mut layout).is_err());
        assert_eq!(layout, original);
    }
}

#[test]
fn source_layout_errors_report_the_directive_line_even_without_functions() {
    for spec in [
        "bogus",
        "p:0:64",
        "n0",
        "ni:0",
        "i8:16",
        "S24",
        "p16777216:64:64",
    ] {
        let source = format!("; before\ntarget datalayout = \"{spec}\"\n");
        for parse in [
            llvm_parse::parse_module,
            llvm_parse::parse_module_unverified,
        ] {
            let error = parse(&source).unwrap_err();
            assert_eq!(error.line, 2, "{spec}");
            assert!(error.message.contains("data layout"), "{error}");
        }
    }
}

#[test]
fn canonical_specifications_discard_order_redundancy_and_ignored_legacy_fields() {
    for (a, b) in [
        ("e-i32:32:32-p:64:64-s0:64-S0-Fi0", ""),
        (
            "E-p3:64:64:128:32:ignored-i32:64:128:ignored",
            "i32:64:128-p3:64:64:128:32-E",
        ),
        ("n32:8-n64:32-ni:3-ni:5:3", "ni:3:5:3-n32:8:64:32"),
        ("m:e-m:o-Fi32-Fn0-S32-S128", "S128-Fn0-m:o"),
    ] {
        let a = llvm_parse::parse_data_layout(a).unwrap();
        let b = llvm_parse::parse_data_layout(b).unwrap();
        assert_eq!(a, b);
        let printed = llvm_print::format_data_layout(&a);
        assert_eq!(printed, llvm_print::format_data_layout(&b));
        assert_eq!(llvm_parse::parse_data_layout(&printed).unwrap(), a);
    }
}

#[cfg(debug_assertions)]
#[test]
fn installing_snapshots_copies_target_properties_without_foreign_type_context() {
    let mut other = Module::new();
    let foreign = other
        .add_type_definition(
            "S",
            Some(Type::Struct {
                fields: vec![TypeRef::I64],
                packed: false,
            }),
        )
        .unwrap();
    let foreign_ty = other.named_type_ref(foreign).unwrap();
    let source = DataLayout::for_module(&other);
    assert_eq!(source.alloc_size(other.types(), &foreign_ty).unwrap(), 8);
    let mut module = Module::new();
    let local = module
        .add_type_definition(
            "S",
            Some(Type::Struct {
                fields: vec![TypeRef::I8],
                packed: false,
            }),
        )
        .unwrap();
    let local_ty = module.named_type_ref(local).unwrap();
    module.set_target_data_layout(source.clone());
    assert_eq!(module.target_data_layout(), Some(&DataLayout::default()));
    assert!(
        module
            .data_layout()
            .alloc_size(module.types(), &Type::Identified(foreign))
            .is_err()
    );
    let snapshot = DataLayout::for_module(&module);
    assert_eq!(snapshot.alloc_size(module.types(), &local_ty).unwrap(), 1);
    assert!(
        snapshot
            .alloc_size(module.types(), &Type::Identified(foreign))
            .is_err()
    );
    module.clear_target_data_layout();
    let fallback_snapshot = DataLayout::for_module_with_default(&module, &source);
    assert_eq!(
        fallback_snapshot
            .alloc_size(module.types(), &local_ty)
            .unwrap(),
        1
    );
    assert!(
        fallback_snapshot
            .alloc_size(module.types(), &Type::Identified(foreign))
            .is_err()
    );
    assert_eq!(
        source
            .alloc_size(module.types(), &Type::Identified(foreign))
            .unwrap(),
        8
    );
}

#[test]
fn native_pointer_replacements_update_atomic_queries_and_reset_inheritance() {
    let mut module = Module::new();
    let mut layout = DataLayout::default();
    layout.set_pointer_layout(0, pointer(32, 16)).unwrap();
    layout.set_pointer_layout(3, pointer(128, 64)).unwrap();
    module.set_target_data_layout(layout.clone());
    let snapshot = DataLayout::for_module(&module);
    assert_eq!(
        module
            .atomic_access_size_bits(&Type::Pointer { address_space: 3 }, false)
            .unwrap(),
        128
    );
    assert!(layout.reset_pointer_layout(3).unwrap());
    assert!(!layout.reset_pointer_layout(3).unwrap());
    module.set_target_data_layout(layout.clone());
    assert_eq!(
        module
            .atomic_access_size_bits(&Type::Pointer { address_space: 3 }, false)
            .unwrap(),
        32
    );
    assert_eq!(snapshot.pointer_size_bits(3).unwrap(), 128);
    layout.reset_pointer_layout(0).unwrap();
    layout
        .set_integer_alignment(64, Alignment::new(8, 8))
        .unwrap();
    layout
        .set_integer_alignment(3, Alignment::new(2, 2))
        .unwrap();
    layout
        .set_float_alignment(80, Alignment::new(16, 16))
        .unwrap();
    layout
        .set_vector_alignment(128, Alignment::new(16, 16))
        .unwrap();
    assert!(layout.reset_integer_alignment(64).unwrap());
    assert!(layout.reset_integer_alignment(3).unwrap());
    assert!(layout.reset_float_alignment(80).unwrap());
    assert!(layout.reset_vector_alignment(128).unwrap());
    assert_eq!(layout, DataLayout::default());
    assert_eq!(llvm_print::format_data_layout(&layout), "");
}
