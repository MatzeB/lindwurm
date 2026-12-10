use TypeSize::{Fixed, Scalable};
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{DataLayout, Module, StructLayout, Type, TypeSize};
use llparse::llvm_parse::parse_type;

fn ty(text: &str) -> llparse::llvm_ir::OwnedType {
    parse_type(text).unwrap().0
}

#[test]
fn type_size_arithmetic_preserves_scaling_and_rejects_unrepresentable_sums() {
    assert_eq!(Scalable(16).minimum(), 16);
    assert_eq!(Fixed(16).fixed(), Some(16));
    assert_eq!(Scalable(16).fixed(), None);
    assert_eq!(Scalable(16).checked_mul(3), Some(Scalable(48)));
    assert_eq!(Scalable(16).checked_mul(0), Some(Scalable(0)));
    assert_eq!(Scalable(16).checked_add(Scalable(8)), Some(Scalable(24)));
    assert_eq!(Fixed(0).checked_add(Scalable(8)), Some(Scalable(8)));
    assert_eq!(Scalable(0).checked_add(Fixed(8)), Some(Fixed(8)));
    assert_eq!(Scalable(16).checked_add(Fixed(8)), None);
    assert_eq!(Fixed(u64::MAX).checked_mul(2), None);
    assert_eq!(Scalable(u64::MAX).checked_add(Scalable(1)), None);
}

#[test]
fn vector_store_and_allocation_sizes_preserve_vscale_and_padding() {
    let layout = DataLayout::default();
    for scalable in [false, true] {
        let vector = Type::Vector {
            count: 3,
            scalable,
            element: TypeRef::I8,
        };
        let size = |value| {
            if scalable {
                Scalable(value)
            } else {
                Fixed(value)
            }
        };
        assert_eq!(
            layout
                .type_size_in_bits(TypeTable::fixed(), &vector)
                .unwrap(),
            size(24)
        );
        assert_eq!(
            layout.type_store_size(TypeTable::fixed(), &vector).unwrap(),
            size(3)
        );
        assert_eq!(
            layout.type_alloc_size(TypeTable::fixed(), &vector).unwrap(),
            size(4)
        );
        assert_eq!(
            layout.abi_alignment(TypeTable::fixed(), &vector).unwrap(),
            4
        );
    }
    let vector = ty("<vscale x 3 x i8>");
    assert!(layout.size_in_bits(TypeTable::fixed(), &vector).is_err());
    assert!(layout.store_size(TypeTable::fixed(), &vector).is_err());
    assert!(layout.alloc_size(TypeTable::fixed(), &vector).is_err());
    assert_eq!(
        layout
            .type_store_size(TypeTable::fixed(), &ty("<vscale x 1 x i1>"))
            .unwrap(),
        Scalable(1)
    );
    assert_eq!(
        layout
            .type_size_in_bits(TypeTable::fixed(), &ty("[5 x <vscale x 3 x i8>]"))
            .unwrap(),
        Scalable(160)
    );
    assert_eq!(
        layout
            .type_alloc_size(TypeTable::fixed(), &ty("[0 x <vscale x 3 x i8>]"))
            .unwrap(),
        Scalable(0)
    );
    assert!(
        layout
            .type_alloc_size(
                TypeTable::fixed(),
                &ty("[18446744073709551615 x <vscale x 4 x i32>]")
            )
            .is_err()
    );
    let overridden = llparse::llvm_parse::parse_data_layout("v24:64").unwrap();
    assert_eq!(
        overridden
            .abi_alignment(TypeTable::fixed(), &vector)
            .unwrap(),
        8
    );
    assert_eq!(
        overridden
            .type_alloc_size(TypeTable::fixed(), &vector)
            .unwrap(),
        Scalable(8)
    );
}

#[test]
fn homogeneous_scalable_structs_have_scaled_offsets_and_fixed_structs_keep_old_api() {
    let layout = DataLayout::default();
    for spelling in [
        "{ <vscale x 3 x i8>, <vscale x 3 x i8> }",
        "<{ <vscale x 3 x i8>, <vscale x 3 x i8> }>",
    ] {
        let structure = ty(spelling);
        let alignment = if spelling.starts_with("<{") { 1 } else { 4 };
        assert_eq!(
            layout
                .type_struct_layout(TypeTable::fixed(), &structure)
                .unwrap(),
            StructLayout {
                size_bytes: Scalable(8),
                alignment,
                field_offsets: vec![Scalable(0), Scalable(4)],
            }
        );
        assert_eq!(
            layout
                .type_size_in_bits(TypeTable::fixed(), &structure)
                .unwrap(),
            Scalable(64)
        );
        assert!(
            layout
                .struct_layout(TypeTable::fixed(), &structure)
                .is_err()
        );
    }
    for spelling in [
        "{ i8, <vscale x 3 x i8> }",
        "{ <vscale x 3 x i8>, <vscale x 4 x i8> }",
        "{ { <vscale x 3 x i8>, <vscale x 3 x i8> } }",
    ] {
        assert!(
            layout
                .type_struct_layout(TypeTable::fixed(), &ty(spelling))
                .is_err(),
            "{spelling}"
        );
    }
    let fixed = ty("{ i8, i32 }");
    assert_eq!(
        layout.struct_layout(TypeTable::fixed(), &fixed).unwrap(),
        StructLayout {
            size_bytes: 8,
            alignment: 4,
            field_offsets: vec![0, 4]
        }
    );
    assert_eq!(
        layout
            .type_struct_layout(TypeTable::fixed(), &fixed)
            .unwrap(),
        StructLayout {
            size_bytes: Fixed(8),
            alignment: 4,
            field_offsets: vec![Fixed(0), Fixed(4)]
        }
    );
}

#[test]
fn named_vector_elements_and_struct_fields_resolve_through_layout_snapshot() {
    let mut module = Module::new();
    module.add_type_definition("Byte", Some(ty("i8"))).unwrap();
    module
        .add_type_definition("V", Some(ty("<vscale x 3 x %Byte>")))
        .unwrap();
    module
        .add_type_definition("S", Some(ty("{ %V, <vscale x 3 x i8> }")))
        .unwrap();
    let layout = DataLayout::for_module(&module);
    assert_eq!(
        layout
            .type_alloc_size(TypeTable::fixed(), &ty("%S"))
            .unwrap(),
        Scalable(8)
    );
    assert_eq!(
        layout
            .size_in_bits(TypeTable::fixed(), &ty("<4 x %Byte>"))
            .unwrap(),
        32
    );
    assert_eq!(
        layout
            .type_size_in_bits(TypeTable::fixed(), &ty("%V"))
            .unwrap(),
        Scalable(24)
    );
    assert_eq!(
        layout
            .type_struct_layout(TypeTable::fixed(), &ty("%S"))
            .unwrap()
            .field_offsets,
        vec![Scalable(0), Scalable(4)]
    );
    assert!(
        layout
            .type_alloc_size(TypeTable::fixed(), &ty("<4 x %S>"))
            .is_err()
    );
}

#[test]
fn register_and_target_extension_layouts_use_their_llvm_storage_rules() {
    let layout = DataLayout::default();
    assert_eq!(
        layout
            .size_in_bits(TypeTable::fixed(), &Type::X86Mmx)
            .unwrap(),
        64
    );
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &Type::X86Mmx)
            .unwrap(),
        8
    );
    assert_eq!(
        layout
            .abi_alignment(TypeTable::fixed(), &Type::X86Mmx)
            .unwrap(),
        8
    );
    assert_eq!(
        layout
            .size_in_bits(TypeTable::fixed(), &Type::X86Amx)
            .unwrap(),
        8192
    );
    assert_eq!(
        layout
            .alloc_size(TypeTable::fixed(), &Type::X86Amx)
            .unwrap(),
        1024
    );
    assert_eq!(
        layout
            .abi_alignment(TypeTable::fixed(), &Type::X86Amx)
            .unwrap(),
        64
    );
    let overridden = llparse::llvm_parse::parse_data_layout("p:32:32-v64:128-v16:64").unwrap();
    assert_eq!(
        overridden
            .store_size(TypeTable::fixed(), &Type::X86Mmx)
            .unwrap(),
        8
    );
    assert_eq!(
        overridden
            .alloc_size(TypeTable::fixed(), &Type::X86Mmx)
            .unwrap(),
        16
    );
    assert_eq!(
        overridden
            .abi_alignment(TypeTable::fixed(), &Type::X86Amx)
            .unwrap(),
        64
    );
    assert_eq!(
        overridden
            .type_size_in_bits(TypeTable::fixed(), &ty("target(\"spirv.Image\", void)"))
            .unwrap(),
        Fixed(32)
    );
    let count = ty("target(\"aarch64.svcount\")");
    assert_eq!(
        overridden
            .type_size_in_bits(TypeTable::fixed(), &count)
            .unwrap(),
        Scalable(16)
    );
    assert_eq!(
        overridden
            .type_store_size(TypeTable::fixed(), &count)
            .unwrap(),
        Scalable(2)
    );
    assert_eq!(
        overridden
            .type_alloc_size(TypeTable::fixed(), &count)
            .unwrap(),
        Scalable(8)
    );
    assert_eq!(
        overridden
            .abi_alignment(TypeTable::fixed(), &count)
            .unwrap(),
        8
    );
    assert_eq!(
        count.get().target_extension_layout(),
        Some(ty("<vscale x 16 x i1>").get().clone())
    );
    assert_eq!(Type::Integer(32).target_extension_layout(), None);
    assert!(
        overridden
            .type_alloc_size(TypeTable::fixed(), &ty("target(\"unknown\")"))
            .is_err()
    );
}
