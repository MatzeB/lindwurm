use llparse::llvm_ir::{
    Constant, IntegerConstantFold, IrError, Module, Opcode, ShuffleMaskLane, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/vector_shuffle_folding.ll");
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
fn mask(module: &Module, index: usize) -> ValueId {
    let (_, function) = module.functions().nth(index).unwrap();
    let id = module.block(function.blocks()[0]).unwrap().instructions()[0];
    module
        .operand(module.instruction(id).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap()
}
fn number(text: &str) -> IntegerConstantFold {
    IntegerConstantFold::Value(llvm_parse::parse_decimal_integer(text).unwrap())
}
#[test]
fn shuffles_select_both_inputs_and_extracts_follow_shuffled_lanes() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    for (lane, expected) in [
        number("10"),
        number("40"),
        IntegerConstantFold::Undef,
        number("20"),
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(
            module.fold_integer_vector_lane(global(&module, 0), lane as u64),
            Ok(expected)
        );
    }
    for lane in 0..2 {
        assert_eq!(
            module.fold_integer_vector_lane(global(&module, 1), lane),
            Ok(IntegerConstantFold::Poison)
        );
    }
    assert_eq!(
        module.fold_integer_constant(global(&module, 2)),
        Ok(number("20"))
    );
    for (lane, index) in [0, 3, 1, 2].into_iter().enumerate() {
        assert_eq!(
            module.shuffle_mask_lane(mask(&module, 0), lane as u64),
            Ok(ShuffleMaskLane::Index(index))
        );
    }
    assert_eq!(stable(&module), before);
}
#[test]
fn mixed_and_wholly_masked_off_vectors_follow_constructor_refinements() {
    for (mask, expected) in [
        (
            "poison",
            [IntegerConstantFold::Poison, IntegerConstantFold::Poison],
        ),
        (
            "undef",
            [IntegerConstantFold::Poison, IntegerConstantFold::Poison],
        ),
        (
            "<i32 poison, i32 undef>",
            [IntegerConstantFold::Poison, IntegerConstantFold::Poison],
        ),
        (
            "<i32 poison, i32 0>",
            [IntegerConstantFold::Undef, number("7")],
        ),
        (
            "<i32 0, i32 undef>",
            [number("7"), IntegerConstantFold::Undef],
        ),
    ] {
        let source = format!(
            "@g = global <2 x i129> shufflevector (<1 x i129> <i129 7>, <1 x i129> <i129 1267650600228229401496703205376>, <2 x i32> {mask})\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        for (lane, expected) in expected.into_iter().enumerate() {
            assert_eq!(
                module.fold_integer_vector_lane(global(&module, 0), lane as u64),
                Ok(expected)
            );
        }
    }
    let module=llvm_parse::parse_module("@g = global <1 x i129> shufflevector (<1 x i129> zeroinitializer, <1 x i129> <i129 1267650600228229401496703205376>, <1 x i32> <i32 1>)\n").unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 0), 0),
        Ok(number("1267650600228229401496703205376"))
    );
}
#[test]
fn nested_shuffle_mask_users_revalidate_selected_input_edits() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let mask = mask(&module, 0);
    let Some(Constant::VectorOperation { operands, .. }) = &module.value(mask).unwrap().constant
    else {
        panic!()
    };
    let right = module.operand(operands[1]).unwrap().value.unwrap();
    let Some(Constant::Aggregate(lanes)) = &module.value(right).unwrap().constant else {
        panic!()
    };
    let slot = lanes[1];
    let previous = module.operand(slot).unwrap().value.unwrap();
    let uses = module.value(previous).unwrap().uses().to_vec();
    let four = module.add_integer_constant(Type::Integer(32), 4).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(slot, four),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(module.value(previous).unwrap().uses(), uses);
    assert_eq!(stable(&module), before);
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    module.set_operand(slot, one).unwrap();
    assert_eq!(
        module.shuffle_mask_lane(mask, 1),
        Ok(ShuffleMaskLane::Index(1))
    );
    stable(&module);
}
#[test]
fn scalable_broadcasts_are_uniform_even_when_the_selected_input_is_not() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    for lane in 0..4 {
        assert_eq!(
            module.shuffle_mask_lane(mask(&module, 1), lane),
            Ok(ShuffleMaskLane::Index(0))
        );
    }
    stable(&module);
    assert!(
        llvm_parse::parse_module(&SOURCE.replace("poison, i32 0, i32 0)", "poison, i32 1, i32 0)"))
            .is_err()
    );
    let mut module = Module::new();
    let input = Type::Vector {
        count: 1,
        scalable: true,
        element: Box::new(Type::Integer(32)),
    };
    let output = Type::Vector {
        count: 4,
        scalable: true,
        element: Box::new(Type::Integer(32)),
    };
    let poison = module
        .add_constant_value(input.clone(), Constant::Poison)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let inserted = module
        .add_vector_operation_constant(input, Opcode::InsertElement, vec![poison, seven, zero])
        .unwrap();
    let zeros = module
        .add_constant_value(output.clone(), Constant::ZeroInitializer)
        .unwrap();
    let broadcast = module
        .add_vector_operation_constant(
            output.clone(),
            Opcode::ShuffleVector,
            vec![inserted, poison, zeros],
        )
        .unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(broadcast, 3),
        Ok(number("7"))
    );
    let source = module
        .add_constant_value(output.clone(), Constant::Poison)
        .unwrap();
    assert_eq!(
        module.add_vector_operation_constant(
            output,
            Opcode::ShuffleVector,
            vec![source, source, broadcast]
        ),
        Err(IrError::InvalidShuffleMask)
    );
    module.verify().unwrap();
}
#[test]
fn deeply_nested_shuffle_dependencies_stay_iterative_and_symbolic_lanes_unknown() {
    let mut module = llvm_parse::parse_module(
        "@g = global <2 x i32> <i32 7, i32 9>\n@m = global <2 x i32> <i32 1, i32 0>\n",
    )
    .unwrap();
    let mut value = global(&module, 0);
    let mask = global(&module, 1);
    let ty = module.value(value).unwrap().ty.clone();
    let poison = module
        .add_constant_value(ty.clone(), Constant::Poison)
        .unwrap();
    for _ in 0..256 {
        value = module
            .add_vector_operation_constant(
                ty.clone(),
                Opcode::ShuffleVector,
                vec![value, poison, mask],
            )
            .unwrap();
    }
    assert_eq!(module.fold_integer_vector_lane(value, 0), Ok(number("7")));
    let module=llvm_parse::parse_module("@p = external global i8\n@g = global <1 x i32> shufflevector (<1 x i32> <i32 ptrtoint (ptr @p to i32)>, <1 x i32> poison, <1 x i32> zeroinitializer)\n").unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 1), 0),
        Ok(IntegerConstantFold::Unevaluated)
    );
}

#[test]
fn whole_poison_masks_do_not_expand_large_vectors() {
    let mut module = Module::new();
    let input = Type::Vector {
        count: 1,
        scalable: false,
        element: Box::new(Type::Integer(32)),
    };
    let output = Type::Vector {
        count: 1_000_000,
        scalable: false,
        element: Box::new(Type::Integer(32)),
    };
    let source = module
        .add_constant_value(input, Constant::ZeroInitializer)
        .unwrap();
    let mask = module
        .add_constant_value(output.clone(), Constant::Poison)
        .unwrap();
    let value = module
        .add_vector_operation_constant(output, Opcode::ShuffleVector, vec![source, source, mask])
        .unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(value, 999_999),
        Ok(IntegerConstantFold::Poison)
    );
}
