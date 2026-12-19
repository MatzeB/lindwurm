use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn range(bits: u32, intervals: &[(i64, i64)]) -> IntegerRangeSet {
    IntegerRangeSet::from_intervals(
        bits,
        intervals
            .iter()
            .map(|&(a, b)| (a.into(), b.into()))
            .collect(),
    )
    .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn load(module: &Module) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Load)
        .unwrap()
}
const SOURCE: &str = "define i8 @f(ptr %p) {\nentry:\n %x = load i8, ptr %p, !range !0\n ret i8 %x\n}\n!0 = !{i8 -10, i8 -2, i8 3, i8 9}\n";

#[test]
fn modular_unions_preserve_signed_order_wide_bounds_and_membership() {
    let set = range(8, &[(-10, -2), (3, 9)]);
    for value in -256i64..256 {
        let normalized = ((value + 128).rem_euclid(256)) - 128;
        assert_eq!(
            set.contains(&value.into()),
            (-10..-2).contains(&normalized) || (3..9).contains(&normalized)
        );
    }
    let wrap = range(8, &[(120, -120)]);
    assert!(wrap.contains(&127.into()));
    assert!(wrap.contains(&128.into()));
    assert!(!wrap.contains(&0.into()));
    let high = num_bigint::BigInt::from(1u8) << 110u32;
    let wide = IntegerRangeSet::from_intervals(
        128,
        vec![(
            IntegerValue::from_bigint(&high),
            IntegerValue::from_bigint(&(&high + 3)),
        )],
    )
    .unwrap();
    assert!(wide.contains(&IntegerValue::from_bigint(&(&high + 2))));
    assert!(!wide.contains(&IntegerValue::from_bigint(&(&high + 3))));
    assert_eq!(range(1, &[(0, 1)]).intervals()[0].1, (-1).into());
}

#[test]
fn range_validation_matches_an_independent_small_width_bitset_oracle() {
    let size = 8i64;
    for a in 0..size {
        for b in 0..size {
            for c in 0..size {
                for d in 0..size {
                    let members = |lo: i64, hi: i64| {
                        (0..size)
                            .filter(|&x| (x - lo).rem_euclid(size) < (hi - lo).rem_euclid(size))
                            .collect::<Vec<_>>()
                    };
                    let first = members(a, b);
                    let second = members(c, d);
                    let signed = |v| if v >= size / 2 { v - size } else { v };
                    let valid = a != b
                        && c != d
                        && signed(a) < signed(c)
                        && first.iter().all(|x| !second.contains(x))
                        && b != c
                        && d != a;
                    let actual = IntegerRangeSet::from_intervals(
                        3,
                        vec![(a.into(), b.into()), (c.into(), d.into())],
                    );
                    assert_eq!(actual.is_ok(), valid, "{a} {b} {c} {d}: {actual:?}");
                }
            }
        }
    }
}

#[test]
fn native_construction_attachment_and_replacement_do_not_modify_shared_old_nodes() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(8))
        .unwrap();
    let p = module
        .add_argument(f, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Load,
            Some((TypeRef::I8, None)),
            InstructionData::Memory(MemoryProperties::default()),
            &[p],
        )
        .unwrap();
    let value = module.instruction(id).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(
            block,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[value],
        )
        .unwrap();
    let original = range(8, &[(-10, -2), (3, 9)]);
    module.set_instruction_range(id, Some(&original)).unwrap();
    assert_eq!(module.instruction_range(id), Ok(Some(original.clone())));
    let node = module.instruction(id).unwrap().metadata()[0].node;
    assert_eq!(module.range_metadata(node), Ok(original.clone()));
    let before = format!("{module:?}");
    module.set_instruction_range(id, Some(&original)).unwrap();
    assert_eq!(format!("{module:?}"), before);
    module
        .set_instruction_range(id, Some(&range(8, &[(100, -100)])))
        .unwrap();
    assert_eq!(module.range_metadata(node), Ok(original));
    stable(&module);
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_range(id, Some(&range(16, &[(0, 9)]))),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_instruction_range(id, None).unwrap();
    assert_eq!(module.instruction_range(id), Ok(None));
    stable(&module);
}

#[test]
fn scalar_vector_call_and_invoke_ranges_print_reparse_with_scalar_bound_widths() {
    let sources = [SOURCE.to_string(), SOURCE.replace("i8", "<2 x i8>").replace("!{<2 x i8>", "!{i8").replace(", <2 x i8>", ", i8"),
        "declare i8 @callee()\ndefine i8 @f() {\nentry:\n %x = call i8 @callee(), !range !0\n ret i8 %x\n}\n!0 = !{i8 1, i8 7}\n".into(),
        "declare i8 @callee()\ndeclare i32 @personality(...)\ndefine i8 @f() personality ptr @personality {\nentry:\n %x = invoke i8 @callee() to label %normal unwind label %unwind, !range !0\nnormal:\n ret i8 %x\nunwind:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n!0 = !{i8 1, i8 7}\n".into()];
    for source in sources {
        let module = llvm_parse::parse_module(&source).unwrap();
        let mut seen = 0;
        for (_, f) in module.functions() {
            for &b in f.blocks() {
                for &id in module.block(b).unwrap().instructions() {
                    if let Some(range) = module.instruction_range(id).unwrap() {
                        assert_eq!(range.bit_width(), 8);
                        seen += 1;
                    }
                }
            }
        }
        assert_eq!(seen, 1);
        stable(&module);
    }
}

#[test]
fn checked_operand_payload_and_reference_edits_validate_shared_range_consumers() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let node = module.instruction(id).unwrap().metadata()[0].node;
    let slots: Vec<_> = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .collect();
    let wrong = module.add_integer_constant(Type::Integer(8), -10).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[1], wrong),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let high = module.add_integer_constant(Type::Integer(8), -11).unwrap();
    let low = module.add_integer_constant(Type::Integer(8), -20).unwrap();
    module
        .set_operands(&[(slots[0], low), (slots[1], high)])
        .unwrap();
    assert_eq!(
        module.instruction_range(id),
        Ok(Some(range(8, &[(-20, -11), (3, 9)])))
    );
    let before = format!("{module:?}");
    assert_eq!(
        module.set_metadata_data(node, false, MetadataNodeData::Tuple { operands: vec![] }),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let wrong_width = module.add_range_metadata(&range(16, &[(0, 9)])).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.replace_all_metadata_uses(node, wrong_width),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn malformed_ranges_reject_bad_shapes_widths_placement_and_modular_intervals() {
    for fields in [
        "",
        "i8 1",
        "i8 1, i16 9",
        "i8 1, i8 1",
        "i8 undef, i8 9",
        "i8 poison, i8 9",
        "i8 3, i8 9, i8 -10, i8 -2",
        "i8 0, i8 10, i8 9, i8 20",
        "i8 0, i8 10, i8 10, i8 20",
        "i8 -10, i8 0, i8 0, i8 3",
    ] {
        let source = SOURCE.replace("i8 -10, i8 -2, i8 3, i8 9", fields);
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
    }
    assert!(llvm_parse::parse_module(SOURCE.replace("load i8, ptr %p", "add i8 1, 2")).is_err());
}

#[test]
fn transitive_constant_edits_and_clone_attachment_overrides_cannot_break_ranges() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let node = module.instruction(id).unwrap().metadata()[0].node;
    let slot = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .next()
        .unwrap();
    let low = module.operand(slot).unwrap().value.unwrap();
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    let expression = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Add,
            IntegerFlags::default(),
            [low, zero],
        )
        .unwrap();
    module.set_operand(slot, expression).unwrap();
    let child = module.value_operands(expression).unwrap().next().unwrap();
    let upper = module.add_integer_constant(Type::Integer(8), -2).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(child, upper),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let ret = *module
        .block(module.instruction(id).unwrap().parent)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let sum = module
        .insert_instruction_with_operands_before(
            ret,
            Opcode::Add,
            Some((TypeRef::I8, None)),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[zero, zero],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_instruction_before_with_metadata(
            sum,
            ret,
            None,
            &[],
            vec![MetadataAttachment {
                kind: llparse::llvm_ir::metadata_kinds::MD_RANGE,
                node
            }]
        ),
        Err(IrError::InvalidRangeMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn rewrites_validate_final_attachments_and_preserve_ranges_on_noop_or_failure() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let slot = module.instruction(id).unwrap().operands()[0];
    let pointer = module.operand(slot).unwrap().value.unwrap();
    let data = module.instruction(id).unwrap().data().clone();
    let before = format!("{module:?}");
    module
        .rewrite_instruction(id, Opcode::Load, data, &[pointer])
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert!(
        module
            .rewrite_instruction(
                id,
                Opcode::Add,
                InstructionData::IntegerArithmetic(IntegerFlags::default()),
                &[pointer, pointer]
            )
            .is_err()
    );
    assert_eq!(format!("{module:?}"), before);
    let one = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let result = module.instruction(id).unwrap().result;
    module
        .rewrite_instruction(
            id,
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[one, one],
        )
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().result, result);
    assert_eq!(module.instruction_range(id), Ok(None));
    stable(&module);
}
