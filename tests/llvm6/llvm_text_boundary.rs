// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::TypeTable;
use llparse::llvm_ir::{Constant, IntegerValue, IrError, Module, Type, ValueName};
use llparse::{llvm_parse, llvm_print};
use num_bigint::BigInt;

#[test]
fn integer_readers_preserve_decimal_and_llvm_hexadecimal_grammars() {
    for (source, expected) in [
        ("-000", 0),
        ("-00042", -42),
        ("u0xff", 255),
        ("s0xff", -1),
        ("s0x080", -128),
        ("u0x080", 128),
        ("s0x7f", -1),
        ("s0x1", -1),
        ("s0x0008", -8),
        ("s0x0", 0),
        ("s0x000", 0),
        ("u0x8000", 32768),
        ("s0x8000", -32768),
    ] {
        let integer = llvm_parse::parse_integer_literal(source).unwrap();
        assert_eq!(integer, IntegerValue::from(expected));
        assert_eq!(integer.is_zero(), expected == 0);
        assert_eq!(integer.is_negative(), expected < 0);
        assert_eq!(integer.as_bigint(), &BigInt::from(expected));
    }
    for source in [
        "", "-", "+1", " 1", "1 ", "1_000", "--1", "0xff", "u0x", "s0xgg", "１",
    ] {
        assert!(
            llvm_parse::parse_integer_literal(source).is_none(),
            "{source:?}"
        );
    }
    assert!(llvm_parse::parse_decimal_integer("u0x1").is_none());
    let wide = llvm_parse::parse_integer_literal("u0x100000000000000000000000000000000").unwrap();
    assert_eq!(wide.as_bigint(), &(BigInt::from(1) << 128_u32));
    assert!(wide.to_usize().is_none());
    let wide_signed =
        llvm_parse::parse_integer_literal("s0x100000000000000000000000000000000").unwrap();
    assert_eq!(wide_signed.as_bigint(), &-(BigInt::from(1) << 128_u32));
}

#[test]
fn signed_hex_tokens_use_active_width_before_the_llvm_type_width() {
    let mut module = Module::new();
    let negative =
        llvm_parse::add_literal_constant(&mut module, Type::Integer(16), "s0x0080").unwrap();
    assert_eq!(
        negative,
        module
            .add_integer_constant(Type::Integer(16), -128)
            .unwrap()
    );
    let positive =
        llvm_parse::add_literal_constant(&mut module, Type::Integer(16), "u0x0080").unwrap();
    assert_ne!(negative, positive);
    let source = "@s = constant i16 s0x0080\n@u = constant i16 u0x0080\n@small = constant i4 s0x0080\ndefine i32 @f() {\nentry:\n ret i32 s0x7f\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("@s = constant i16 -128"));
    assert!(printed.contains("@u = constant i16 128"));
    assert!(printed.contains("@small = constant i4 0"));
    assert!(printed.contains("ret i32 -1"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn reader_literals_intern_using_native_width_and_type_checks() {
    let mut module = Module::new();
    let source = llvm_parse::add_literal_constant(&mut module, Type::Integer(8), "u0x1ff").unwrap();
    assert_eq!(
        source,
        module.add_integer_constant(Type::Integer(8), -1).unwrap()
    );
    let boolean = llvm_parse::add_literal_constant(&mut module, Type::Integer(1), "s0xff").unwrap();
    assert_eq!(
        boolean,
        module
            .add_constant_value(Type::Integer(1), Constant::Bool(true))
            .unwrap()
    );
    let before = module.values().count();
    for (ty, text) in [
        (Type::Void, "undef"),
        (Type::Integer(0), "0"),
        (Type::Integer(32), "null"),
        (Type::Float, "1.0e+100"),
    ] {
        assert!(llvm_parse::add_literal_constant(&mut module, ty, text).is_err());
        assert_eq!(module.values().count(), before);
    }
    module.verify().unwrap();
}

#[test]
fn source_name_codecs_keep_byte_names_distinct_from_numeric_slots() {
    assert_eq!(
        llvm_parse::parse_value_name("42", false),
        Some(ValueName::Number(42))
    );
    let named = llvm_parse::parse_value_name("\"42\"", false).unwrap();
    assert_eq!(named, ValueName::Named(b"42".to_vec()));
    assert_eq!(
        llvm_parse::parse_value_name(named.to_string(), false),
        Some(named)
    );
    assert!(llvm_parse::parse_value_name("1st", false).is_none());
    assert_eq!(
        llvm_parse::parse_value_name("1st", true),
        Some(ValueName::Named(b"1st".to_vec()))
    );
    for bytes in [
        vec![0xff, b'"', b'\\'],
        vec![],
        b"0".to_vec(),
        b"a b".to_vec(),
    ] {
        let text = llvm_print::format_llvm_bytes(&bytes);
        assert_eq!(llvm_parse::decode_llvm_bytes(&text), Some(bytes));
    }
    let metadata = llvm_parse::parse_metadata_name("\\31\\FF").unwrap();
    assert_eq!(metadata.as_bytes(), &[b'1', 0xff]);
    assert_eq!(
        llvm_parse::parse_metadata_name(metadata.to_string()),
        Some(metadata)
    );
    assert!(llvm_parse::parse_comdat_name("42").is_none());
    let comdat = llvm_parse::parse_comdat_name("\"42\"").unwrap();
    assert_eq!(
        llvm_parse::parse_comdat_name(comdat.to_string()),
        Some(comdat)
    );
    assert_ne!(
        llvm_parse::parse_type_name("42"),
        llvm_parse::parse_type_name("\"42\"")
    );
}

#[test]
fn literal_printer_and_reader_preserve_exact_floating_and_byte_encodings() {
    for (ty, width, bits) in [
        (Type::Half, 16, 0x8000_u128),
        (Type::BFloat, 16, 0x7fc1),
        (Type::Float, 32, 0x7f80_0001),
        (Type::Double, 64, 0x8000_0000_0000_0000),
        (Type::X86Fp80, 80, 0x3fff_8000_0000_0000_0001),
        (Type::Fp128, 128, 1_u128 << 127),
        (Type::PpcFp128, 128, 0x3ff0_0000_0000_0000),
    ] {
        assert_eq!(ty.floating_bit_width(), Some(width));
        let spelling = llvm_print::format_floating_bits(&ty, bits).unwrap();
        assert_eq!(
            llvm_parse::parse_literal_constant(TypeTable::fixed(), &ty, &spelling),
            Some(Constant::Floating(bits))
        );
    }
    assert_eq!(Type::Integer(32).floating_bit_width(), None);
    let constant = Constant::ByteString(vec![0, b'"', b'\\', 0xff]);
    let spelling = llvm_print::literal_spelling(&constant).unwrap();
    let ty = Type::Array {
        count: 4,
        element: TypeRef::I8,
    };
    assert_eq!(
        llvm_parse::parse_literal_constant(TypeTable::fixed(), &ty, &spelling),
        Some(constant)
    );
}

#[cfg(debug_assertions)]
#[test]
fn staged_type_validation_and_printing_share_the_semantic_ownership_checks() {
    let mut module = Module::new();
    let pending = Type::Named("later".into());
    module.validate_type_structure(&pending).unwrap();
    assert!(module.validate_type(&pending).is_err());
    assert_eq!(
        llvm_print::display_type(&module, &pending)
            .unwrap()
            .to_string(),
        "%later"
    );
    let node = module.declare_struct("node").unwrap();
    let native = module.named_type_ref(node).unwrap();
    assert_eq!(
        llvm_print::display_type(&module, &native)
            .unwrap()
            .to_string(),
        "%node"
    );
    let source = llvm_parse::parse_type("%\"node\"").unwrap().0;
    assert_eq!(module.bind_type(&source).unwrap(), native);
    let mut other = Module::new();
    let foreign = Type::Identified(other.declare_struct("node").unwrap());
    assert_eq!(
        module.validate_type_structure(&foreign),
        Err(IrError::ForeignHandle)
    );
    assert!(matches!(
        llvm_print::display_type(&module, &foreign),
        Err(IrError::ForeignHandle)
    ));
    assert_eq!(
        module.validate_type_structure(&Type::Integer(0)),
        Err(IrError::InvalidType)
    );
}

#[test]
fn fp_masks_have_native_bits_and_io_only_compound_spelling() {
    use llparse::llvm_ir::{FpClass, FpClassMask};
    for bits in 0..=1023 {
        let mask = FpClassMask::from_bits(bits).unwrap();
        assert_eq!(
            llvm_parse::parse_fp_class_mask(llvm_print::format_fp_class_mask(mask)),
            Some(mask)
        );
        assert_eq!(mask.contains(FpClass::NegativeZero), bits & 32 != 0);
    }
    for text in ["nan nzero", "u0x23", "35"] {
        assert_eq!(
            llvm_parse::parse_fp_class_mask(text),
            FpClassMask::from_bits(35)
        );
    }
    for text in [
        "",
        "none",
        "1024",
        "u0x400",
        "+1",
        "-1",
        "nan 1",
        "nan\u{a0}zero",
    ] {
        assert!(llvm_parse::parse_fp_class_mask(text).is_none(), "{text:?}");
    }
    assert!(llvm_parse::parse_module("declare nofpclass(0) float @f()\n").is_err());
    let module = llvm_parse::parse_module("declare nofpclass(u0x23) float @f()\n").unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("nofpclass(nan nzero)"));
}

#[test]
fn calling_conventions_roundtrip_all_numeric_identities_and_native_vector_lengths() {
    use llparse::llvm_ir::CallingConvention as C;
    for number in 0..=1023 {
        let cc = C::from_number(number).unwrap();
        assert_eq!(
            llvm_parse::parse_calling_convention(&llvm_print::format_calling_convention(cc)),
            Some(cc)
        );
    }
    for shift in 5..=16 {
        let length = 1 << shift;
        let cc = C::from_riscv_vector_length(length).unwrap();
        assert_eq!(cc.riscv_vector_length(), Some(length));
        let spelling = format!("riscv_vls_cc ( {length} )");
        assert_eq!(llvm_parse::parse_calling_convention(&spelling), Some(cc));
        let module = llvm_parse::parse_module(format!("declare {spelling} void @f()\n")).unwrap();
        let printed = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
            printed
        );
    }
    for length in [0, 16, 33, 65537, 131072, u32::MAX] {
        assert_eq!(C::from_riscv_vector_length(length), None);
    }
    for spelling in [
        "riscv_vls_cc(+256)",
        "riscv_vls_cc(-256)",
        "riscv_vls_cc(33)",
        "riscv_vls_cc()",
        "cc 1024",
        "cc +42",
        "cc -1",
    ] {
        assert!(
            llvm_parse::parse_calling_convention(spelling).is_none(),
            "{spelling}"
        );
        assert!(
            llvm_parse::parse_module(format!("declare {spelling} void @f()\n")).is_err(),
            "{spelling}"
        );
    }
}

#[test]
fn metadata_tuples_need_their_exclamation_mark() {
    // As LLVM's and Python's readers: a tuple is `!{...}`; the bare `{...}` of old IR is no
    // metadata.
    assert!(llvm_parse::parse_module("!0 = {i32 7, {i64 9}}\n").is_err());
    let canonical = llvm_parse::parse_module("!0 = !{i32 7, !{i64 9}}\n").unwrap();
    let printed = llvm_print::print_module(&canonical).unwrap();
    assert!(printed.contains("!0 = !{i32 7, !{i64 9}}"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}
