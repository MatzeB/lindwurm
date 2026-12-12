// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{
    ArrayConstantForm, Constant, IntegerConstantFold, IrError, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn fold(ty: &str, expression: &str) -> IntegerConstantFold {
    let module = llvm_parse::parse_module(format!("@g = global {ty} {expression}\n")).unwrap();
    let (_, global) = module.globals().next().unwrap();
    let value = module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let result = module.fold_integer_constant(value).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    result
}
fn expected(text: &str) -> IntegerConstantFold {
    IntegerConstantFold::Value(llvm_parse::parse_decimal_integer(text).unwrap())
}

#[test]
fn scalar_folds_wrap_at_declared_width_and_preserve_the_graph() {
    for (ty, expression, result) in [
        ("i8", "add (i8 127, i8 1)", "-128"),
        ("i8", "sub (i8 -128, i8 1)", "127"),
        ("i8", "mul (i8 100, i8 3)", "44"),
        ("i8", "xor (i8 -1, i8 15)", "-16"),
        ("i8", "shl (i8 1, i8 7)", "-128"),
        ("i1", "true", "-1"),
        ("i1", "xor (i1 true, i1 true)", "0"),
        (
            "i65",
            "add (i65 18446744073709551615, i65 1)",
            "-18446744073709551616",
        ),
        (
            "i129",
            "shl (i129 1, i129 128)",
            "-340282366920938463463374607431768211456",
        ),
        ("i8", "add (i8 trunc (i32 255 to i8), i8 2)", "1"),
        ("i32", "bitcast (float -0.0 to i32)", "-2147483648"),
        ("i64", "ptrtoint (ptr null to i64)", "0"),
        // Literal constructors refine flagged overflow by folding first.
        ("i8", "add nsw (i8 127, i8 1)", "-128"),
        ("i8", "mul nuw (i8 128, i8 2)", "0"),
    ] {
        assert_eq!(fold(ty, expression), expected(result), "{ty} {expression}");
    }
}

#[test]
fn undef_and_poison_follow_constant_constructor_refinements() {
    use IntegerConstantFold::*;
    for (expression, result) in [
        ("add (i8 undef, i8 1)", Undef),
        ("sub (i8 1, i8 undef)", Undef),
        ("xor (i8 undef, i8 undef)", expected("0")),
        ("mul (i8 undef, i8 2)", expected("0")),
        ("mul (i8 undef, i8 3)", Undef),
        ("mul (i8 undef, i8 0)", expected("0")),
        ("mul (i8 poison, i8 0)", Poison),
        ("shl (i8 1, i8 8)", Poison),
        ("shl (i8 0, i8 -1)", Poison),
        ("shl (i8 undef, i8 1)", expected("0")),
        ("shl (i8 undef, i8 0)", Undef),
        ("shl (i8 1, i8 undef)", Poison),
        ("trunc (i32 poison to i8)", Poison),
        ("trunc (i32 undef to i8)", Undef),
    ] {
        assert_eq!(fold("i8", expression), result, "{expression}");
    }
}

#[test]
fn comparisons_use_operand_width_signedness_and_undef_rules() {
    for (predicate, result) in [
        ("eq", "0"),
        ("ne", "-1"),
        ("ugt", "-1"),
        ("uge", "-1"),
        ("ult", "0"),
        ("ule", "0"),
        ("sgt", "0"),
        ("sge", "0"),
        ("slt", "-1"),
        ("sle", "-1"),
    ] {
        assert_eq!(
            fold("i1", &format!("icmp {predicate} (i8 -1, i8 1)")),
            expected(result)
        );
    }
    assert_eq!(fold("i1", "icmp slt (i129 -1, i129 0)"), expected("-1"));
    assert_eq!(fold("i1", "icmp ult (i129 -1, i129 0)"), expected("0"));
    assert_eq!(
        fold("i1", "icmp eq (i8 undef, i8 1)"),
        IntegerConstantFold::Undef
    );
    assert_eq!(fold("i1", "icmp sge (i8 undef, i8 1)"), expected("-1"));
    assert_eq!(fold("i1", "icmp slt (i8 undef, i8 1)"), expected("0"));
    assert_eq!(
        fold("i1", "icmp uge (i8 undef, i8 undef)"),
        IntegerConstantFold::Undef
    );
    assert_eq!(
        fold("i1", "icmp eq (i8 poison, i8 1)"),
        IntegerConstantFold::Poison
    );
}

#[test]
fn folded_array_forms_and_filter_edits_track_expression_inputs() {
    let mut module = llvm_parse::parse_module("declare void @callee()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n invoke void @callee() to label %normal unwind label %exception\nnormal:\n ret void\nexception:\n %lp = landingpad { ptr, i32 } filter [1 x i32] [i32 sub (i32 1, i32 1)]\n resume { ptr, i32 } %lp\n}\n").unwrap();
    let (_, f) = module.functions().nth(2).unwrap();
    let lp = module.block(f.blocks()[2]).unwrap().instructions()[0];
    let array = module
        .operand(module.instruction(lp).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    let Some(Constant::Aggregate(slots)) = module.value(array).unwrap().constant() else {
        panic!()
    };
    let element_slot = slots[0];
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let binary = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Sub,
            Default::default(),
            [one, one],
        )
        .unwrap();
    module.set_operand(element_slot, binary).unwrap();
    let Some(&Constant::Binary { operands, .. }) = module.value(binary).unwrap().constant() else {
        panic!()
    };
    assert_eq!(module.fold_integer_constant(binary).unwrap(), expected("0"));
    assert_eq!(
        module.array_constant_form(array).unwrap(),
        ArrayConstantForm::Zero
    );
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.set_operand(operands[1], zero),
        Err(IrError::InvalidException)
    );
    assert_eq!(module.fold_integer_constant(binary).unwrap(), expected("0"));
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    module
        .set_operands(&[(operands[0], two), (operands[1], two)])
        .unwrap();
    assert_eq!(module.fold_integer_constant(binary).unwrap(), expected("0"));
    module.verify().unwrap();
}

#[cfg(debug_assertions)]
#[test]
fn symbolic_roots_and_invalid_ownership_have_explicit_results() {
    let module = llvm_parse::parse_module(
        "@symbol = external global i8\n@g = global i64 ptrtoint (ptr @symbol to i64)\n",
    )
    .unwrap();
    let (_, global) = module.globals().nth(1).unwrap();
    let value = module
        .operand(global.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(
        module.fold_integer_constant(value),
        Ok(IntegerConstantFold::Unevaluated)
    );
    assert_eq!(
        module.fold_integer_constant(global.value),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        fold(
            "i128",
            "bitcast (ppc_fp128 0xM3FF00000000000000000000000000000 to i128)"
        ),
        IntegerConstantFold::Unevaluated
    );
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.fold_integer_constant(foreign),
        Err(IrError::ForeignHandle)
    );
    let function = other.add_function("f");
    let argument = other
        .add_argument(function, Type::Integer(32), None)
        .unwrap();
    assert_eq!(
        other.fold_integer_constant(argument),
        Err(IrError::InvalidConstant)
    );
}

#[test]
fn integer_values_expose_typed_arbitrary_precision_conversion_for_clients() {
    let raw = -(num_bigint::BigInt::from(1_u8) << 256_usize) + 17;
    let value = llparse::llvm_ir::IntegerValue::from_bigint(&raw);
    assert_eq!(value.to_bigint(), raw);
}
