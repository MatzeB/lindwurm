// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{DataLayout, Module, Type, TypeSize, decompose_gep};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/preferred_alignment.ll");
fn ty(source: &str) -> llparse::llvm_ir::OwnedType {
    llvm_parse::parse_type(source).unwrap().0
}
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
fn defaults_preserve_llvm_preferences_and_integer_width_fallbacks() {
    let layout = DataLayout::default();
    for (source, abi, preferred) in [
        ("i1", 1, 1),
        ("i32", 4, 4),
        ("i40", 4, 8),
        ("i64", 4, 8),
        ("i129", 4, 8),
        ("half", 2, 2),
        ("x86_fp80", 16, 16),
        ("<3 x i8>", 4, 4),
        ("<vscale x 3 x i8>", 4, 4),
        ("[3 x i64]", 4, 8),
        ("{}", 1, 8),
        ("<{ i32 }>", 1, 8),
    ] {
        assert_eq!(
            layout
                .abi_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            abi,
            "{source}"
        );
        assert_eq!(
            layout
                .preferred_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            preferred,
            "{source}"
        );
    }
    assert_eq!(layout.pointer_abi_alignment(7).unwrap(), 8);
    assert_eq!(layout.pointer_preferred_alignment(7).unwrap(), 8);
    let layout = llvm_parse::parse_data_layout("i8:8:64").unwrap();
    assert_eq!(
        layout.abi_alignment(TypeTable::fixed(), &ty("i1")).unwrap(),
        1
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i1"))
            .unwrap(),
        1
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i7"))
            .unwrap(),
        8
    );
    let layout = llvm_parse::parse_data_layout("i3:32:64").unwrap();
    assert_eq!(
        layout.abi_alignment(TypeTable::fixed(), &ty("i1")).unwrap(),
        1
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i1"))
            .unwrap(),
        1
    );
    assert_eq!(
        layout.abi_alignment(TypeTable::fixed(), &ty("i2")).unwrap(),
        4
    );
    let override_layout = llvm_parse::parse_data_layout("i3:32:64-i1:16:32").unwrap();
    assert_eq!(
        override_layout
            .abi_alignment(TypeTable::fixed(), &ty("i1"))
            .unwrap(),
        2
    );
    assert_eq!(
        override_layout
            .preferred_alignment(TypeTable::fixed(), &ty("i1"))
            .unwrap(),
        4
    );
    let module = llvm_parse::parse_module("target datalayout = \"i3:32:64\"\ndefine ptr @f(ptr %p) {\nentry:\n %q = getelementptr i1, ptr %p, i64 3\n ret ptr %q\n}\n").unwrap();
    let layout = DataLayout::for_module(&module);
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    assert_eq!(
        decompose_gep(&module, gep, &layout)
            .unwrap()
            .constant
            .to_string(),
        "3"
    );
}
#[test]
fn explicit_preferences_do_not_change_abi_sizes_struct_offsets_or_gep_strides() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    let layout = DataLayout::for_module(&module);
    for (source, abi, preferred) in [
        ("i32", 4, 16),
        ("i64", 4, 32),
        ("x86_fp80", 16, 32),
        ("<3 x i8>", 4, 16),
        ("<vscale x 3 x i8>", 4, 16),
        ("[3 x i32]", 4, 16),
        ("{ i8, i32 }", 4, 8),
        ("<{ i8, i32 }>", 1, 8),
    ] {
        assert_eq!(
            layout
                .abi_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            abi,
            "{source}"
        );
        assert_eq!(
            layout
                .preferred_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            preferred,
            "{source}"
        );
    }
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &ty("[3 x i32]"))
            .unwrap(),
        12
    );
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &ty("<{ i8, i32 }>"))
            .unwrap(),
        5
    );
    assert_eq!(
        layout
            .struct_layout(TypeTable::fixed(), &ty("{ i8, i32 }"))
            .unwrap()
            .field_offsets,
        [0, 4]
    );
    assert_eq!(layout.pointer_abi_alignment(3).unwrap(), 8);
    assert_eq!(layout.pointer_preferred_alignment(3).unwrap(), 32);
    assert_eq!(layout.pointer_preferred_alignment(9).unwrap(), 16);
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("ptr addrspace(3)"))
            .unwrap(),
        32
    );
    let (_, f) = module.functions().next().unwrap();
    let gep = module.block(f.blocks()[0]).unwrap().instructions()[0];
    assert_eq!(
        decompose_gep(&module, gep, &layout)
            .unwrap()
            .constant
            .to_string(),
        "12"
    );
    assert_eq!(stable(&module), before);
}
#[test]
fn structs_use_aggregate_preference_and_member_abi_including_scalable_structs() {
    let layout = llvm_parse::parse_data_layout("i32:32:512-a:64:128-v24:32:128").unwrap();
    for (source, abi, preferred) in [
        ("{ i8, i32 }", 8, 16),
        ("<{ i8, i32 }>", 1, 16),
        ("{}", 8, 16),
        ("{ <vscale x 3 x i8>, <vscale x 3 x i8> }", 8, 16),
    ] {
        assert_eq!(
            layout
                .abi_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            abi,
            "{source}"
        );
        assert_eq!(
            layout
                .preferred_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            preferred,
            "{source}"
        );
    }
    assert_eq!(
        layout
            .type_alloc_size(
                TypeTable::fixed(),
                &ty("{ <vscale x 3 x i8>, <vscale x 3 x i8> }")
            )
            .unwrap(),
        TypeSize::Scalable(8)
    );
    let layout = llvm_parse::parse_data_layout("i32:32:512").unwrap();
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("{ i32 }"))
            .unwrap(),
        8
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("[1 x i32]"))
            .unwrap(),
        64
    );
}
#[test]
fn omitted_zero_and_legacy_preferences_and_storage_types_are_preserved() {
    let layout =
        llvm_parse::parse_data_layout("ve-i32:32:128-v64:64:256-v16:32:128-p:64:64:256").unwrap();
    for (source, preferred) in [
        ("<2 x i32>", 32),
        ("<3 x i32>", 4),
        ("x86_mmx", 32),
        ("x86_amx", 64),
        ("target(\"spirv.Image\", void)", 32),
        ("target(\"aarch64.svcount\")", 16),
    ] {
        assert_eq!(
            layout
                .preferred_alignment(TypeTable::fixed(), &ty(source))
                .unwrap(),
            preferred,
            "{source}"
        );
    }
    let layout =
        llvm_parse::parse_data_layout("i64:32:256-i64:32-a:0:256-a:0-p:64:64:256-p:64:64").unwrap();
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i64"))
            .unwrap(),
        4
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("{}"))
            .unwrap(),
        1
    );
    assert_eq!(layout.pointer_preferred_alignment(0).unwrap(), 8);
    let layout =
        llvm_parse::parse_data_layout("i8:8:0-a:0:0-i32:32:128:ignored-p3:64:64:256:32:ignored")
            .unwrap();
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i8"))
            .unwrap(),
        1
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("{}"))
            .unwrap(),
        1
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i32"))
            .unwrap(),
        16
    );
    assert_eq!(layout.pointer_preferred_alignment(3).unwrap(), 32);
}
#[cfg(debug_assertions)]
#[test]
fn named_type_snapshots_and_layout_failures_match_abi_query_contracts() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let layout = DataLayout::for_module(&module);
    let structure = Type::Identified(module.named_type_id("S").unwrap());
    let opaque = Type::Identified(module.named_type_id("Opaque").unwrap());
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &structure)
            .unwrap(),
        8
    );
    module.set_target_data_layout(llvm_parse::parse_data_layout("i32:32:256-a:0:128").unwrap());
    let newer = DataLayout::for_module(&module);
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &ty("i32"))
            .unwrap(),
        16
    );
    assert_eq!(
        newer
            .preferred_alignment(TypeTable::fixed(), &ty("i32"))
            .unwrap(),
        32
    );
    assert_eq!(
        layout
            .preferred_alignment(TypeTable::fixed(), &structure)
            .unwrap(),
        8
    );
    assert_eq!(
        newer
            .preferred_alignment(TypeTable::fixed(), &structure)
            .unwrap(),
        16
    );
    let mut other = Module::new();
    other.add_type_definition("S", Some(ty("{}"))).unwrap();
    let foreign = Type::Identified(other.named_type_id("S").unwrap());
    for bad in [
        Type::Void,
        Type::Token,
        opaque,
        foreign,
        ty("%Missing").get().clone(),
    ] {
        assert!(layout.abi_alignment(TypeTable::fixed(), &bad).is_err());
        assert!(
            layout
                .preferred_alignment(TypeTable::fixed(), &bad)
                .is_err()
        );
    }
    assert!(layout.pointer_abi_alignment(1 << 24).is_err());
    assert!(layout.pointer_preferred_alignment(1 << 24).is_err());
    let cycle = llvm_parse::parse_module_unverified("%S = type { %S }\n").unwrap();
    let cycle = DataLayout::for_module(&cycle);
    assert!(
        cycle
            .preferred_alignment(TypeTable::fixed(), &ty("%S"))
            .is_err()
    );
}
