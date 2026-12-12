// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, IntegerConstantFold, IrError, Module, ShuffleMaskLane, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/vector_integer_folding.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn global(module: &Module, index: usize) -> ValueId {
    module
        .operand(module.globals().nth(index).unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}
fn number(text: &str) -> IntegerConstantFold {
    IntegerConstantFold::Value(llvm_parse::parse_decimal_integer(text).unwrap())
}
fn mask(module: &Module, index: usize) -> ValueId {
    let (_, function) = module.functions().nth(index).unwrap();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    module
        .operand(module.instruction(instruction).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap()
}

#[test]
fn vector_arithmetic_and_truncation_fold_by_lane_without_changing_ir() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    for (index, expected) in [
        (
            0,
            [
                number("-128"),
                number("0"),
                IntegerConstantFold::Undef,
                IntegerConstantFold::Poison,
            ],
        ),
        (
            1,
            [
                number("1"),
                number("-1"),
                IntegerConstantFold::Undef,
                IntegerConstantFold::Poison,
            ],
        ),
    ] {
        for (lane, expected) in expected.into_iter().enumerate() {
            assert_eq!(
                module.fold_integer_vector_lane(global(&module, index), lane as u64),
                Ok(expected)
            );
        }
    }
    assert_eq!(
        module.fold_integer_vector_lane(mask(&module, 1), 3),
        Ok(number("0"))
    );
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 2), 0),
        Ok(IntegerConstantFold::Unevaluated)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn vector_comparisons_distinguish_signed_and_unsigned_element_widths() {
    for (predicate, expected) in [
        ("ult", ["0", "-1"]),
        ("slt", ["-1", "-1"]),
        ("eq", ["0", "0"]),
    ] {
        // Retained legacy constexpr syntax; the native predicate is an enum.
        let source = format!(
            "@cmp = global <2 x i1> icmp {predicate} (<2 x i65> <i65 -1, i65 1>, <2 x i65> <i65 0, i65 2>)\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        for (lane, expected) in expected.into_iter().enumerate() {
            assert_eq!(
                module.fold_integer_vector_lane(global(&module, 0), lane as u64),
                Ok(number(expected))
            );
        }
        stable(&module);
    }
}

#[test]
fn vector_expression_masks_validate_transitive_edits_and_final_batches() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let mask = mask(&module, 0);
    for (lane, expected) in [
        ShuffleMaskLane::Index(0),
        ShuffleMaskLane::Index(2),
        ShuffleMaskLane::Undef,
        ShuffleMaskLane::Poison,
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(module.shuffle_mask_lane(mask, lane as u64), Ok(expected));
    }
    let Some(Constant::Binary { operands, .. }) = module.value(mask).unwrap().constant() else {
        panic!()
    };
    let left = module.operand(operands[0]).unwrap().value.unwrap();
    let right = module.operand(operands[1]).unwrap().value.unwrap();
    let Some(Constant::Aggregate(a)) = module.value(left).unwrap().constant() else {
        panic!()
    };
    let a = a[1];
    let Some(Constant::Aggregate(b)) = module.value(right).unwrap().constant() else {
        panic!()
    };
    let b = b[1];
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let minus_one = module.add_integer_constant(Type::Integer(32), -1).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(a, three),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(stable(&module), before);
    module.set_operands(&[(a, three), (b, minus_one)]).unwrap();
    assert_eq!(
        module.shuffle_mask_lane(mask, 1),
        Ok(ShuffleMaskLane::Index(2))
    );
    stable(&module);
    assert!(
        llvm_parse::parse_module(SOURCE.replace(
            "splat (i32 5), <vscale x 4 x i32> splat (i32 5)",
            "splat (i32 6), <vscale x 4 x i32> splat (i32 5)"
        ))
        .is_err()
    );
}

#[cfg(debug_assertions)]
#[test]
fn lane_queries_check_types_ownership_constants_and_minimum_bounds() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 0), 4),
        Err(IrError::InvalidAggregateIndex)
    );
    assert_eq!(
        module.fold_integer_vector_lane(mask(&module, 1), 4),
        Err(IrError::InvalidAggregateIndex)
    );
    let argument = module.functions().next().unwrap().1.arguments()[0];
    assert_eq!(
        module.fold_integer_vector_lane(argument, 0),
        Err(IrError::InvalidConstant)
    );
    let mut other = Module::new();
    let scalar = other.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(
        other.fold_integer_vector_lane(scalar, 0),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.fold_integer_vector_lane(scalar, 0),
        Err(IrError::ForeignHandle)
    );
    let float = other
        .add_constant_value(
            Type::Vector {
                count: 2,
                scalable: false,
                element: TypeRef::FLOAT,
            },
            Constant::ZeroInitializer,
        )
        .unwrap();
    assert_eq!(
        other.fold_integer_vector_lane(float, 0),
        Err(IrError::TypeMismatch)
    );
}

#[test]
fn vector_truncation_masks_check_every_folded_lane() {
    let source = "define <4 x i32> @f(<2 x i32> %a) {\nentry:\n %r = shufflevector <2 x i32> %a, <2 x i32> poison, <4 x i32> trunc (<4 x i64> <i64 4294967296, i64 4294967297, i64 2, i64 3> to <4 x i32>)\n ret <4 x i32> %r\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    for lane in 0..4 {
        assert_eq!(
            module.shuffle_mask_lane(mask(&module, 0), lane),
            Ok(ShuffleMaskLane::Index(lane as u32))
        );
    }
    stable(&module);
    assert!(llvm_parse::parse_module(source.replace("i64 3>", "i64 4>")).is_err());
}
