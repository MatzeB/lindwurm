use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{DataLayout, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/layout_target_properties.ll");

fn ty(source: &str) -> llparse::llvm_ir::OwnedType {
    llvm_parse::parse_type(source).unwrap().0
}

#[test]
fn native_width_queries_use_the_explicit_list_without_alignment_inference() {
    let empty = DataLayout::default();
    assert!(empty.native_integer_widths().is_empty());
    assert!(!empty.is_native_integer(64));
    assert!(!empty.fits_native_integer(0));
    let layout = llvm_parse::parse_data_layout("i64:64-n32:8:16-n64:32").unwrap();
    assert_eq!(layout.native_integer_widths(), [32, 8, 16, 64, 32]);
    for width in [8, 16, 32, 64] {
        assert!(layout.is_native_integer(width));
    }
    for width in [0, 1, 24, 63, 65, u64::MAX] {
        assert!(!layout.is_native_integer(width));
    }
    for width in [0, 1, 24, 64] {
        assert!(layout.fits_native_integer(width));
    }
    for width in [65, u64::MAX] {
        assert!(!layout.fits_native_integer(width));
    }
    // LLVM stores unsigned native widths independently of IR IntegerType's
    // narrower width bound. Queries must not truncate large inputs.
    let largest = llvm_parse::parse_data_layout("n4294967295").unwrap();
    assert!(largest.is_native_integer(u64::from(u32::MAX)));
    assert!(!largest.is_native_integer(u64::from(u32::MAX) + 1));
    assert!(!largest.fits_native_integer(u64::from(u32::MAX) + 1));
}

#[test]
fn non_integrality_is_explicit_and_independent_of_pointer_layout_fallback() {
    let layout = llvm_parse::parse_data_layout("p:64:64-p3:128:128:128:32-ni:3:5-ni:5:7").unwrap();
    assert_eq!(layout.non_integral_address_spaces(), [3, 5, 5, 7]);
    for address_space in [3, 5, 7] {
        assert!(layout.is_non_integral_address_space(address_space));
        assert!(layout.is_non_integral_pointer_type(&Type::Pointer { address_space }));
    }
    for address_space in [0, 1, 4, u32::MAX] {
        assert!(!layout.is_non_integral_address_space(address_space));
        assert!(!layout.is_non_integral_pointer_type(&Type::Pointer { address_space }));
    }
    assert!(layout.is_non_integral_pointer_type(&Type::TypedPointer {
        pointee: TypeRef::I8,
        address_space: 5,
    }));
    for source in [
        "i64",
        "void",
        "[2 x ptr addrspace(3)]",
        "<2 x ptr addrspace(3)>",
        "<vscale x 2 x ptr addrspace(3)>",
    ] {
        assert!(!layout.is_non_integral_pointer_type(ty(source).get()));
    }
    assert_eq!(layout.pointer_size_bits(3).unwrap(), 128);
    assert_eq!(layout.index_size_bits(3).unwrap(), 32);
    assert_eq!(layout.pointer_size_bits(5).unwrap(), 64);
    assert_eq!(layout.index_size_bits(5).unwrap(), 64);
    assert_eq!(layout.pointer_size_bits(4).unwrap(), 64);
    // Local LLVM's ni reader accepts unsigned spaces, unlike p directives'
    // 24-bit bound. Such entries cannot occur in an actual valid pointer type.
    let high = llvm_parse::parse_data_layout("ni:4294967295").unwrap();
    assert!(high.is_non_integral_address_space(u32::MAX));
    assert!(high.pointer_size_bits(u32::MAX).is_err());
}

#[test]
fn snapshots_roundtrip_properties_and_allow_existing_non_integral_casts() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    module.verify().unwrap();
    let before = DataLayout::for_module(&module);
    let printed = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
    let after = DataLayout::for_module(&reparsed);
    assert_eq!(
        after.native_integer_widths(),
        before.native_integer_widths()
    );
    assert_eq!(
        after.non_integral_address_spaces(),
        before.non_integral_address_spaces()
    );
    module.set_target_data_layout(llvm_parse::parse_data_layout("n16-ni:2").unwrap());
    let replacement = DataLayout::for_module(&module);
    assert_eq!(replacement.native_integer_widths(), [16]);
    assert_eq!(replacement.non_integral_address_spaces(), [2]);
    assert!(before.is_native_integer(64));
    assert!(before.is_non_integral_address_space(3));
    assert!(!replacement.is_native_integer(64));
    assert!(!replacement.is_non_integral_address_space(3));
    module.verify().unwrap();
}

#[test]
fn required_tokens_and_unsigned_bounds_are_checked() {
    for specification in [
        "n",
        "n0",
        "n8:",
        "n8::16",
        "n-1",
        "n4294967296",
        "ni",
        "ni:",
        "ni:0",
        "ni:1:",
        "ni:1::2",
        "ni:4294967296",
        "ni:-1",
    ] {
        assert!(
            llvm_parse::parse_data_layout(specification).is_err(),
            "{specification}"
        );
    }
    let defaults = DataLayout::default();
    assert!(defaults.non_integral_address_spaces().is_empty());
    assert!(!defaults.is_non_integral_address_space(0));
}
