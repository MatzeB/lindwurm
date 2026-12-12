use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, DataLayout, GepError, IrError, Module, Opcode, Type, ValueId, decompose_gep_constant,
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/gep_vector_expression_selectors.ll");
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn constant_gep(module: &Module, index: usize) -> ValueId {
    module
        .operand(module.globals().nth(index).unwrap().1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}
fn selector(module: &Module, gep: ValueId) -> ValueId {
    let Some(Constant::GetElementPtr { operands, .. }) = module.value(gep).unwrap().constant()
    else {
        panic!()
    };
    module.operand(operands[2]).unwrap().value.unwrap()
}
#[test]
fn uniform_vector_expression_selectors_work_in_constants_and_instructions() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    for index in 1..4 {
        let gep = constant_gep(&module, index);
        assert_eq!(module.gep_struct_index(selector(&module, gep)), Ok(1));
        assert_eq!(
            decompose_gep_constant(&module, gep, &DataLayout::for_module(&module)),
            Err(GepError::VectorResult)
        );
    }
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let selector = module
        .operand(
            module
                .instruction(gep)
                .unwrap()
                .gep_operands()
                .unwrap()
                .indices[1],
        )
        .unwrap()
        .value
        .unwrap();
    assert_eq!(module.gep_struct_index(selector), Ok(1));
    assert_eq!(stable(&module), before);
}
#[test]
fn nonuniform_out_of_bound_poison_and_symbolic_expression_selectors_are_invalid() {
    for source in [
        SOURCE.replace("<i32 1, i32 1>))", "<i32 1, i32 0>))"),
        SOURCE.replace("<i32 1, i32 1>))", "<i32 2, i32 2>))"),
        SOURCE.replace("<i32 1, i32 1>))", "<i32 undef, i32 undef>))"),
        SOURCE.replace("<i32 1, i32 1>))", "<i32 poison, i32 poison>))"),
        SOURCE.replace(
            "i65 4294967297, i65 4294967297",
            "i65 4294967297, i65 4294967296",
        ),
        SOURCE.replace(
            "insertelement (<2 x i32> <i32 1, i32 0>, i32 1, i8 1)",
            "insertelement (<2 x i32> <i32 1, i32 0>, i32 1, i8 undef)",
        ),
        SOURCE.replace(
            "insertelement (<2 x i32> <i32 1, i32 0>, i32 1, i8 1)",
            "insertelement (<2 x i32> <i32 1, i32 0>, i32 0, i8 1)",
        ),
    ] {
        assert!(llvm_parse::parse_module(&source).is_err());
    }
    let source = "%S = type { i32, i64 }\n@g = global %S zeroinitializer\n@p = global <2 x ptr> getelementptr (%S, ptr @g, i64 0, <2 x i32> add (<2 x i32> zeroinitializer, <2 x i32> <i32 ptrtoint (ptr @g to i32), i32 ptrtoint (ptr @g to i32)>))\n";
    assert!(llvm_parse::parse_module(source).is_err());
}
#[test]
fn edits_recheck_vector_uniformity_and_field_bounds_with_rollback() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let index = selector(&module, constant_gep(&module, 1));
    let Some(Constant::Binary { operands, .. }) = module.value(index).unwrap().constant() else {
        panic!()
    };
    let vector = module.operand(operands[1]).unwrap().value.unwrap();
    let Some(Constant::Aggregate(lanes)) = module.value(vector).unwrap().constant() else {
        panic!()
    };
    let lanes = lanes.clone();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let before = stable(&module);
    assert_eq!(module.set_operand(lanes[1], zero), Err(IrError::InvalidGep));
    assert_eq!(
        module.set_operands(&[(lanes[0], two), (lanes[1], two)]),
        Err(IrError::InvalidGep)
    );
    assert_eq!(stable(&module), before);
    module
        .set_operands(&[(lanes[0], zero), (lanes[1], zero)])
        .unwrap();
    assert_eq!(module.gep_struct_index(index), Ok(0));
    stable(&module);
}
#[test]
fn compact_uniform_expression_queries_do_not_expand_large_fixed_vectors() {
    let mut module = Module::new();
    let ty = Type::Vector {
        count: 1_000_000,
        scalable: false,
        element: TypeRef::I32,
    };
    let zero = module
        .add_constant_value(ty.clone(), Constant::ZeroInitializer)
        .unwrap();
    let expression = module
        .add_binary_constant(ty, Opcode::Add, Default::default(), [zero, zero])
        .unwrap();
    assert_eq!(module.gep_struct_index(expression), Ok(0));
}
