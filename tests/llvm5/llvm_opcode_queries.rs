use llparse::hash::HashSet;
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    CastProperties, FastMathFlags, InstructionData, InstructionForm, IntegerFlags, Module, Opcode,
    Type,
};
use llparse::{llvm_parse, llvm_print};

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
    let mut names = HashSet::default();
    for opcode in Opcode::ALL {
        assert!(names.insert(opcode.as_str()));
        assert_eq!(Opcode::from_keyword(opcode.as_str()), Some(*opcode));
        assert_eq!(opcode.as_str().parse::<Opcode>(), Ok(*opcode));
    }
    // Unknown source tokens and assembly directives never become IR tags.
    for spelling in [
        "",
        "ADD",
        "future.operation",
        "add extra",
        " add",
        "add\0",
        "uselistorder",
        "uselistorder_bb",
    ] {
        assert_eq!(Opcode::from_keyword(spelling), None);
        let error = spelling.parse::<Opcode>().unwrap_err();
        assert_eq!(error.spelling, spelling);
        assert!(
            error
                .to_string()
                .contains("unknown LLVM instruction opcode")
        );
    }
    fn requires_copy<T: Copy>() {}
    requires_copy::<Opcode>();
    assert!(!std::mem::needs_drop::<Opcode>());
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
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let fzero = llvm_parse::add_literal_constant(&mut module, Type::Float, "0.0").unwrap();
    let fone = llvm_parse::add_literal_constant(&mut module, Type::Float, "1.0").unwrap();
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
                TypeRef::I32,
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
                TypeRef::FLOAT,
                InstructionData::FloatingArithmetic(FastMathFlags::default()),
                [fzero, fone],
                InstructionForm::FloatingBinary,
            )
        };
        let id = module
            .append_instruction_with_operands(block, *opcode, Some((ty, None)), data, &inputs)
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
        let input = llvm_parse::add_literal_constant(&mut module, source, literal).unwrap();
        let result = module.intern(result);
        let id = module
            .append_instruction_with_operands(
                block,
                *opcode,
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
        include_str!("../fixtures/opcode_queries.ll"),
        include_str!("../fixtures/value_graph_atomics.ll"),
        include_str!("../fixtures/value_graph_funclets.ll"),
        include_str!("../fixtures/value_graph_redirect.ll"),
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
        Opcode::PtrAdd,
    ] {
        assert_eq!(opcode.fixed_operand_count(), None);
    }
}

#[test]
fn unknown_instructions_fail_at_their_line_without_entering_either_reader_mode() {
    type Reader = fn(&str) -> Result<llparse::llvm_ir::Module, llvm_parse::ParseError>;
    let readers: [Reader; 2] = [
        |text| llvm_parse::parse_module(text),
        |text| llvm_parse::parse_module_unverified(text),
    ];
    for parse in readers {
        // Python's message names the word the scanner read: `future` of `future.operation`.
        for (token, word) in [
            ("future.operation", "future"),
            ("ADD", "ADD"),
            ("uselistorder_bb", "uselistorder_bb"),
        ] {
            let source =
                format!("define void @f() {{\nentry:\n %bad = {token} i32 1, 2\n ret void\n}}\n");
            let error = parse(&source).unwrap_err();
            assert_eq!(error.line, 3);
            assert_eq!(error.message, format!("Expected instruction, got '{word}'"));
        }
    }
}

#[test]
fn assembly_directives_remain_structured_body_boundaries_without_opcode_variants() {
    for source in [
        "define i32 @f(i32 %x) { entry: %sum = add i32 %x, %x ret i32 %sum uselistorder i32 %x, { 1, 0 } }",
        "define void @f(i1 %c) { entry: br i1 %c, label %target, label %target target: ret void }\nuselistorder_bb @f, %target, { 1, 0 }\n",
    ] {
        for source in [
            source.to_owned(),
            source
                .replace("uselistorder ", "uselistorder\t")
                .replace("uselistorder_bb ", "uselistorder_bb\t"),
        ] {
            for parse in [
                llvm_parse::parse_module,
                llvm_parse::parse_module_unverified,
            ] {
                let module = parse(&source).unwrap();
                assert!(
                    module
                        .items()
                        .iter()
                        .any(|item| matches!(item, llparse::llvm_ir::ModuleItem::UseListOrder(_)))
                        || module
                            .functions()
                            .any(|(_, f)| !f.use_list_orders().is_empty())
                );
                stable(&module);
            }
        }
    }
}

#[test]
fn directive_spellings_can_still_name_blocks_in_compact_function_bodies() {
    let source = "define void @f() { entry: br label %uselistorder uselistorder: br label %uselistorder_bb uselistorder_bb: ret void }";
    for parse in [
        llvm_parse::parse_module,
        llvm_parse::parse_module_unverified,
    ] {
        let module = parse(source).unwrap();
        assert_eq!(module.functions().next().unwrap().1.blocks().len(), 3);
        stable(&module);
    }
}
