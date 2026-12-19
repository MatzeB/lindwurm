use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "define ptr @f(ptr %p) {\nentry:\n %x = load ptr, ptr %p, align 8, !nonnull !0, !align !1, !dereferenceable !2, !dereferenceable_or_null !3, !annotation !4\n ret ptr %x\n}\n!0 = !{}\n!1 = !{i64 32}\n!2 = !{i64 0}\n!3 = !{i64 -1}\n!4 = !{!\"keep\"}\n";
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
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn expected() -> PointerResultMetadata {
    PointerResultMetadata {
        nonnull: true,
        alignment: Some(32),
        dereferenceable: Some(0),
        dereferenceable_or_null: Some(u64::MAX),
    }
}

#[test]
fn queries_preserve_unsigned_byte_counts_and_do_not_infer_other_pointer_facts() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let before = format!("{module:?}");
    assert_eq!(module.instruction_pointer_metadata(id), Ok(expected()));
    assert_eq!(
        module
            .instruction(id)
            .unwrap()
            .memory_properties()
            .unwrap()
            .alignment,
        Some(8)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
    let module = llvm_parse::parse_module("declare nonnull align 64 ptr @g()\ndefine ptr @f() {\nentry:\n %x = call ptr @g()\n ret ptr %x\n}\n").unwrap();
    let call = module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Call)
        .unwrap();
    assert_eq!(
        module.instruction_pointer_metadata(call),
        Ok(PointerResultMetadata::default())
    );
}

#[test]
fn native_construction_and_joint_edits_preserve_unchanged_nodes_and_other_attachments() {
    let mut module = Module::new();
    let pointer = TypeRef::PTR;
    let f = module.add_function_with_type("f", pointer).unwrap();
    let p = module.add_argument(f, pointer, None).unwrap();
    let block = module.append_block(f, None).unwrap();
    let id = module
        .append_instruction_with_operands(
            block,
            Opcode::Load,
            Some((pointer, None)),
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
    module
        .set_instruction_pointer_metadata(id, expected())
        .unwrap();
    assert_eq!(module.instruction_pointer_metadata(id), Ok(expected()));
    stable(&module);

    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let original = module.instruction(id).unwrap().metadata().to_vec();
    let before = format!("{module:?}");
    module
        .set_instruction_pointer_metadata(id, expected())
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    let edited = PointerResultMetadata {
        alignment: Some(64),
        ..expected()
    };
    module.set_instruction_pointer_metadata(id, edited).unwrap();
    let metadata = module.instruction(id).unwrap().metadata();
    for (old, new) in original.iter().zip(metadata) {
        assert_eq!(old.kind, new.kind);
        assert_eq!(
            old.node == new.node,
            module.metadata_kinds.name(old.kind) != b"align"
        );
    }
    assert_eq!(module.instruction_pointer_metadata(id), Ok(edited));
    let old_slot = module
        .owner_operands(OperandOwner::Metadata(original[1].node))
        .unwrap()
        .next()
        .unwrap();
    let old_value = module.operand(old_slot).unwrap().value.unwrap();
    assert_eq!(
        module.fold_integer_constant(old_value),
        Ok(IntegerConstantFold::Value(32.into()))
    );
    stable(&module);
    module
        .set_instruction_pointer_metadata(id, PointerResultMetadata::default())
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().metadata(), &original[4..]);
    stable(&module);
}

#[test]
fn invalid_alignment_and_placement_fail_before_allocating_nodes_or_values() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    for alignment in [0, 3, 1u64 << 33, 1u64 << 63] {
        let before = format!("{module:?}");
        assert_eq!(
            module.set_instruction_pointer_metadata(
                id,
                PointerResultMetadata {
                    alignment: Some(alignment),
                    ..expected()
                }
            ),
            Err(IrError::InvalidPointerMetadata)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let ret = *module
        .block(module.instruction(id).unwrap().parent)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_pointer_metadata(ret, expected()),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn pointer_integer_conversions_accept_dereferenceability_but_not_load_only_promises() {
    let mut module = llvm_parse::parse_module("define ptr addrspace(1) @f(i64 %i) {\nentry:\n %p = inttoptr i64 %i to ptr addrspace(1)\n ret ptr addrspace(1) %p\n}\n").unwrap();
    let id = module
        .block(module.functions().next().unwrap().1.blocks()[0])
        .unwrap()
        .instructions()[0];
    let facts = PointerResultMetadata {
        dereferenceable: Some(u64::MAX),
        dereferenceable_or_null: Some(0),
        ..Default::default()
    };
    module.set_instruction_pointer_metadata(id, facts).unwrap();
    assert_eq!(module.instruction_pointer_metadata(id), Ok(facts));
    stable(&module);
    for bad in [
        PointerResultMetadata {
            nonnull: true,
            ..facts
        },
        PointerResultMetadata {
            alignment: Some(1),
            ..facts
        },
    ] {
        let before = format!("{module:?}");
        assert_eq!(
            module.set_instruction_pointer_metadata(id, bad),
            Err(IrError::InvalidPointerMetadata)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}

#[test]
fn operand_constant_payload_and_reference_edits_recheck_every_shared_consumer() {
    let mut module =
        llvm_parse::parse_module(SOURCE.replace("!dereferenceable !2", "!dereferenceable !1"))
            .unwrap();
    let id = load(&module);
    let node = module.instruction(id).unwrap().metadata()[1].node;
    let slot = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .next()
        .unwrap();
    let bad = module.add_integer_constant(Type::Integer(64), 3).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, bad),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_data(node, false, MetadataNodeData::Tuple { operands: vec![] }),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let other = module.reserve_inline_metadata(false);
    let input = module.add_metadata_value_operand(other, 0).unwrap();
    module
        .rewrite_metadata_data(
            other,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue {
                    ty: TypeRef::I64,
                    operand: input,
                }],
            },
            &[(input, bad)],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.replace_all_metadata_uses(node, other),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let good = module.add_integer_constant(Type::Integer(64), 64).unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let expr = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [good, zero],
        )
        .unwrap();
    module.set_operand(slot, expr).unwrap();
    let child = module.value_operands(expr).unwrap().next().unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(child, bad),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module
            .instruction_pointer_metadata(id)
            .unwrap()
            .dereferenceable,
        Some(64)
    );
    stable(&module);
}

#[test]
fn forward_construction_and_operandless_specialized_nodes_follow_metadata_contracts() {
    for replacement in ["!DIExpression(DW_OP_deref)", "distinct !DIAssignID()"] {
        let module =
            llvm_parse::parse_module(SOURCE.replace("!0 = !{}", &format!("!0 = {replacement}")))
                .unwrap();
        assert!(
            module
                .instruction_pointer_metadata(load(&module))
                .unwrap()
                .nonnull
        );
        stable(&module);
    }
    let mut module = llvm_parse::parse_module(
        "define ptr @f(ptr %p) {\nentry:\n %x = load ptr, ptr %p\n ret ptr %x\n}\n",
    )
    .unwrap();
    let id = load(&module);
    let node = module.reserve_inline_metadata(false);
    module
        .set_instruction_metadata_attachment(
            id,
            llparse::llvm_ir::metadata_kinds::MD_ALIGN,
            Some(node),
        )
        .unwrap();
    assert_eq!(
        module.instruction_pointer_metadata(id),
        Err(IrError::BrokenLink)
    );
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    module
        .set_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue {
                    ty: TypeRef::I64,
                    operand: slot,
                }],
            },
        )
        .unwrap();
    let bad = module.add_integer_constant(Type::Integer(64), 3).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, bad),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let good = module
        .add_integer_constant(Type::Integer(64), 1u64 << 32)
        .unwrap();
    module.set_operand(slot, good).unwrap();
    assert_eq!(
        module.instruction_pointer_metadata(id).unwrap().alignment,
        Some(1u64 << 32)
    );
    stable(&module);
}

#[test]
fn malformed_shapes_widths_and_instruction_placement_are_rejected() {
    for (old, new) in [
        ("!0 = !{}", "!0 = !{i64 1}"),
        ("!1 = !{i64 32}", "!1 = !{}"),
        ("!1 = !{i64 32}", "!1 = !{i32 32}"),
        ("!1 = !{i64 32}", "!1 = !{i64 3}"),
        ("!1 = !{i64 32}", "!1 = !{i64 -1}"),
        ("!2 = !{i64 0}", "!2 = !{i64 poison}"),
        ("!2 = !{i64 0}", "!2 = !{i64 4, i64 8}"),
        ("!3 = !{i64 -1}", "!3 = !{i64 undef}"),
    ] {
        assert!(llvm_parse::parse_module(SOURCE.replace(old, new)).is_err());
    }
    assert!(
        llvm_parse::parse_module(
            SOURCE
                .replace("define ptr", "define <2 x ptr>")
                .replace("load ptr,", "load <2 x ptr>,")
                .replace("ret ptr", "ret <2 x ptr>")
        )
        .is_err()
    );
    for kind in [
        "nonnull",
        "align",
        "dereferenceable",
        "dereferenceable_or_null",
    ] {
        let contents = if kind == "nonnull" { "" } else { "i64 8" };
        let source = format!(
            "declare ptr @g()\ndefine ptr @f() {{\nentry:\n %x = call ptr @g(), !{kind} !0\n ret ptr %x\n}}\n!0 = !{{{contents}}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{source}");
    }
}

#[test]
fn cloning_and_rewriting_check_final_metadata_without_losing_failure_state() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = load(&module);
    let instruction = module.instruction(id).unwrap();
    let data = instruction.data().clone();
    let metadata = instruction.metadata().to_vec();
    let result = instruction.result;
    let pointer = module
        .operand(instruction.operands()[0])
        .unwrap()
        .value
        .unwrap();
    let ret = *module
        .block(instruction.parent)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_instruction_before_with_metadata(ret, ret, None, &[], metadata),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .rewrite_instruction(id, Opcode::Load, data, &[pointer])
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert!(
        module
            .rewrite_instruction(
                id,
                Opcode::IntToPtr,
                InstructionData::Cast(CastProperties::default()),
                &[pointer]
            )
            .is_err()
    );
    assert_eq!(format!("{module:?}"), before);
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    module
        .rewrite_instruction(
            id,
            Opcode::IntToPtr,
            InstructionData::Cast(CastProperties::default()),
            &[zero],
        )
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().result, result);
    assert_eq!(
        module.instruction_pointer_metadata(id),
        Ok(PointerResultMetadata::default())
    );
    assert_eq!(
        module.instruction(id).unwrap().metadata()[0].kind,
        llparse::llvm_ir::metadata_kinds::MD_ANNOTATION
    );
    stable(&module);
}

#[test]
fn unverified_reading_preserves_invalid_contracts_and_restores_checked_native_editing() {
    let source = "define ptr @f(ptr %p) {\nentry:\n %x = load ptr, ptr %p, !nonnull !0\n ret ptr %x\n}\n!0 = !{i32 1}\n";
    assert!(llvm_parse::parse_module(source).is_err());
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidPointerMetadata));
    let text = llvm_print::print_module_unverified(&module).unwrap();
    assert!(text.contains("!{i32 1}"));
    let reparsed = llvm_parse::parse_module_unverified(&text).unwrap();
    assert_eq!(reparsed.verify(), Err(IrError::InvalidPointerMetadata));
    let id = load(&module);
    let old = module.instruction(id).unwrap().metadata()[0].node;
    module
        .set_instruction_pointer_metadata(
            id,
            PointerResultMetadata {
                nonnull: true,
                ..Default::default()
            },
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_metadata_attachment(
            id,
            llparse::llvm_ir::metadata_kinds::MD_NONNULL,
            Some(old)
        ),
        Err(IrError::InvalidPointerMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);

    let source = "define i8 @g(ptr %p) {\nentry:\n %x = load i8, ptr %p, !range !0\n ret i8 %x\n}\n!0 = !{i8 1, i8 1}\n";
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidRangeMetadata));
    assert!(llvm_parse::parse_module(source).is_err());
}
