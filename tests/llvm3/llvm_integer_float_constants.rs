use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Constant, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};
use num_bigint::BigInt;

fn formats() -> Vec<(Type, &'static str, u32, u32)> {
    vec![
        (Type::Half, "half", 11, 15),
        (Type::BFloat, "bfloat", 8, 127),
        (Type::Float, "float", 24, 127),
        (Type::Double, "double", 53, 1023),
        (Type::X86Fp80, "x86_fp80", 64, 16383),
        (Type::Fp128, "fp128", 113, 16383),
    ]
}
#[test]
fn exact_integer_floats_have_native_encodings_and_shared_identity() {
    let mut m = Module::new();
    for (ty, expected) in [
        (Type::Half, 0x3c00_u128),
        (Type::BFloat, 0x3f80),
        (Type::Float, 0x3f80_0000),
        (Type::Double, 0x3ff0_0000_0000_0000),
        (Type::X86Fp80, (0x3fff_u128 << 64) | (1_u128 << 63)),
        (Type::Fp128, 0x3fff_u128 << 112),
    ] {
        let value = m
            .add_exact_integer_float_constant(ty.clone(), 1)
            .unwrap()
            .unwrap();
        assert_eq!(
            m.value(value).unwrap().constant(),
            Some(&Constant::Floating(expected))
        );
        assert_eq!(
            m.add_constant_value(ty.clone(), Constant::Floating(expected))
                .unwrap(),
            value
        );
        assert_eq!(
            m.add_exact_integer_float_constant(ty.clone(), 1).unwrap(),
            Some(value)
        );
        let negative = m
            .add_exact_integer_float_constant(ty.clone(), -1)
            .unwrap()
            .unwrap();
        assert_eq!(
            m.value(negative).unwrap().constant(),
            Some(&Constant::Floating(
                expected | (1_u128 << (ty.floating_bit_width().unwrap() - 1))
            ))
        );
        let zero = m
            .add_exact_integer_float_constant(ty.clone(), 0)
            .unwrap()
            .unwrap();
        assert_eq!(
            m.add_constant_value(ty, Constant::ZeroInitializer).unwrap(),
            zero
        );
    }
    m.verify().unwrap();
}
#[test]
fn precision_and_exponent_limits_decline_without_mutating_the_module() {
    let mut m = Module::new();
    for (ty, _, precision, max_exponent) in formats() {
        assert_eq!(ty.floating_precision(), Some(precision));
        let limit = BigInt::from(1) << precision;
        for number in [
            BigInt::from(0),
            BigInt::from(1),
            &limit - 1_u8,
            limit.clone(),
            -&limit,
            (BigInt::from(1) << (precision + 2)) + 8,
            ((BigInt::from(1) << precision) - 1_u8) << (max_exponent + 1 - precision),
        ] {
            assert!(
                m.add_exact_integer_float_constant(ty.clone(), number.clone())
                    .unwrap()
                    .is_some(),
                "{ty:?}: {number}"
            );
        }
        for number in [
            &limit + 1_u8,
            -(&limit + 1_u8),
            (BigInt::from(1) << (max_exponent + 1)),
        ] {
            m.intern(ty.clone());
            let before = format!("{m:?}");
            assert!(
                m.add_exact_integer_float_constant(ty.clone(), number)
                    .unwrap()
                    .is_none(),
                "{ty:?}"
            );
            assert_eq!(format!("{m:?}"), before);
        }
    }
    assert_eq!(Type::PpcFp128.floating_precision(), None);
    assert_eq!(Type::Integer(32).floating_precision(), None);
    m.intern(Type::PpcFp128);
    let before = format!("{m:?}");
    assert!(
        m.add_exact_integer_float_constant(Type::PpcFp128, 1)
            .unwrap()
            .is_none()
    );
    assert_eq!(format!("{m:?}"), before);
    for ty in [
        Type::Void,
        Type::Integer(32),
        Type::Vector {
            count: 2,
            scalable: false,
            element: TypeRef::FLOAT,
        },
    ] {
        m.intern(ty.clone());
        let before = format!("{m:?}");
        assert_eq!(
            m.add_exact_integer_float_constant(ty, 1),
            Err(IrError::InvalidConstant)
        );
        assert_eq!(format!("{m:?}"), before);
    }
}

#[test]
fn native_encodings_match_llvm_integer_conversion_without_host_float_rounding() {
    let mut source = String::new();
    let mut cases = vec![];
    for (ty, name, precision, maximum) in formats() {
        let edge = BigInt::from(1) << precision;
        let largest = ((BigInt::from(1) << precision) - 1_u8) << (maximum + 1 - precision);
        for value in [
            BigInt::from(0),
            BigInt::from(1),
            BigInt::from(-1),
            &edge - 1_u8,
            edge.clone(),
            -(&edge - 1_u8),
            (BigInt::from(1) << (precision + 2)) + 8,
            largest.clone(),
            -largest,
        ] {
            let index = cases.len();
            let width = value.bits() + 2;
            let storage = ty.floating_bit_width().unwrap();
            source.push_str(&format!("define i1 @check{index}() {{\nentry:\n %actual = sitofp i{width} {value} to {name}\n %actual.bits = bitcast {name} %actual to i{storage}\n %expected.bits = bitcast {name} 0.0 to i{storage}\n %ok = icmp eq i{storage} %actual.bits, %expected.bits\n ret i1 %ok\n}}\n"));
            cases.push((ty.clone(), value));
        }
    }
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let functions: Vec<_> = m.functions().map(|(f, _)| f).collect();
    for ((ty, value), f) in cases.into_iter().zip(functions) {
        let literal = m
            .add_exact_integer_float_constant(ty, value)
            .unwrap()
            .unwrap();
        let block = m.function(f).unwrap().blocks()[0];
        let expected = *m
            .block(block)
            .unwrap()
            .instructions()
            .iter()
            .find(|&&i| {
                m.instruction(i).unwrap().opcode == Opcode::BitCast
                    && m.instruction(i)
                        .unwrap()
                        .result
                        .is_some_and(|v| m.name_str(v).unwrap() == Some("expected.bits"))
            })
            .unwrap();
        m.set_operand(m.instruction(expected).unwrap().operands()[0], literal)
            .unwrap();
    }
    m.verify().unwrap();
    let text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    let path =
        std::env::temp_dir().join(format!("llparse-integer-floats-{}.ll", std::process::id()));
    std::fs::write(&path, text).unwrap();
    let result = std::process::Command::new(opt)
        .args(["-passes=verify,instcombine,verify", "-S"])
        .arg(&path)
        .args(["-o", "-"])
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    let folded = llvm_parse::parse_module(String::from_utf8(result.stdout).unwrap()).unwrap();
    let mut checks = 0;
    for (_, f) in folded.functions() {
        let block = folded.block(f.blocks()[0]).unwrap();
        assert_eq!(block.instructions().len(), 1);
        let ret = folded.instruction(block.instructions()[0]).unwrap();
        assert_eq!(ret.opcode, Opcode::Ret);
        let result = folded.operand(ret.operands()[0]).unwrap().value.unwrap();
        assert_eq!(
            folded.value(result).unwrap().constant(),
            Some(&Constant::Bool(true))
        );
        checks += 1;
    }
    assert_eq!(checks, 54);
    std::fs::remove_file(path).unwrap();
}

#[test]
fn numeric_float_construction_resolves_module_type_aliases() {
    let mut m = llvm_parse::parse_module("%F = type fp128\n").unwrap();
    let alias = m.named_type_ref(m.named_type_id("F").unwrap()).unwrap();
    let value = m
        .add_exact_integer_float_constant(alias, (BigInt::from(1) << 113) - 1_u8)
        .unwrap()
        .unwrap();
    assert_eq!(m.value(value).unwrap().ty, alias);
    assert!(matches!(
        m.value(value).unwrap().constant(),
        Some(Constant::Floating(_))
    ));
    m.verify().unwrap();
}
