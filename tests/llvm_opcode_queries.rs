use llparse::llvm_ir::{
    CastProperties, FastMathFlags, InstructionData, InstructionForm, IntegerFlags, Module, Opcode,
    Type,
};
use llparse::{llvm_parse, llvm_print};
use std::collections::HashSet;

fn stable(module: &Module) {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn known_spellings_are_unique_and_classification_uses_enum_tags() {
    let mut names = HashSet::new();
    for opcode in Opcode::ALL {
        assert!(names.insert(opcode.as_str()));
        assert_eq!(Opcode::from(opcode.as_str()), *opcode);
    }
    for opcode in [
        Opcode::Unknown("add".into()),
        Opcode::from("ADD"),
        Opcode::from("future.operation"),
    ] {
        assert!(!opcode.is_binary_operator());
        assert!(!opcode.is_unary_operator());
        assert!(!opcode.is_cast());
        assert!(!opcode.is_comparison());
        assert!(!opcode.is_call_like());
        assert!(!opcode.is_shift());
        assert!(!opcode.is_commutative());
        assert_eq!(opcode.fixed_operand_count(), None);
    }
    assert!(Opcode::FNeg.is_unary_operator());
    for opcode in [Opcode::Load, Opcode::Freeze, Opcode::ZExt] {
        assert_eq!(opcode.fixed_operand_count(), Some(1));
        assert!(!opcode.is_unary_operator());
    }
    assert!(!Opcode::ICmp.is_binary_operator());
    assert!(!Opcode::InsertValue.is_binary_operator());
    assert!(!Opcode::ICmp.is_commutative()); // depends on its predicate
    assert!(!Opcode::FSub.is_commutative());
    assert_eq!(
        Opcode::ALL
            .iter()
            .filter(|opcode| opcode.is_commutative())
            .count(),
        7
    );
    assert_eq!(
        Opcode::ALL
            .iter()
            .filter(|opcode| opcode.is_shift())
            .count(),
        3
    );
    assert_eq!(
        Opcode::ALL
            .iter()
            .filter(|opcode| opcode.is_call_like())
            .count(),
        3
    );
    assert_eq!(
        Opcode::ALL
            .iter()
            .filter(|opcode| opcode.is_comparison())
            .count(),
        2
    );
}

#[test]
fn arithmetic_classes_drive_native_construction_and_form_validation() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("arithmetic", Type::Integer(32))
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let fzero = module.add_literal_constant(Type::Float, "0.0").unwrap();
    let fone = module.add_literal_constant(Type::Float, "1.0").unwrap();
    let mut integer_count = 0;
    let mut floating_count = 0;
    for opcode in Opcode::ALL
        .iter()
        .filter(|opcode| opcode.is_binary_operator())
    {
        assert_eq!(opcode.fixed_operand_count(), Some(2));
        let (ty, data, inputs, form) = if opcode.is_integer_binary_operator() {
            assert!(!opcode.is_floating_binary_operator());
            integer_count += 1;
            (
                Type::Integer(32),
                if matches!(
                    opcode,
                    Opcode::URem | Opcode::SRem | Opcode::And | Opcode::Xor
                ) {
                    InstructionData::Plain
                } else {
                    InstructionData::IntegerArithmetic(IntegerFlags::default())
                },
                [zero, one],
                InstructionForm::IntegerBinary,
            )
        } else {
            floating_count += 1;
            (
                Type::Float,
                InstructionData::FloatingArithmetic(FastMathFlags::default()),
                [fzero, fone],
                InstructionForm::FloatingBinary,
            )
        };
        let id = module
            .append_instruction_with_operands(
                block,
                opcode.clone(),
                Some((ty, None)),
                data,
                &inputs,
            )
            .unwrap();
        assert_eq!(module.instruction_form(id).unwrap(), form);
    }
    assert_eq!((integer_count, floating_count), (13, 5));
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[zero])
        .unwrap();
    stable(&module);
}

#[test]
fn every_cast_category_constructs_a_checked_cast_form() {
    let mut module = Module::new();
    let f = module.add_function("casts");
    let block = module.append_block(f, None).unwrap();
    let mut count = 0;
    for opcode in Opcode::ALL.iter().filter(|opcode| opcode.is_cast()) {
        let (source, result, literal) = match opcode {
            Opcode::Trunc => (Type::Integer(64), Type::Integer(32), "0"),
            Opcode::ZExt | Opcode::SExt => (Type::Integer(32), Type::Integer(64), "0"),
            Opcode::FPTrunc => (Type::Double, Type::Float, "0.0"),
            Opcode::FPExt => (Type::Float, Type::Double, "0.0"),
            Opcode::FPToUI | Opcode::FPToSI => (Type::Float, Type::Integer(32), "0.0"),
            Opcode::UIToFP | Opcode::SIToFP => (Type::Integer(32), Type::Float, "0"),
            Opcode::PtrToInt | Opcode::PtrToAddr => (
                Type::Pointer { address_space: 0 },
                Type::Integer(64),
                "null",
            ),
            Opcode::IntToPtr => (Type::Integer(64), Type::Pointer { address_space: 0 }, "0"),
            Opcode::BitCast => (Type::Integer(32), Type::Float, "0"),
            Opcode::AddrSpaceCast => (
                Type::Pointer { address_space: 0 },
                Type::Pointer { address_space: 1 },
                "null",
            ),
            _ => panic!("new cast needs a legal construction example"),
        };
        let input = module.add_literal_constant(source, literal).unwrap();
        let id = module
            .append_instruction_with_operands(
                block,
                opcode.clone(),
                Some((result, None)),
                InstructionData::Cast(CastProperties::default()),
                &[input],
            )
            .unwrap();
        assert_eq!(module.instruction_form(id).unwrap(), InstructionForm::Cast);
        assert_eq!(opcode.fixed_operand_count(), Some(1));
        count += 1;
    }
    assert_eq!(count, 14);
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    stable(&module);
}

#[test]
fn fixed_counts_match_linked_slots_while_variable_forms_keep_their_own_rules() {
    for source in [
        include_str!("fixtures/opcode_queries.ll"),
        include_str!("fixtures/value_graph_atomics.ll"),
        include_str!("fixtures/value_graph_funclets.ll"),
        include_str!("fixtures/value_graph_redirect.ll"),
    ] {
        let module = llvm_parse::parse_module(source).unwrap();
        for (_, function) in module.functions() {
            for &block in function.blocks() {
                for &id in module.block(block).unwrap().instructions() {
                    let instruction = module.instruction(id).unwrap();
                    if let Some(count) = instruction.opcode.fixed_operand_count() {
                        assert_eq!(
                            instruction.operands().len(),
                            count,
                            "{:?}",
                            instruction.opcode
                        );
                    }
                }
            }
        }
        stable(&module);
    }
    for opcode in [
        Opcode::Ret,
        Opcode::Br,
        Opcode::Phi,
        Opcode::Call,
        Opcode::Alloca,
        Opcode::GetElementPtr,
        Opcode::UserListOrder,
        Opcode::UserListOrderBB,
        Opcode::PtrAdd,
    ] {
        assert_eq!(opcode.fixed_operand_count(), None);
    }
}
