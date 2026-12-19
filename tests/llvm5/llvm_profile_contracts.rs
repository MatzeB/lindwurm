use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "define i32 @f(i1 %c) {
entry:
 %x = select i1 %c, i32 1, i32 2, !prof !0
 br i1 %c, label %a, label %b, !prof !0
a: ret i32 %x
b: ret i32 %x
 uselistorder i1 %c, {1, 0}
}
!0 = !{!\"branch_weights\", i32 10, i32 90}
";

fn instructions(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter())
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .collect()
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn verified_reader_rejects_bad_profiles_and_unverified_graphs_remain_repairable() {
    for fields in [
        "",
        "null, i32 1",
        "i32 0, i32 1",
        "!\"branch_weights\"",
        "!\"branch_weights\", i32 1",
        "!\"branch_weights\", i32 1, i32 2, i32 3",
        "!\"branch_weights\", i32 undef, i32 2",
        "!\"branch_weights\", i32 1, i32 poison",
        "!\"branch_weights\", float 1.0, i32 2",
        "!\"branch_weights\", !\"unknown-origin\", i32 1, i32 2",
        "!\"branch_weights\", !\"expected\", !\"expected\", i32 1, i32 2",
        "!\"branch_weights\", !\"expected\"",
        "!\"VP\"",
    ] {
        let source = SOURCE.replace("!\"branch_weights\", i32 10, i32 90", fields);
        assert!(llvm_parse::parse_module(&source).is_err(), "{fields}");
        let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
        assert_eq!(
            module.verify(),
            Err(IrError::InvalidBranchWeights),
            "{fields}"
        );
        let text = llvm_print::print_module_unverified(&module).unwrap();
        assert_eq!(
            llvm_print::print_module_unverified(
                &llvm_parse::parse_module_unverified(&text).unwrap()
            )
            .unwrap(),
            text
        );
        let ids = instructions(&module);
        let good = module.add_integer_constant(Type::Integer(32), 7).unwrap();
        for &id in &ids[..2] {
            module
                .set_instruction_branch_weights(id, Some(&[good, good]))
                .unwrap();
        }
        stable(&module);
    }
    for source in [
        "define void @f() { ret void, !prof !0 }\n!0 = !{!\"branch_weights\", i32 1}\n",
        "define void @f() { ret void, !prof !DIExpression() }\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err());
    }
}

#[test]
fn shared_payload_and_value_edits_recheck_all_consumers_and_roll_back_exactly() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module);
    let node = module.instruction(ids[0]).unwrap().metadata()[0].node;
    let old = module.instruction_branch_weights(ids[0]).unwrap().unwrap();
    let slots: Vec<_> = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .collect();
    let bad = module
        .add_constant_value(Type::Integer(32), Constant::Poison)
        .unwrap();
    let hint = module.functions().next().unwrap().1.use_list_orders()[0];
    assert!(module.use_list_order_is_active(hint).unwrap());
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slots[0], bad),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_uses(old[0], bad),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_data(node, false, MetadataNodeData::Tuple { operands: vec![] }),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    let data = module.metadata_node(node).unwrap().data.clone().unwrap();
    let MetadataNodeData::Tuple { operands } = data else {
        panic!()
    };
    assert_eq!(
        module.set_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: operands[..2].to_vec()
            }
        ),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    let w = module.add_integer_constant(Type::Integer(32), 5).unwrap();
    module
        .set_operands(&[(slots[0], w), (slots[1], w)])
        .unwrap();
    for &id in &ids[..2] {
        assert_eq!(
            module.instruction_branch_weights(id).unwrap(),
            Some(vec![w, w])
        );
    }
    stable(&module);
}

#[test]
fn attachment_reference_edits_cannot_install_wrong_counts_even_on_one_shared_consumer() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module);
    let old_node = module.instruction(ids[0]).unwrap().metadata()[0].node;
    let w = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let wrong = module.add_branch_weights_metadata(&[w]).unwrap();
    let uses = module.metadata_uses(old_node).unwrap();
    assert_eq!(uses.len(), 2);
    let before = format!("{module:?}");
    assert_eq!(
        module.set_instruction_metadata_attachment(
            ids[0],
            llparse::llvm_ir::metadata_kinds::MD_PROF,
            Some(wrong)
        ),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_metadata_uses(&[(uses[0], wrong)]),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.replace_all_metadata_uses(old_node, wrong),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    let good = module.add_branch_weights_metadata(&[w, w]).unwrap();
    assert_eq!(module.replace_all_metadata_uses(old_node, good).unwrap(), 2);
    stable(&module);
}

#[test]
fn forward_nodes_and_weight_inputs_are_staged_but_definite_shape_errors_are_rejected() {
    let mut module = llvm_parse::parse_module(SOURCE.replace(", !prof !0", "")).unwrap();
    let id = instructions(&module)[0];
    let node = module.reserve_inline_metadata(false);
    module
        .set_instruction_metadata_attachment(
            id,
            llparse::llvm_ir::metadata_kinds::MD_PROF,
            Some(node),
        )
        .unwrap();
    assert_eq!(
        module.instruction_branch_weights(id),
        Err(IrError::BrokenLink)
    );
    let first = module.add_metadata_value_operand(node, 1).unwrap();
    let second = module.add_metadata_value_operand(node, 2).unwrap();
    let fields = vec![
        MetadataValue::String(b"branch_weights".to_vec().into()),
        MetadataValue::TypedValue {
            ty: TypeRef::I32,
            operand: first,
        },
        MetadataValue::TypedValue {
            ty: TypeRef::I32,
            operand: second,
        },
    ];
    module
        .set_metadata_data(node, false, MetadataNodeData::Tuple { operands: fields })
        .unwrap();
    let good = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let bad = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(first, bad),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    module.set_operand(first, good).unwrap();
    assert_eq!(
        module.instruction_branch_weights(id),
        Err(IrError::BrokenLink)
    );
    assert!(module.verify().is_err());
    module.set_operand(second, good).unwrap();
    assert_eq!(
        module.instruction_branch_weights(id).unwrap(),
        Some(vec![good, good])
    );
    stable(&module);
}

#[test]
fn transitive_constant_changes_cloning_and_instruction_rewrites_observe_profile_contracts() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let ids = instructions(&module);
    let node = module.instruction(ids[0]).unwrap().metadata()[0].node;
    let slot = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .next()
        .unwrap();
    let old = module.operand(slot).unwrap().value.unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let expression = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            IntegerFlags::default(),
            [old, zero],
        )
        .unwrap();
    module.set_operand(slot, expression).unwrap();
    let child = module.value_operands(expression).unwrap().next().unwrap();
    let poison = module
        .add_constant_value(Type::Integer(32), Constant::Poison)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(child, poison),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    let sum = module
        .insert_instruction_with_operands_before(
            ids[1],
            Opcode::Add,
            Some((TypeRef::I32, None)),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[zero, zero],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_instruction_before_with_metadata(
            sum,
            ids[1],
            None,
            &[],
            vec![MetadataAttachment {
                kind: llparse::llvm_ir::metadata_kinds::MD_PROF,
                node
            }]
        ),
        Err(IrError::InvalidBranchWeights)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .rewrite_instruction(
            ids[0],
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[zero, zero],
        )
        .unwrap();
    assert!(module.instruction(ids[0]).unwrap().metadata().is_empty());
    assert_eq!(module.instruction(ids[1]).unwrap().metadata()[0].node, node);
    stable(&module);
}

#[test]
fn other_profiles_keep_their_generic_payloads_and_specialized_nodes_keep_native_layouts() {
    for profile in [
        "!{!\"VP\", i32 0, i64 7, i64 1, i64 5}",
        "!{!\"custom\", null}",
        "!DIFile(filename: \"custom\", directory: \"dir\")",
    ] {
        let source = format!("define void @f() {{ ret void, !prof !0 }}\n!0 = {profile}\n");
        let module = llvm_parse::parse_module(&source).unwrap();
        stable(&module);
    }
}

#[test]
fn expected_origin_from_the_benchmark_corpus_is_typed_and_survives_native_edits() {
    // Weight pairs minimized from PENNANT Parallel/Driver and Shootout hash2.
    for pair in [
        "i32 2000, i32 1",
        "i32 1, i32 2000",
        "i32 -2147483648, i32 0",
    ] {
        let source = SOURCE.replace(
            "!\"branch_weights\", i32 10, i32 90",
            &format!("!\"branch_weights\", !\"expected\", {pair}"),
        );
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let ids = instructions(&module);
        let original = module
            .instruction_branch_weight_profile(ids[0])
            .unwrap()
            .unwrap();
        assert!(original.expected);
        assert_eq!(
            module.instruction_branch_weights(ids[0]).unwrap(),
            Some(original.weights.clone())
        );
        let before = format!("{module:?}");
        module
            .set_instruction_branch_weight_profile(ids[0], Some(&original))
            .unwrap();
        module
            .set_instruction_branch_weights(ids[0], Some(&original.weights))
            .unwrap();
        assert_eq!(format!("{module:?}"), before);
        let mut reversed = original.clone();
        reversed.weights.reverse();
        module
            .set_instruction_branch_weights(ids[0], Some(&reversed.weights))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weight_profile(ids[0]).unwrap(),
            Some(reversed.clone())
        );
        assert_eq!(
            module.instruction_branch_weight_profile(ids[1]).unwrap(),
            Some(original.clone())
        );
        module.swap_branch_successors(ids[1]).unwrap();
        assert_eq!(
            module.instruction_branch_weight_profile(ids[1]).unwrap(),
            Some(reversed.clone())
        );
        let node = module.add_branch_weight_profile(&original).unwrap();
        assert_eq!(module.branch_weight_profile(node).unwrap(), Some(original));
        reversed.expected = false;
        module
            .set_instruction_branch_weight_profile(ids[0], Some(&reversed))
            .unwrap();
        assert_eq!(
            module.instruction_branch_weight_profile(ids[0]).unwrap(),
            Some(reversed)
        );
        stable(&module);
    }
}
