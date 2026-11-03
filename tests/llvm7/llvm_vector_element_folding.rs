use llparse::llvm_ir::{
    Constant, IntegerConstantFold, IrError, Module, Opcode, ShuffleMaskLane, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/vector_element_folding.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let canonical = llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&canonical).unwrap()).unwrap(),
        canonical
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
#[test]
fn extract_and_insert_follow_folded_indices_across_nested_value_graphs() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.fold_integer_constant(global(&module, 0)),
        Ok(number("22"))
    );
    assert_eq!(
        module.fold_integer_constant(global(&module, 1)),
        Ok(number("42"))
    );
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 2), 0),
        Ok(number("9"))
    );
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 2), 1),
        Ok(number("2"))
    );
    let (_, function) = module.functions().next().unwrap();
    let shuffle = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let mask = module
        .operand(module.instruction(shuffle).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    assert_eq!(
        module.shuffle_mask_lane(mask, 1),
        Ok(ShuffleMaskLane::Index(3))
    );
    assert_eq!(stable(&module), before);
}
#[test]
fn fixed_bounds_undef_poison_and_insertions_into_poison_follow_llvm_rules() {
    for (vector, index, expected) in [
        ("<i32 1, i32 2>", "-1", IntegerConstantFold::Poison),
        ("<i32 1, i32 2>", "2", IntegerConstantFold::Poison),
        ("<i32 1, i32 2>", "undef", IntegerConstantFold::Poison),
        ("<i32 1, i32 2>", "poison", IntegerConstantFold::Poison),
        ("poison", "0", IntegerConstantFold::Poison),
        ("undef", "2", IntegerConstantFold::Undef),
        ("undef", "undef", IntegerConstantFold::Poison),
        ("undef", "poison", IntegerConstantFold::Undef),
    ] {
        let source = format!("@g = global i32 extractelement (<2 x i32> {vector}, i129 {index})\n");
        let module = llvm_parse::parse_module(&source).unwrap();
        assert_eq!(
            module.fold_integer_constant(global(&module, 0)),
            Ok(expected),
            "{source}"
        );
    }
    for index in ["-1", "2", "undef", "poison"] {
        let source = format!(
            "@g = global <2 x i32> insertelement (<2 x i32> zeroinitializer, i32 5, i129 {index})\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        for lane in 0..2 {
            assert_eq!(
                module.fold_integer_vector_lane(global(&module, 0), lane),
                Ok(IntegerConstantFold::Poison)
            );
        }
    }
    let module = llvm_parse::parse_module(
        "@g = global <2 x i32> insertelement (<2 x i32> poison, i32 5, i8 1)\n",
    )
    .unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 0), 0),
        Ok(IntegerConstantFold::Poison)
    );
    assert_eq!(
        module.fold_integer_vector_lane(global(&module, 0), 1),
        Ok(number("5"))
    );
}
#[test]
fn zero_insertion_preserves_llvm_constructor_refinement_order() {
    for (index, expected) in [
        ("2", number("0")),
        ("poison", number("0")),
        ("undef", IntegerConstantFold::Poison),
    ] {
        let source = format!(
            "@g = global <2 x i32> insertelement (<2 x i32> zeroinitializer, i32 0, i129 {index})\n"
        );
        let module = llvm_parse::parse_module(&source).unwrap();
        for lane in 0..2 {
            assert_eq!(
                module.fold_integer_vector_lane(global(&module, 0), lane),
                Ok(expected.clone())
            );
        }
    }
}

#[test]
fn scalable_queries_use_minimum_bounds_without_assuming_runtime_uniformity() {
    let mut module = Module::new();
    let ty = Type::Vector {
        count: 1,
        scalable: true,
        element: Box::new(Type::Integer(32)),
    };
    let poison = module
        .add_constant_value(ty.clone(), Constant::Poison)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let inserted = module
        .add_vector_operation_constant(ty.clone(), Opcode::InsertElement, vec![poison, zero, zero])
        .unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(inserted, 0),
        Ok(number("0"))
    );
    let extracted = module
        .add_vector_operation_constant(
            Type::Integer(32),
            Opcode::ExtractElement,
            vec![inserted, zero],
        )
        .unwrap();
    assert_eq!(module.fold_integer_constant(extracted), Ok(number("0")));
    let beyond = module
        .add_vector_operation_constant(
            Type::Integer(32),
            Opcode::ExtractElement,
            vec![inserted, one],
        )
        .unwrap();
    assert_eq!(
        module.fold_integer_constant(beyond),
        Ok(IntegerConstantFold::Unevaluated)
    );
    let zeros = module
        .add_constant_value(ty.clone(), Constant::ZeroInitializer)
        .unwrap();
    let combined = module
        .add_binary_constant(
            ty.clone(),
            Opcode::Add,
            Default::default(),
            [inserted, zeros],
        )
        .unwrap();
    assert_eq!(
        module.fold_integer_vector_lane(combined, 0),
        Ok(number("0"))
    );
    assert_eq!(
        module.add_vector_operation_constant(
            ty,
            Opcode::ShuffleVector,
            vec![poison, poison, combined]
        ),
        Err(IrError::InvalidShuffleMask)
    );
    module.verify().unwrap();
    let source = "define <vscale x 1 x i32> @f(<vscale x 1 x i32> %a) {\nentry:\n %r = shufflevector <vscale x 1 x i32> %a, <vscale x 1 x i32> poison, <vscale x 1 x i32> add (<vscale x 1 x i32> insertelement (<vscale x 1 x i32> poison, i32 0, i32 0), <vscale x 1 x i32> zeroinitializer)\n ret <vscale x 1 x i32> %r\n}\n";
    assert!(llvm_parse::parse_module(source).is_err());
}
#[test]
fn dependent_mask_validation_rolls_back_edits_that_produce_invalid_selectors() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let shuffle = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let mask = module
        .operand(module.instruction(shuffle).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap();
    let Some(Constant::VectorOperation { operands, .. }) = &module.value(mask).unwrap().constant
    else {
        panic!()
    };
    let input_slot = operands[1];
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let vector = module
        .add_aggregate_constant(
            Type::Vector {
                count: 1,
                scalable: false,
                element: Box::new(Type::Integer(32)),
            },
            vec![three],
        )
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    let extracted = module
        .add_vector_operation_constant(
            Type::Integer(32),
            Opcode::ExtractElement,
            vec![vector, zero],
        )
        .unwrap();
    module.set_operand(input_slot, extracted).unwrap();
    let Some(Constant::VectorOperation { operands, .. }) =
        &module.value(extracted).unwrap().constant
    else {
        panic!()
    };
    let vector = module.operand(operands[0]).unwrap().value.unwrap();
    let Some(Constant::Aggregate(lanes)) = &module.value(vector).unwrap().constant else {
        panic!()
    };
    let slot = lanes[0];
    let four = module.add_integer_constant(Type::Integer(32), 4).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(slot, four),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(stable(&module), before);
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    module.set_operand(slot, two).unwrap();
    assert_eq!(
        module.shuffle_mask_lane(mask, 1),
        Ok(ShuffleMaskLane::Index(2))
    );
    stable(&module);
}

#[test]
fn dynamic_lane_dependencies_share_deep_dags_and_keep_symbolic_indices_unknown() {
    let mut module = Module::new();
    let ty = Type::Vector {
        count: 2,
        scalable: false,
        element: Box::new(Type::Integer(32)),
    };
    let mut vector = module
        .add_constant_value(ty.clone(), Constant::Poison)
        .unwrap();
    let index = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let mut element = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    for _ in 0..512 {
        vector = module
            .add_vector_operation_constant(
                ty.clone(),
                Opcode::InsertElement,
                vec![vector, element, index],
            )
            .unwrap();
        element = module
            .add_vector_operation_constant(
                Type::Integer(32),
                Opcode::ExtractElement,
                vec![vector, index],
            )
            .unwrap();
    }
    assert_eq!(module.fold_integer_constant(element), Ok(number("7")));
    let module=llvm_parse::parse_module("@p = external global i8\n@g = global i32 extractelement (<2 x i32> zeroinitializer, i64 ptrtoint (ptr @p to i64))\n").unwrap();
    assert_eq!(
        module.fold_integer_constant(global(&module, 1)),
        Ok(IntegerConstantFold::Unevaluated)
    );
}
