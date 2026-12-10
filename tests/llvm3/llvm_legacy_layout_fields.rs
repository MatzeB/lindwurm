use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{DataLayout, Module, Type, decompose_gep};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/legacy_layout_fields.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
#[test]
fn module_layout_canonicalizes_legacy_spelling_and_drives_typed_size_and_gep_queries() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let layout = DataLayout::for_module(&module);
    assert_eq!(
        layout
            .abi_alignment(TypeTable::fixed(), &Type::X86Fp80)
            .unwrap(),
        16
    );
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &Type::X86Fp80)
            .unwrap(),
        16
    );
    assert_eq!(layout.pointer_size_bits(3).unwrap(), 64);
    assert_eq!(layout.index_size_bits(3).unwrap(), 32);
    assert_eq!(
        layout
            .abi_alignment(TypeTable::fixed(), &Type::Pointer { address_space: 3 })
            .unwrap(),
        8
    );
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let offset = decompose_gep(&module, gep, &layout).unwrap();
    assert_eq!(offset.constant.to_string(), "48");
    assert!(offset.terms.is_empty());
    // Printing keeps the specification as written; setting the layout again
    // prints its canonical spelling.
    let written = module.target_data_layout_text().unwrap().to_owned();
    assert!(stable(&module).contains(&written));
    let mut module = module;
    let layout = module.target_data_layout().unwrap().clone();
    module.set_target_data_layout(layout);
    let text = stable(&module);
    assert!(text.contains(&llvm_print::format_data_layout(
        module.target_data_layout().unwrap()
    )));
}
#[test]
fn type_alignment_suffixes_are_ignored_after_valid_known_fields() {
    for (specification, ty, expected) in [
        ("i32:64:128:ignored", Type::Integer(32), 8),
        ("f80:256:256:n8:16:32:64", Type::X86Fp80, 32),
        (
            "v24:64:128:ignored",
            Type::Vector {
                count: 3,
                scalable: false,
                element: TypeRef::I8,
            },
            8,
        ),
        (
            "a:0:0:ignored",
            Type::Struct {
                fields: vec![],
                packed: false,
            },
            1,
        ),
        ("i8:8:0", Type::Integer(8), 1),
        (
            "a:64:128:ignored",
            Type::Struct {
                fields: vec![],
                packed: false,
            },
            8,
        ),
        ("i32:32:64::ignored", Type::Integer(32), 4),
        ("i32:32:64:é", Type::Integer(32), 4),
    ] {
        assert_eq!(
            llvm_parse::parse_data_layout(specification)
                .unwrap()
                .abi_alignment(TypeTable::fixed(), &ty)
                .unwrap(),
            expected,
            "{specification}"
        );
    }
    let layout = llvm_parse::parse_data_layout("i32:32:64:S256").unwrap();
    assert_eq!(layout.stack_alignment(), None);
    assert!(llvm_parse::parse_data_layout("i32:32:64-nbogus").is_err());
    for bad in [
        "i32:32:",
        "i32:32:32:",
        "i32:32::ignored",
        "i32:0:32:ignored",
        "i32:24:32:ignored",
        "i32:32:16:ignored",
        "i32:32:0:ignored",
        "i8:16:16:ignored",
        "a:16:0:ignored",
        "é32:32",
    ] {
        assert!(llvm_parse::parse_data_layout(bad).is_err(), "{bad}");
    }
}
#[test]
fn pointer_suffixes_follow_index_width_without_bypassing_pointer_checks() {
    for specification in ["p3:64:64:128:32:ignored", "p3:64:64:128:32::ignored"] {
        let layout = llvm_parse::parse_data_layout(specification).unwrap();
        assert_eq!(layout.pointer_size_bits(3).unwrap(), 64);
        assert_eq!(layout.index_size_bits(3).unwrap(), 32);
        assert_eq!(
            layout
                .abi_alignment(TypeTable::fixed(), &Type::Pointer { address_space: 3 })
                .unwrap(),
            8
        );
    }
    for bad in [
        "p:64:64:64:64:",
        "p:64:64:64:0:ignored",
        "p:64:64:64:128:ignored",
        "p:0:64:64:32:ignored",
        "p:64:0:64:32:ignored",
        "p:64:64:0:32:ignored",
        "p:64:64:64::ignored",
    ] {
        assert!(llvm_parse::parse_data_layout(bad).is_err(), "{bad}");
    }
}
