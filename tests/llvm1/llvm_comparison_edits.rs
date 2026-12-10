use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, ConstantPredicate, FastMathFlags, FcmpPredicate as F, IcmpPredicate as I, IrError,
    Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};
use std::cmp::Ordering;

fn integer_compare(predicate: I, left: u8, right: u8) -> bool {
    match predicate {
        I::Eq => left == right,
        I::Ne => left != right,
        I::Ugt => left > right,
        I::Uge => left >= right,
        I::Ult => left < right,
        I::Ule => left <= right,
        I::Sgt => (left as i8) > (right as i8),
        I::Sge => (left as i8) >= (right as i8),
        I::Slt => (left as i8) < (right as i8),
        I::Sle => (left as i8) <= (right as i8),
    }
}

fn float_compare(predicate: F, left: f64, right: f64) -> bool {
    // Truth sets over equal, greater, less, and unordered outcomes, independent
    // of the library's inverse/swap tables.
    let outcome = match left.partial_cmp(&right) {
        Some(Ordering::Equal) => 1,
        Some(Ordering::Greater) => 2,
        Some(Ordering::Less) => 4,
        None => 8,
    };
    let accepted = match predicate {
        F::False => 0,
        F::Oeq => 1,
        F::Ogt => 2,
        F::Oge => 3,
        F::Olt => 4,
        F::Ole => 5,
        F::One => 6,
        F::Ord => 7,
        F::Uno => 8,
        F::Ueq => 9,
        F::Ugt => 10,
        F::Uge => 11,
        F::Ult => 12,
        F::Ule => 13,
        F::Une => 14,
        F::True => 15,
    };
    accepted & outcome != 0
}

#[test]
fn integer_predicate_transforms_match_all_byte_comparisons() {
    for predicate in [
        I::Eq,
        I::Ne,
        I::Ugt,
        I::Uge,
        I::Ult,
        I::Ule,
        I::Sgt,
        I::Sge,
        I::Slt,
        I::Sle,
    ] {
        for left in u8::MIN..=u8::MAX {
            for right in u8::MIN..=u8::MAX {
                assert_eq!(
                    integer_compare(predicate.inverse(), left, right),
                    !integer_compare(predicate, left, right)
                );
                assert_eq!(
                    integer_compare(predicate.swapped(), right, left),
                    integer_compare(predicate, left, right)
                );
            }
        }
    }
}

#[test]
fn floating_predicate_transforms_preserve_ordering_and_nan_semantics() {
    let values = [
        f64::NEG_INFINITY,
        -1.0,
        -0.0,
        0.0,
        1.0,
        f64::INFINITY,
        f64::NAN,
    ];
    for predicate in [
        F::False,
        F::Oeq,
        F::Ogt,
        F::Oge,
        F::Olt,
        F::Ole,
        F::One,
        F::Ord,
        F::Uno,
        F::Ueq,
        F::Ugt,
        F::Uge,
        F::Ult,
        F::Ule,
        F::Une,
        F::True,
    ] {
        for left in values {
            for right in values {
                assert_eq!(
                    float_compare(predicate.inverse(), left, right),
                    !float_compare(predicate, left, right),
                    "{predicate:?} {left} {right}"
                );
                assert_eq!(
                    float_compare(predicate.swapped(), right, left),
                    float_compare(predicate, left, right),
                    "{predicate:?} {left} {right}"
                );
            }
        }
    }
}

#[test]
fn native_comparison_edits_preserve_flags_results_metadata_and_operand_slots() {
    let source = "define i1 @integer(i32 %x, i32 %y) {\nentry:\n  %c = icmp samesign slt i32 %x, %y, !note !0\n  %extra = add i32 %x, %x\n  ret i1 %c\n  uselistorder i32 %x, { 2, 0, 1 }\n}\ndefine i1 @floating(double %a, double %b) {\nentry:\n  %c = fcmp nnan olt double %a, %b, !note !0\n  ret i1 %c\n}\n!0 = !{}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let instructions: Vec<_> = module
        .functions()
        .map(|(_, function)| module.block(function.blocks()[0]).unwrap().instructions()[0])
        .collect();
    let order = module.functions().next().unwrap().1.use_list_orders()[0];
    for &id in &instructions {
        let result = module.instruction(id).unwrap().result;
        let result_uses = module.value(result.unwrap()).unwrap().uses().to_vec();
        let metadata = module.instruction(id).unwrap().metadata().to_vec();
        let slots = module.instruction(id).unwrap().operands().to_vec();
        let values: Vec<_> = slots
            .iter()
            .map(|&slot| module.operand(slot).unwrap().value)
            .collect();
        let original = module.instruction(id).unwrap().data().clone();
        module.invert_comparison(id).unwrap();
        module.invert_comparison(id).unwrap();
        assert_eq!(module.instruction(id).unwrap().data(), &original);
        if id == instructions[0] {
            assert!(module.use_list_order_is_active(order).unwrap());
        }
        module.swap_comparison_operands(id).unwrap();
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
        assert_eq!(module.operand(slots[0]).unwrap().value, values[1]);
        assert_eq!(module.operand(slots[1]).unwrap().value, values[0]);
        assert_eq!(module.instruction(id).unwrap().result, result);
        assert_eq!(module.value(result.unwrap()).unwrap().uses(), result_uses);
        assert_eq!(module.instruction(id).unwrap().metadata(), metadata);
    }
    assert!(
        module
            .instruction(instructions[0])
            .unwrap()
            .icmp_properties()
            .unwrap()
            .samesign
    );
    assert_eq!(
        module
            .instruction(instructions[0])
            .unwrap()
            .icmp_predicate(),
        Some(I::Sgt)
    );
    let compare = instructions[1];
    assert!(
        module
            .instruction(compare)
            .unwrap()
            .fast_math_flags()
            .unwrap()
            .nnan
    );
    module
        .set_fast_math_flags(compare, FastMathFlags::fast())
        .unwrap();
    assert_eq!(
        module.instruction(compare).unwrap().fcmp_predicate(),
        Some(F::Ogt)
    );
    module.set_fcmp_predicate(compare, F::Oge).unwrap();
    assert_eq!(
        module.instruction(compare).unwrap().fast_math_flags(),
        Some(FastMathFlags::fast())
    );
    module.invert_comparison(compare).unwrap();
    assert_eq!(
        module.instruction(compare).unwrap().fcmp_predicate(),
        Some(F::Ult)
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("icmp samesign sgt i32 %y, %x"));
    assert!(output.contains("fcmp fast ult double %b, %a"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn missing_predicates_inputs_and_wrong_kinds_fail_without_edits() {
    let mut module = Module::new();
    let function = module.add_function("f");
    let left = module
        .add_argument(function, Type::Float, Some("a".into()))
        .unwrap();
    let right = module
        .add_argument(function, Type::Float, Some("b".into()))
        .unwrap();
    let block = module.append_block(function, Some("entry".into())).unwrap();
    let compare = module
        .append_instruction(
            block,
            Opcode::FCmp,
            Some((TypeRef::I1, Some("c".into()))),
            2,
        )
        .unwrap();
    assert_eq!(
        module.set_fast_math_flags(compare, FastMathFlags::fast()),
        Err(IrError::InvalidPredicate)
    );
    assert_eq!(
        module.invert_comparison(compare),
        Err(IrError::InvalidPredicate)
    );
    assert_eq!(
        module.swap_comparison_operands(compare),
        Err(IrError::InvalidPredicate)
    );
    assert!(
        module
            .instruction(compare)
            .unwrap()
            .fcmp_properties()
            .is_none()
    );
    module.set_fcmp_predicate(compare, F::Olt).unwrap();
    module
        .set_fast_math_flags(compare, FastMathFlags::fast())
        .unwrap();
    let slots = module.instruction(compare).unwrap().operands().to_vec();
    module.set_operand(slots[0], left).unwrap();
    let original = module.instruction(compare).unwrap().data().clone();
    let uses = module.value(left).unwrap().uses().to_vec();
    assert_eq!(
        module.swap_comparison_operands(compare),
        Err(IrError::BrokenLink)
    );
    assert_eq!(module.instruction(compare).unwrap().data(), &original);
    assert_eq!(module.value(left).unwrap().uses(), uses);
    assert!(module.operand(slots[1]).unwrap().value.is_none());
    module.set_operand(slots[1], right).unwrap();
    let ret = module
        .append_instruction(block, Opcode::Ret, None, 0)
        .unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        module.invert_comparison(ret),
        Err(IrError::InvalidPredicate)
    );
    assert_eq!(
        module.swap_comparison_operands(ret),
        Err(IrError::InvalidPredicate)
    );
    assert_eq!(
        module.set_fcmp_predicate(ret, F::True),
        Err(IrError::InvalidPredicate)
    );
    assert_eq!(
        module.set_fast_math_flags(ret, FastMathFlags::fast()),
        Err(IrError::InvalidFlags)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[test]
fn swapping_identical_inputs_keeps_use_order_directives_active() {
    let source = "define i1 @f(double %x) {\nentry:\n  %c = fcmp une double %x, %x\n  ret i1 %c\n  uselistorder double %x, { 1, 0 }\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let compare = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let order = function.use_list_orders()[0];
    module.swap_comparison_operands(compare).unwrap();
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn constant_predicate_transforms_build_new_constants_without_changing_old_users() {
    let mut module = llvm_parse::parse(
        "@a = global i8 0\n@b = global i8 1\n@c = global i1 icmp ult (ptr @a, ptr @b)\n",
    )
    .unwrap();
    let globals: Vec<_> = module
        .globals()
        .map(|(_, global)| (global.value, global.initializer))
        .collect();
    let old = module
        .operand(globals[2].1.unwrap())
        .unwrap()
        .value
        .unwrap();
    let old_uses = module.value(old).unwrap().uses().to_vec();
    let predicate = ConstantPredicate::Integer(I::Ult);
    let swapped = module
        .add_compare_constant(predicate.swapped(), [globals[1].0, globals[0].0])
        .unwrap();
    let inverse = module
        .add_compare_constant(predicate.inverse(), [globals[0].0, globals[1].0])
        .unwrap();
    for (name, value) in [("swapped", swapped), ("inverse", inverse)] {
        let global = module
            .add_global_definition(name, Type::Integer(1), true)
            .unwrap();
        module
            .set_operand(module.global(global).unwrap().initializer.unwrap(), value)
            .unwrap();
    }
    assert_eq!(module.value(old).unwrap().uses(), old_uses);
    assert!(matches!(
        module.value(old).unwrap().constant,
        Some(Constant::Compare {
            predicate: ConstantPredicate::Integer(I::Ult),
            ..
        })
    ));
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("icmp ugt (ptr @b, ptr @a)"));
    assert!(output.contains("icmp uge (ptr @a, ptr @b)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}
