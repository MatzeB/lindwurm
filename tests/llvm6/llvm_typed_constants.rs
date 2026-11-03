use llparse::llvm_ir::{Constant, IntegerValue, Module, Type};
use llparse::{llvm_parse, llvm_print};
use num_bigint::BigInt;

#[test]
fn numeric_construction_preserves_sign_and_limb_boundaries_without_source_text() {
    for exponent in [0_u32, 1, 2, 3, 9, 32, 100] {
        let boundary = BigInt::from(1_000_000_000_u32).pow(exponent);
        for delta in [-1_i32, 0, 1] {
            let magnitude = &boundary + delta;
            for value in [magnitude.clone(), -magnitude] {
                let integer = IntegerValue::from_bigint(&value);
                assert_eq!(integer.to_bigint(), value);
                if value == BigInt::from(0) {
                    assert_eq!(integer, IntegerValue::from(0));
                    assert_eq!(integer.to_usize(), Some(0));
                }
            }
        }
    }
    macro_rules! boundaries {
        ($($ty:ty),+) => {$(
            for value in [<$ty>::MIN, <$ty>::MAX] {
                assert_eq!(IntegerValue::from(value).to_bigint(), BigInt::from(value));
            }
        )+};
    }
    boundaries!(
        i8, i16, i32, i64, i128, isize, u8, u16, u32, u64, u128, usize
    );
}

#[test]
fn typed_integer_builder_wraps_at_actual_width_and_shares_normalized_values() {
    let mut module = Module::new();
    for bits in [2, 8, 32, 64, 65, 128, 129, 512] {
        let ty = Type::Integer(bits);
        let modulus = BigInt::from(1) << bits;
        let minus_one = module.add_integer_constant(ty.clone(), -1).unwrap();
        for n in [&modulus - 1, -&modulus - 1] {
            assert_eq!(
                module
                    .add_integer_constant(ty.clone(), IntegerValue::from_bigint(&n))
                    .unwrap(),
                minus_one
            );
        }
        let zero = module.add_integer_constant(ty.clone(), 0_u128).unwrap();
        assert_eq!(
            zero,
            module
                .add_integer_constant(ty.clone(), IntegerValue::from_bigint(&modulus))
                .unwrap()
        );
        assert_eq!(
            zero,
            module
                .add_constant_value(ty, Constant::ZeroInitializer)
                .unwrap()
        );
    }
    for (n, expected) in [(0, false), (1, true), (2, false), (-1, true), (-2, false)] {
        let value = module.add_integer_constant(Type::Integer(1), n).unwrap();
        assert_eq!(
            module.value(value).unwrap().constant,
            Some(Constant::Bool(expected))
        );
        assert_eq!(
            value,
            module
                .add_constant_value(Type::Integer(1), Constant::Bool(expected))
                .unwrap()
        );
    }
    module.verify().unwrap();
}

#[test]
fn zero_initializers_normalize_without_parsing_and_keep_exact_float_bits() {
    let mut module = Module::new();
    for ty in [
        Type::Half,
        Type::BFloat,
        Type::Float,
        Type::Double,
        Type::X86Fp80,
        Type::Fp128,
        Type::PpcFp128,
    ] {
        let zero = module
            .add_constant_value(ty.clone(), Constant::ZeroInitializer)
            .unwrap();
        assert_eq!(
            module.value(zero).unwrap().constant,
            Some(Constant::Floating(0))
        );
        assert_eq!(
            zero,
            module
                .add_constant_value(ty, Constant::Floating(0))
                .unwrap()
        );
    }
    let negative_zero = module
        .add_constant_value(Type::Float, Constant::Floating(1 << 31))
        .unwrap();
    let positive_zero = module
        .add_constant_value(Type::Float, Constant::ZeroInitializer)
        .unwrap();
    assert_ne!(positive_zero, negative_zero);
    for address_space in [0, 1, 42] {
        let ty = Type::Pointer { address_space };
        assert_eq!(
            module
                .add_constant_value(ty.clone(), Constant::ZeroInitializer)
                .unwrap(),
            module.add_constant_value(ty, Constant::Null).unwrap()
        );
    }
    for ty in [
        Type::Array {
            count: 3,
            element: Box::new(Type::Integer(8)),
        },
        Type::Vector {
            count: 4,
            scalable: true,
            element: Box::new(Type::Integer(32)),
        },
        Type::Struct {
            fields: vec![Type::Double, Type::Integer(32)],
            packed: false,
        },
    ] {
        let zero = module
            .add_constant_value(ty, Constant::ZeroInitializer)
            .unwrap();
        assert_eq!(
            module.value(zero).unwrap().constant,
            Some(Constant::ZeroInitializer)
        );
    }
    module.verify().unwrap();
}

#[test]
fn typed_integer_builder_rejects_noninteger_and_invalid_types_without_values() {
    let mut module = Module::new();
    for ty in [
        Type::Float,
        Type::Pointer { address_space: 0 },
        Type::Integer(0),
        Type::Void,
        Type::Vector {
            count: 2,
            scalable: false,
            element: Box::new(Type::Integer(32)),
        },
    ] {
        assert!(module.add_integer_constant(ty, 1).is_err());
        assert_eq!(module.values().count(), 0);
    }
}

#[test]
fn native_constant_edits_reach_the_printer_through_live_operand_links() {
    let mut module = Module::new();
    let ty = Type::Integer(129);
    let global = module
        .add_global_definition("wide", ty.clone(), false)
        .unwrap();
    let slot = module.global(global).unwrap().initializer.unwrap();
    let original = module.add_integer_constant(ty.clone(), 0).unwrap();
    module.set_operand(slot, original).unwrap();
    let negative = -(BigInt::from(1) << 100_u32) + 1;
    let replacement = module
        .add_integer_constant(ty, IntegerValue::from_bigint(&negative))
        .unwrap();
    module.replace_all_uses(original, replacement).unwrap();
    assert!(module.value(original).unwrap().uses().is_empty());
    assert_eq!(module.value(replacement).unwrap().uses(), &[slot]);
    module.verify().unwrap();
    let printed = llvm_print::print_module(&module).unwrap();
    let reparsed = llvm_parse::parse_module(&printed).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), printed);
    let initializer = reparsed.globals().next().unwrap().1.initializer.unwrap();
    let value = reparsed.operand(initializer).unwrap().value.unwrap();
    assert_eq!(
        reparsed.value(value).unwrap().constant,
        module.value(replacement).unwrap().constant
    );
}
