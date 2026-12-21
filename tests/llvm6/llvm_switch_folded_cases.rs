use llparse::llvm_ir::{
    Constant, IntegerConstantFold, IntegerFlags, IrError, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/switch_folded_cases.ll");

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

fn switch(module: &Module) -> llparse::llvm_ir::InstructionId {
    let (_, function) = module.functions().next().unwrap();
    module.block(function.blocks()[0]).unwrap().instructions()[0]
}

#[test]
fn cases_materialize_constructor_results_and_validate_folded_values() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let instruction = module.instruction(switch(&module)).unwrap();
    let cases = instruction.switch_operands().unwrap();
    let values = cases
        .cases()
        .map(|case| {
            let value = module.operand(case.value).unwrap().value.unwrap();
            let IntegerConstantFold::Value(integer) = module.fold_integer_constant(value).unwrap()
            else {
                panic!()
            };
            integer.to_string()
        })
        .collect::<Vec<_>>();
    assert_eq!(values, ["1", "-1", "2"]);
    let text = stable(&module);
    assert!(text.contains("i8 1, label"));
    assert!(text.contains("label %\"case, one\""));
    assert!(text.contains("label %\"default [block]\""));
    assert_eq!(
        module
            .successors(module.instruction(switch(&module)).unwrap().parent)
            .unwrap()
            .len(),
        4
    );
}

#[test]
fn duplicates_use_folded_values_and_poison_or_symbolic_cases_are_rejected() {
    assert!(llvm_parse::parse_module(SOURCE.replace("i129 258", "i129 257")).is_err());
    assert!(llvm_parse::parse_module(SOURCE.replace("i1 false", "i1 true")).is_err());
    for case in [
        "undef",
        "poison",
        "shl (i32 1, i32 32)",
        "ptrtoint (ptr @g to i32)",
    ] {
        let source = format!(
            "@g = global i32 0\ndefine void @f(i32 %tag) {{\nentry:\n switch i32 %tag, label %exit [ i32 {case}, label %exit ]\nexit:\n ret void\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{case}");
    }
    // Boolean comparisons normalize to the same i1 bit pattern as true.
    let source = "define void @f(i1 %tag) {\nentry:\n switch i1 %tag, label %exit [ i1 true, label %exit i1 icmp eq (i8 2, i8 2), label %exit ]\nexit:\n ret void\n}\n";
    assert!(llvm_parse::parse_module(source).is_err());
}

#[test]
fn expression_edits_reject_new_duplicates_and_batches_can_swap_cases() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = switch(&module);
    let cases = module
        .instruction(id)
        .unwrap()
        .switch_operands()
        .unwrap()
        .cases()
        .collect::<Vec<_>>();
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let first = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Add,
            Default::default(),
            [zero, one],
        )
        .unwrap();
    let second = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Sub,
            Default::default(),
            [zero, one],
        )
        .unwrap();
    module
        .set_operands(&[(cases[0].value, first), (cases[1].value, second)])
        .unwrap();
    let Some(&Constant::Binary { operands: a, .. }) = module.value(first).unwrap().constant()
    else {
        panic!()
    };
    let Some(&Constant::Binary { operands: b, .. }) = module.value(second).unwrap().constant()
    else {
        panic!()
    };
    let minus_one = module.add_integer_constant(Type::Integer(8), -1).unwrap();
    let one = module.operand(a[1]).unwrap().value.unwrap();
    let original_uses = module.uses(one).unwrap().to_vec();
    let before = stable(&module);
    assert_eq!(
        module.set_operand(a[1], minus_one),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(module.uses(one).unwrap(), original_uses);
    assert_eq!(stable(&module), before);
    module
        .set_operands(&[(a[1], minus_one), (b[1], minus_one)])
        .unwrap();
    let IntegerConstantFold::Value(first) = module.fold_integer_constant(first).unwrap() else {
        panic!()
    };
    assert_eq!(first.to_string(), "-1");
    let IntegerConstantFold::Value(second) = module.fold_integer_constant(second).unwrap() else {
        panic!()
    };
    assert_eq!(second.to_string(), "1");
    stable(&module);
}

#[test]
fn adding_cases_checks_folded_duplicates_before_changing_cfg() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = switch(&module);
    let destination = *module
        .functions()
        .next()
        .unwrap()
        .1
        .blocks()
        .last()
        .unwrap();
    let one = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(8), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(8), 3).unwrap();
    let duplicate = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Sub,
            IntegerFlags::default(),
            [three, two],
        )
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.append_switch_case(id, duplicate, destination, &[]),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(stable(&module), before);
    let fresh = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Add,
            IntegerFlags::default(),
            [one, two],
        )
        .unwrap();
    assert_eq!(
        module.append_switch_case(id, fresh, destination, &[]),
        Ok(3)
    );
    stable(&module);
}

#[test]
fn batch_checks_final_cases_in_assignment_order() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = switch(&module);
    let cases: Vec<_> = module
        .instruction(id)
        .unwrap()
        .switch_operands()
        .unwrap()
        .cases()
        .map(|case| case.value)
        .collect();
    let before = stable(&module);
    let previous = |slot| module.operand(slot).unwrap().value.unwrap();
    let (first, second) = (previous(cases[0]), previous(cases[1]));
    let duplicate = module.add_integer_constant(Type::Integer(8), 2).unwrap();
    let wrong = module.add_integer_constant(Type::Integer(16), 7).unwrap();
    // The unedited third case folds to 2. Seeing a later duplicate while
    // indexing the switch must not mask the first case's type error.
    let a = (cases[0], wrong);
    let b = (cases[1], duplicate);
    assert_eq!(module.set_operands(&[a, b]), Err(IrError::TypeMismatch));
    assert_eq!(module.set_operands(&[b, a]), Err(IrError::InvalidSwitch));
    assert_eq!(stable(&module), before);
    module
        .set_operands(&[(cases[1], first), (cases[0], second)])
        .unwrap();
    module.verify().unwrap();
}
