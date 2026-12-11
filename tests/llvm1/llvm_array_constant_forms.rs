// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use ArrayConstantForm::*;
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{ArrayConstantForm, Constant, IrError, Module, Type};
use llparse::{llvm_parse, llvm_print};

const CASES: &[(&str, &str, ArrayConstantForm, bool)] = &[
    ("[0 x i1]", "zeroinitializer", Zero, true),
    ("[0 x i32]", "[]", Zero, true),
    ("[1 x i1]", "[i1 true]", Elements, true),
    ("[2 x i1]", "[i1 false, i1 true]", Elements, true),
    ("[1 x i8]", "[i8 1]", Data, false),
    ("[1 x i128]", "[i128 1]", Elements, true),
    ("[2 x i32]", "[i32 0, i32 0]", Zero, true),
    ("[2 x i32]", "[i32 undef, i32 undef]", Undef, false),
    ("[2 x ptr]", "[ptr poison, ptr poison]", Poison, false),
    ("[2 x ptr]", "[ptr undef, ptr poison]", Elements, true),
    ("[1 x float]", "[float 1.0]", Data, false),
    ("[1 x float]", "[float -0.0]", Data, false),
    ("[1 x { i32 }]", "[{ i32 } { i32 3 }]", Elements, true),
    ("[1 x { i32 }]", "[{ i32 } { i32 0 }]", Zero, true),
    (
        "[2 x [1 x i32]]",
        "[[1 x i32] [i32 0], [1 x i32] zeroinitializer]",
        Zero,
        true,
    ),
    ("[1 x [1 x i8]]", "[[1 x i8] c\"A\"]", Elements, true),
    (
        "[1 x <2 x i32>]",
        "[<2 x i32> <i32 undef, i32 undef>]",
        Undef,
        false,
    ),
    ("[2 x i8]", "c\"\\00\\00\"", Zero, true),
    ("[2 x i8]", "c\"A\\00\"", Data, false),
    ("[1 x ptr]", "[ptr @typeinfo]", Elements, true),
    (
        "[1 x ptr]",
        "[ptr getelementptr (i8, ptr @typeinfo, i64 0)]",
        Elements,
        true,
    ),
    (
        "[1 x ptr]",
        "[ptr getelementptr (i8, ptr @typeinfo, i64 1)]",
        Unevaluated,
        true,
    ),
];

fn global_source(ty: &str, spelling: &str) -> String {
    format!("@typeinfo = external global i8\n@g = global {ty} {spelling}\n")
}
fn filter_source(ty: &str, spelling: &str) -> String {
    format!(
        "@typeinfo = external global i8\ndeclare void @callee()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {{\nentry:\n invoke void @callee() to label %normal unwind label %exception\nnormal:\n ret void\nexception:\n %lp = landingpad {{ ptr, i32 }} filter {ty} {spelling}\n resume {{ ptr, i32 }} %lp\n}}\n"
    )
}
fn initializer(module: &Module) -> llparse::llvm_ir::ValueId {
    let (_, global) = module.globals().nth(1).unwrap();
    module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap()
}

#[test]
fn literal_array_forms_follow_current_links_without_rewriting_the_graph() {
    for &(ty, spelling, expected, _) in CASES {
        let module = llvm_parse::parse_module(global_source(ty, spelling)).unwrap();
        let value = initializer(&module);
        let before = llvm_print::print_module(&module).unwrap();
        let constant = module.value(value).unwrap().constant.clone();
        let uses = module.value(value).unwrap().uses().to_vec();
        assert_eq!(
            module.array_constant_form(value),
            Ok(expected),
            "{ty} {spelling}"
        );
        assert_eq!(module.value(value).unwrap().constant, constant);
        assert_eq!(module.value(value).unwrap().uses(), uses);
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
}

#[test]
fn filters_accept_element_arrays_and_zero_aggregates_but_reject_data_undef_and_poison() {
    for &(ty, spelling, _, valid) in CASES {
        let result = llvm_parse::parse_module(filter_source(ty, spelling));
        assert_eq!(result.is_ok(), valid, "{ty} {spelling}: {result:?}");
        if let Ok(module) = result {
            let output = llvm_print::print_module(&module).unwrap();
            assert_eq!(
                llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
                output
            );
        }
    }
}

#[test]
fn array_element_edits_revalidate_filter_users_and_restore_failed_transactions() {
    let mut module =
        llvm_parse::parse_module(filter_source("[2 x i32]", "[i32 0, i32 0]")).unwrap();
    let (_, f) = module.functions().nth(2).unwrap();
    let lp = module.block(f.blocks()[2]).unwrap().instructions()[0];
    let clause = module.instruction(lp).unwrap().operands()[0];
    let array = module.operand(clause).unwrap().value.unwrap();
    let Some(Constant::Aggregate(slots)) = &module.value(array).unwrap().constant else {
        panic!()
    };
    let slots = slots.clone();
    let zero = module.operand(slots[0]).unwrap().value.unwrap();
    let original_uses = module.value(zero).unwrap().uses().to_vec();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let undef = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_operand(slots[0], one),
        Err(IrError::InvalidException)
    );
    assert_eq!(
        module.set_operands(&[(slots[0], undef), (slots[1], undef)]),
        Err(IrError::InvalidException)
    );
    assert_eq!(module.value(zero).unwrap().uses(), original_uses);
    assert!(module.value(one).unwrap().uses().is_empty());
    assert!(module.value(undef).unwrap().uses().is_empty());
    assert_eq!(module.array_constant_form(array), Ok(Zero));
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    module.set_operand(slots[0], undef).unwrap();
    assert_eq!(module.array_constant_form(array), Ok(Elements));
    module.verify().unwrap();
    assert_eq!(
        module.set_operand(slots[1], undef),
        Err(IrError::InvalidException)
    );
}

#[cfg(debug_assertions)]
#[test]
fn queries_bind_aliases_validate_ownership_and_expose_expression_limits() {
    let module = llvm_parse::parse_module(
        "%A = type [2 x i32]\n@g = global %A [i32 add (i32 1, i32 2), i32 4]\n",
    )
    .unwrap();
    let (_, global) = module.globals().next().unwrap();
    let expression_array = module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(module.array_constant_form(expression_array), Ok(Data));
    let symbolic = llvm_parse::parse_module(
        "@symbol = external global i8\n@g = global [1 x i64] [i64 ptrtoint (ptr @symbol to i64)]\n",
    )
    .unwrap();
    let (_, global) = symbolic.globals().nth(1).unwrap();
    let symbolic_array = symbolic
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(
        symbolic.array_constant_form(symbolic_array),
        Ok(Unevaluated)
    );
    let mut other = Module::new();
    let zero = other
        .add_constant_value(
            Type::Array {
                count: 0,
                element: TypeRef::I1,
            },
            Constant::ZeroInitializer,
        )
        .unwrap();
    assert_eq!(
        module.array_constant_form(zero),
        Err(IrError::ForeignHandle)
    );
    let scalar = other.add_integer_constant(Type::Integer(32), 7).unwrap();
    assert_eq!(
        other.array_constant_form(scalar),
        Err(IrError::TypeMismatch)
    );
    let function = other.add_function("staged");
    let argument = other
        .add_argument(
            function,
            Type::Array {
                count: 1,
                element: TypeRef::I32,
            },
            None,
        )
        .unwrap();
    assert_eq!(
        other.array_constant_form(argument),
        Err(IrError::InvalidConstant)
    );
    let array = other
        .add_aggregate_constant(
            Type::Array {
                count: 1,
                element: TypeRef::I32,
            },
            vec![scalar],
        )
        .unwrap();
    let slot = other
        .value(array)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    other.clear_operand(slot).unwrap();
    assert_eq!(other.array_constant_form(array), Err(IrError::BrokenLink));
    other.set_operand(slot, scalar).unwrap();
    assert_eq!(other.array_constant_form(array), Ok(Data));
}

#[test]
fn mixed_filters_and_nested_literal_edits_use_the_same_classification() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/landingpad_filter_literals.ll"))
            .unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    let mut module =
        llvm_parse::parse_module(filter_source("[1 x { ptr }]", "[{ ptr } { ptr null }]")).unwrap();
    let (_, f) = module.functions().nth(2).unwrap();
    let lp = module.block(f.blocks()[2]).unwrap().instructions()[0];
    let array = module
        .operand(module.instruction(lp).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    let array_slots = module
        .value(array)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands();
    let structure = module.operand(array_slots[0]).unwrap().value.unwrap();
    let field = module
        .value(structure)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    let original = module.operand(field).unwrap().value;
    let undef = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Undef)
        .unwrap();
    assert_eq!(
        module.set_operand(field, undef),
        Err(IrError::InvalidException)
    );
    assert_eq!(module.operand(field).unwrap().value, original);
    assert_eq!(module.array_constant_form(array), Ok(Zero));
    module.verify().unwrap();
}
