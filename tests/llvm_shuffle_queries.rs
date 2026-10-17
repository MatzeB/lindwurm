use llparse::llvm_ir::{Constant, IrError, Module, Opcode, ShuffleMaskLane, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("fixtures/shuffle_folded_mask.ll");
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
fn mask(module: &Module, function_index: usize) -> llparse::llvm_ir::ValueId {
    let (_, function) = module.functions().nth(function_index).unwrap();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    module
        .operand(module.instruction(instruction).unwrap().operands()[2])
        .unwrap()
        .value
        .unwrap()
}

#[test]
fn folded_fixed_and_scalable_lanes_are_typed_immutable_queries() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    let fixed = mask(&module, 0);
    for (lane, expected) in [
        ShuffleMaskLane::Index(1),
        ShuffleMaskLane::Index(3),
        ShuffleMaskLane::Undef,
        ShuffleMaskLane::Poison,
    ]
    .into_iter()
    .enumerate()
    {
        assert_eq!(module.shuffle_mask_lane(fixed, lane as u64), Ok(expected));
    }
    let scalable = mask(&module, 1);
    assert_eq!(
        module.shuffle_mask_lane(scalable, 3),
        Ok(ShuffleMaskLane::Index(0))
    );
    assert_eq!(
        module.shuffle_mask_lane(scalable, 4),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(stable(&module), before);
    for source in [
        SOURCE.replace("i32 sub (i32 3, i32 0)", "i32 sub (i32 5, i32 0)"),
        SOURCE.replace(
            "splat (i32 sub (i32 1, i32 1))",
            "splat (i32 sub (i32 2, i32 1))",
        ),
    ] {
        assert!(llvm_parse::parse_module(&source).is_err());
    }
}

#[test]
fn query_separates_lane_decoding_from_input_bounds_and_checks_handles() {
    let mut module = Module::new();
    let ty = Type::Vector {
        count: 4,
        scalable: false,
        element: Box::new(Type::Integer(32)),
    };
    for (text, expected) in [
        ("zeroinitializer", ShuffleMaskLane::Index(0)),
        ("undef", ShuffleMaskLane::Undef),
        ("poison", ShuffleMaskLane::Poison),
    ] {
        let value = module.add_literal_constant(ty.clone(), text).unwrap();
        assert_eq!(module.shuffle_mask_lane(value, 3), Ok(expected));
    }
    let elements = ["-1", "4", "undef", "poison"]
        .into_iter()
        .map(|text| {
            module
                .add_literal_constant(Type::Integer(32), text)
                .unwrap()
        })
        .collect();
    let value = module.add_aggregate_constant(ty, elements).unwrap();
    assert_eq!(
        module.shuffle_mask_lane(value, 0),
        Ok(ShuffleMaskLane::Index(u32::MAX))
    );
    assert_eq!(
        module.shuffle_mask_lane(value, 1),
        Ok(ShuffleMaskLane::Index(4))
    );
    assert_eq!(
        module.shuffle_mask_lane(value, u64::MAX),
        Err(IrError::InvalidShuffleMask)
    );
    let scalar = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    assert_eq!(
        module.shuffle_mask_lane(scalar, 0),
        Err(IrError::TypeMismatch)
    );
    let mut other = Module::new();
    let foreign = other.add_literal_constant(Type::Integer(32), "0").unwrap();
    assert_eq!(
        module.shuffle_mask_lane(foreign, 0),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn nested_expression_edits_revalidate_instruction_and_constant_shuffle_users() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let fixed = mask(&module, 0);
    assert_eq!(module.value(fixed).unwrap().uses().len(), 2);
    let Some(Constant::Aggregate(lanes)) = &module.value(fixed).unwrap().constant else {
        panic!()
    };
    let slot = lanes[0];
    let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let expression = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            Default::default(),
            [zero, one],
        )
        .unwrap();
    module.set_operand(slot, expression).unwrap();
    let Some(Constant::Binary { operands, .. }) = module.value(expression).unwrap().constant else {
        panic!()
    };
    let four = module.add_literal_constant(Type::Integer(32), "4").unwrap();
    let one = module.operand(operands[1]).unwrap().value.unwrap();
    let uses = module.value(one).unwrap().uses().to_vec();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(operands[1], four),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(module.value(one).unwrap().uses(), uses);
    assert_eq!(stable(&module), before);
    let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    module
        .set_operands(&[(operands[0], one), (operands[1], zero)])
        .unwrap();
    assert_eq!(
        module.shuffle_mask_lane(fixed, 0),
        Ok(ShuffleMaskLane::Index(1))
    );
    let (_, function) = module.functions().next().unwrap();
    let instruction = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(instruction).unwrap().result.unwrap();
    let poison = module
        .add_literal_constant(module.value(result).unwrap().ty.clone(), "poison")
        .unwrap();
    module.replace_all_uses(result, poison).unwrap();
    module.erase_instruction(instruction).unwrap();
    assert_eq!(module.value(fixed).unwrap().uses().len(), 1);
    assert_eq!(
        module.set_operand(operands[1], four),
        Err(IrError::InvalidShuffleMask)
    );
    stable(&module);
}

#[test]
fn scalable_expression_and_splat_replacement_validate_final_zero_or_undef() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let scalable = mask(&module, 1);
    let Some(Constant::Splat(slot)) = module.value(scalable).unwrap().constant else {
        panic!()
    };
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let expression = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Sub,
            Default::default(),
            [one, one],
        )
        .unwrap();
    module.set_operand(slot, expression).unwrap();
    let Some(Constant::Binary { operands, .. }) = module.value(expression).unwrap().constant else {
        panic!()
    };
    let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(operands[1], zero),
        Err(IrError::InvalidShuffleMask)
    );
    assert_eq!(stable(&module), before);
    module
        .set_operands(&[(operands[0], zero), (operands[1], zero)])
        .unwrap();
    let undef = module
        .add_literal_constant(Type::Integer(32), "undef")
        .unwrap();
    module.set_operand(slot, undef).unwrap();
    assert_eq!(
        module.shuffle_mask_lane(scalable, 0),
        Ok(ShuffleMaskLane::Undef)
    );
    stable(&module);
}

#[test]
fn native_constant_shuffles_require_matching_scalability() {
    let mut module = Module::new();
    let fixed = Type::Vector {
        count: 2,
        scalable: false,
        element: Box::new(Type::Integer(32)),
    };
    let scalable = Type::Vector {
        count: 2,
        scalable: true,
        element: Box::new(Type::Integer(32)),
    };
    let a = module
        .add_literal_constant(fixed.clone(), "zeroinitializer")
        .unwrap();
    let b = module
        .add_literal_constant(scalable.clone(), "zeroinitializer")
        .unwrap();
    assert_eq!(
        module.add_vector_operation_constant(scalable, Opcode::ShuffleVector, vec![a, a, b]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.add_vector_operation_constant(fixed, Opcode::ShuffleVector, vec![b, b, a]),
        Err(IrError::TypeMismatch)
    );
    module.verify().unwrap();
}
