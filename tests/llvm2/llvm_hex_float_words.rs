use llparse::{llvm_ir::*, llvm_parse, llvm_print};

#[test]
fn shortened_extended_hex_literals_follow_llvm_word_boundaries() {
    // Expected words follow pinned LLLexer::HexToIntPair/FP80HexToIntPair,
    // independently of the Rust printer (a symmetric codec bug would roundtrip).
    let pairs = [
        ("1", 0, 1),
        ("123456789ABCDEF", 0, 0x0123_4567_89ab_cdef),
        ("0123456789ABCDEF", 0x0123_4567_89ab_cdef, 0),
        ("0123456789ABCDEF1", 0x0123_4567_89ab_cdef, 1),
        (
            "0123456789ABCDEF123456789ABCDEF",
            0x0123_4567_89ab_cdef,
            0x0123_4567_89ab_cdef,
        ),
        (
            "0123456789ABCDEFFEDCBA9876543210",
            0x0123_4567_89ab_cdef,
            0xfedc_ba98_7654_3210,
        ),
    ];
    for (ty, prefix) in [(Type::Fp128, "0xL"), (Type::PpcFp128, "0xM")] {
        for &(digits, low, high) in &pairs {
            let expected = low | (high << 64);
            let text = format!("{prefix}{digits}");
            assert_eq!(
                llvm_parse::parse_floating_bits(&ty, &text),
                Some(expected),
                "{text}"
            );
            let canonical = llvm_print::format_floating_bits(&ty, expected).unwrap();
            assert_eq!(
                llvm_parse::parse_floating_bits(&ty, &canonical),
                Some(expected)
            );
        }
    }
    for (digits, high, low) in [
        ("1", 0x7fff_u128, 0_u128),
        ("1234", 0x7fff, 0),
        ("12345", 0x7fff, 5),
        ("123456789ABCDEF", 0x7fff, 0x0567_89ab_cdef),
        ("3FFF8000000000000000", 0x3fff, 0x8000_0000_0000_0000),
    ] {
        let text = format!("0xK{digits}");
        assert_eq!(
            llvm_parse::parse_floating_bits(&Type::X86Fp80, &text),
            Some((high << 64) | low),
            "{text}"
        );
    }
}

#[test]
fn shortened_words_reach_native_values_and_canonical_module_output() {
    let source = "@quad = global fp128 0xL0123456789ABCDEF1\n@ppc = global ppc_fp128 0xM0123456789ABCDEF\n@extended = global x86_fp80 0xK3FFF8\n";
    let module = llvm_parse::parse_module(source).unwrap();
    for ((_, global), bits) in module.globals().zip([
        (1_u128 << 64) | 0x0123_4567_89ab_cdef,
        0x0123_4567_89ab_cdef,
        (0x7fff_u128 << 64) | 8,
    ]) {
        let value = module
            .operand(global.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        assert_eq!(
            module.value(value).unwrap().constant(),
            Some(&Constant::Floating(bits))
        );
    }
    let printed = llvm_print::print_module(&module).unwrap();
    assert!(printed.contains("fp128 0xL0123456789ABCDEF0000000000000001"));
    assert!(printed.contains("ppc_fp128 0xM0123456789ABCDEF0000000000000000"));
    assert!(printed.contains("x86_fp80 0xK7FFF0000000000000008"));
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
}

#[test]
fn native_x87_construction_and_folding_share_apfloat_canonicalization() {
    let mut module = Module::new();
    for (raw, expected) in [
        (0_u128, 0_u128),
        (0x8000_0000_0000_0000_0000, 0x8000_0000_0000_0000_0000),
        (1, 1),
        (0x0000_8000_0000_0000_0000, 0x0001_8000_0000_0000_0000),
        (0x8000_8000_0000_0000_0000, 0x8001_8000_0000_0000_0000),
        (0x0001_0000_0000_0000_1234, 0x7fff_0000_0000_0000_1234),
        (0x9234_0000_0000_0000_1234, 0xffff_0000_0000_0000_1234),
        (0x7fff_0000_0000_0000_0000, 0x7fff_0000_0000_0000_0000),
        (0x7fff_8000_0000_0000_0000, 0x7fff_8000_0000_0000_0000),
        (0x7fff_8000_0000_0000_0001, 0x7fff_8000_0000_0000_0001),
    ] {
        let ty = Type::X86Fp80;
        let value = module
            .add_constant_value(ty.clone(), Constant::Floating(raw))
            .unwrap();
        assert_eq!(
            module.value(value).unwrap().constant(),
            Some(&Constant::Floating(expected))
        );
        assert_eq!(
            module
                .add_constant_value(ty.clone(), Constant::Floating(expected))
                .unwrap(),
            value
        );
        let input = module.add_integer_constant(Type::Integer(80), raw).unwrap();
        let cast = module
            .add_cast_constant(ty.clone(), Opcode::BitCast, input)
            .unwrap();
        assert_eq!(
            module.fold_scalar_constant(cast).unwrap(),
            ScalarConstantFold::Literal(Constant::Floating(expected))
        );
        assert_eq!(module.materialize_scalar_constant(cast).unwrap(), value);
        let spelling = llvm_print::format_floating_bits(&ty, raw).unwrap();
        assert_eq!(
            llvm_parse::parse_floating_bits(&ty, &spelling),
            Some(expected)
        );
    }
    module.verify().unwrap();
}

#[test]
fn hex_payloads_require_ascii_digits_and_bounded_word_counts() {
    for (ty, prefix, limit) in [
        (Type::Fp128, "0xL", 32),
        (Type::PpcFp128, "0xM", 32),
        (Type::X86Fp80, "0xK", 20),
    ] {
        for invalid in [
            "".to_string(),
            "+1".to_string(),
            "-1".to_string(),
            "1_2".to_string(),
            "é12".to_string(),
            "1é2".to_string(),
            "G".to_string(),
            "0".repeat(limit + 1),
        ] {
            let text = format!("{prefix}{invalid}");
            assert_eq!(llvm_parse::parse_floating_bits(&ty, &text), None, "{text}");
            assert!(
                llvm_parse::parse_module(format!(
                    "@x = global {name} {text}\n",
                    name = match ty {
                        Type::Fp128 => "fp128",
                        Type::PpcFp128 => "ppc_fp128",
                        _ => "x86_fp80",
                    }
                ))
                .is_err()
            );
        }
    }
    for (ty, text) in [
        (Type::Half, "0xH+1"),
        (Type::BFloat, "0xR+1"),
        (Type::Float, "f0x+1"),
        (Type::Double, "0x+1"),
        (Type::Fp128, "0xM1"),
        (Type::PpcFp128, "0xL1"),
    ] {
        assert_eq!(llvm_parse::parse_floating_bits(&ty, text), None, "{text}");
    }
}

#[test]
fn f0x_words_carry_the_bits_of_any_floating_type_by_digit_count() {
    // Python's printer writes its floating constants so: as many hex digits as the type has bits / 4.
    for (ty, text, bits) in [
        (Type::Half, "f0x3C00", 0x3C00u128),
        (Type::BFloat, "f0x3F80", 0x3F80),
        (Type::Float, "f0x3F800000", 0x3F80_0000),
        (Type::Double, "f0x400921FB54524550", 0x4009_21FB_5452_4550),
        (
            Type::X86Fp80,
            "f0x3FFF8000000000000000",
            0x3FFF_8000_0000_0000_0000,
        ),
        (
            Type::Fp128,
            "f0x3FFF0000000000000000000000000000",
            0x3FFF_0000_0000_0000_0000_0000_0000_0000,
        ),
    ] {
        assert_eq!(
            llvm_parse::parse_floating_bits(&ty, text),
            Some(bits),
            "{text}"
        );
    }
    for (ty, text) in [
        (Type::Float, "f0x3F8000"),
        (Type::Float, "f0x3F80000000"),
        (Type::Double, "f0x3F800000"),
        (Type::Half, "f0x3F800000"),
        (Type::Double, "f0x40092zFB54524550"),
        (Type::Integer(32), "f0x3F800000"),
    ] {
        assert_eq!(llvm_parse::parse_floating_bits(&ty, text), None, "{text}");
    }
    let module = llvm_parse::parse_module(
        "define double @f(double %a) {\n  %r = fdiv double %a, f0x400921FB54524550\n  ret double %r\n}\n",
    );
    assert!(module.is_ok(), "{module:?}");
}

#[test]
fn a_nan_written_as_a_double_fits_a_narrower_type_only_without_lost_payload_bits() {
    // As LLVM's APFloat and Python's float_format.convert (test_nan_payload_must_fit).
    for (constant, valid) in [
        ("float 0x7FF8000020000000", true),
        ("float 0x7FF4000000000000", true),
        ("float 0x7FF8000000000042", false),
        ("float 0x7FF0000000000001", false),
        ("half 0x7FF8000000000001", false),
    ] {
        let parsed = llvm_parse::parse_module(format!("@g = global {constant}\n"));
        assert_eq!(parsed.is_ok(), valid, "{constant}");
    }
}
